import Foundation

/// The performance harness's settings, kept in memory only (T-104).
///
/// A real `UserDefaults(suiteName:)` suite leaves an empty plist in
/// `~/Library/Preferences` even after `removePersistentDomain`: the emptied domain is
/// written out when the test host exits, after any teardown could delete it. This store
/// never reaches the preferences system. It overrides every method clipAny uses
/// (`object`, `string`, `data`, `set`, `removeObject`, `removePersistentDomain`) and the
/// other common accessors; the superclass is initialised with the perf suite's own name,
/// so anything that slipped past would still land in a `com.clipany.app.perftests.*`
/// file, which `make perf` counts.
final class InMemoryDefaults: UserDefaults {
    private let suite: String
    private let lock = NSLock()
    private let values = NSMutableDictionary()

    override init?(suiteName: String?) {
        guard let suiteName else { return nil }
        suite = suiteName
        super.init(suiteName: suiteName)
    }

    // MARK: Reading

    override func object(forKey defaultName: String) -> Any? {
        lock.withLock { values[defaultName] }
    }

    override func string(forKey defaultName: String) -> String? {
        object(forKey: defaultName) as? String
    }

    override func data(forKey defaultName: String) -> Data? {
        object(forKey: defaultName) as? Data
    }

    override func array(forKey defaultName: String) -> [Any]? {
        object(forKey: defaultName) as? [Any]
    }

    override func dictionary(forKey defaultName: String) -> [String: Any]? {
        object(forKey: defaultName) as? [String: Any]
    }

    override func stringArray(forKey defaultName: String) -> [String]? {
        object(forKey: defaultName) as? [String]
    }

    override func bool(forKey defaultName: String) -> Bool {
        (object(forKey: defaultName) as? NSNumber)?.boolValue ?? false
    }

    override func integer(forKey defaultName: String) -> Int {
        (object(forKey: defaultName) as? NSNumber)?.intValue ?? 0
    }

    override func double(forKey defaultName: String) -> Double {
        (object(forKey: defaultName) as? NSNumber)?.doubleValue ?? 0
    }

    override func dictionaryRepresentation() -> [String: Any] {
        lock.withLock { values as? [String: Any] ?? [:] }
    }

    override func persistentDomain(forName domainName: String) -> [String: Any]? {
        domainName == suite ? dictionaryRepresentation() : nil
    }

    // MARK: Writing

    override func set(_ value: Any?, forKey defaultName: String) {
        lock.withLock {
            if let value {
                values[defaultName] = value
            } else {
                values.removeObject(forKey: defaultName)
            }
        }
    }

    override func set(_ value: Bool, forKey defaultName: String) {
        set(NSNumber(value: value), forKey: defaultName)
    }

    override func set(_ value: Int, forKey defaultName: String) {
        set(NSNumber(value: value), forKey: defaultName)
    }

    override func set(_ value: Double, forKey defaultName: String) {
        set(NSNumber(value: value), forKey: defaultName)
    }

    override func removeObject(forKey defaultName: String) {
        set(nil as Any?, forKey: defaultName)
    }

    /// Erase all data (F-46) removes the app's domain: here, only this store's values.
    override func removePersistentDomain(forName domainName: String) {
        guard domainName == suite else { return }
        lock.withLock { values.removeAllObjects() }
    }

    override func synchronize() -> Bool {
        true
    }
}
