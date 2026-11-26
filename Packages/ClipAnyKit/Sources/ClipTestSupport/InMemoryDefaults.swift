import Foundation

// Settings kept in memory only, for tests (T-104, T-112).
//
// A real `UserDefaults(suiteName:)` suite leaves an empty plist in
// `~/Library/Preferences` even after `removePersistentDomain`: the emptied domain is
// written out when the test process exits, after any teardown could delete it. This store
// never reaches the preferences system. It overrides every method clipAny uses
// (`object`, `string`, `data`, `set`, `removeObject`, `removePersistentDomain`) and the
// other common accessors; the superclass is initialised with the suite's own name, so
// anything that slipped past would still land in a `test-<UUID>` (or perf) file, which
// `make ci` (`scripts/check-test-preferences.py`) and `make perf` count.
//
// Tests that check that a value persists or is removed share one instance, as the
// app shares one `UserDefaults` for its domain.

public final class InMemoryDefaults: UserDefaults {
    private let suite: String
    private let lock = NSLock()
    private let values = NSMutableDictionary()

    override public init?(suiteName: String?) {
        guard let suiteName else { return nil }
        suite = suiteName
        super.init(suiteName: suiteName)
    }

    /// A new store named `<prefix>-<UUID>`, the name a real file would have.
    ///
    /// `UserDefaults(suiteName:)` refuses only the global domain and the app's own
    /// bundle identifier (NSUserDefaults.h), so a `<prefix>-<UUID>` name always yields a
    /// store; the precondition documents that and stops a test before it could fall
    /// back to real settings.
    public static func throwaway(prefix: String = "test") -> InMemoryDefaults {
        let name = "\(prefix)-\(UUID().uuidString)"
        guard let defaults = InMemoryDefaults(suiteName: name) else {
            preconditionFailure("UserDefaults refused the suite name \(name)")
        }
        return defaults
    }

    /// The suite name the store answers to in `persistentDomain(forName:)` and
    /// `removePersistentDomain(forName:)`.
    public var suiteName: String {
        suite
    }

    // MARK: Reading

    override public func object(forKey defaultName: String) -> Any? {
        lock.withLock { values[defaultName] }
    }

    override public func string(forKey defaultName: String) -> String? {
        object(forKey: defaultName) as? String
    }

    override public func data(forKey defaultName: String) -> Data? {
        object(forKey: defaultName) as? Data
    }

    override public func array(forKey defaultName: String) -> [Any]? {
        object(forKey: defaultName) as? [Any]
    }

    override public func dictionary(forKey defaultName: String) -> [String: Any]? {
        object(forKey: defaultName) as? [String: Any]
    }

    override public func stringArray(forKey defaultName: String) -> [String]? {
        object(forKey: defaultName) as? [String]
    }

    override public func bool(forKey defaultName: String) -> Bool {
        (object(forKey: defaultName) as? NSNumber)?.boolValue ?? false
    }

    override public func integer(forKey defaultName: String) -> Int {
        (object(forKey: defaultName) as? NSNumber)?.intValue ?? 0
    }

    override public func double(forKey defaultName: String) -> Double {
        (object(forKey: defaultName) as? NSNumber)?.doubleValue ?? 0
    }

    override public func dictionaryRepresentation() -> [String: Any] {
        lock.withLock { values as? [String: Any] ?? [:] }
    }

    override public func persistentDomain(forName domainName: String) -> [String: Any]? {
        domainName == suite ? dictionaryRepresentation() : nil
    }

    // MARK: Writing

    override public func set(_ value: Any?, forKey defaultName: String) {
        lock.withLock {
            if let value {
                values[defaultName] = value
            } else {
                values.removeObject(forKey: defaultName)
            }
        }
    }

    override public func set(_ value: Bool, forKey defaultName: String) {
        set(NSNumber(value: value), forKey: defaultName)
    }

    override public func set(_ value: Int, forKey defaultName: String) {
        set(NSNumber(value: value), forKey: defaultName)
    }

    override public func set(_ value: Double, forKey defaultName: String) {
        set(NSNumber(value: value), forKey: defaultName)
    }

    override public func removeObject(forKey defaultName: String) {
        set(nil as Any?, forKey: defaultName)
    }

    /// Erase all data (F-46) removes the app's domain: here, only this store's values.
    override public func removePersistentDomain(forName domainName: String) {
        guard domainName == suite else { return }
        lock.withLock { values.removeAllObjects() }
    }

    override public func synchronize() -> Bool {
        true
    }
}
