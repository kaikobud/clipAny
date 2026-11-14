import Foundation

/// A throwaway `UserDefaults` suite, so tests never touch `.standard` (architecture §11).
struct TestDefaults {
    let suiteName = "test-\(UUID().uuidString)"
    let defaults: UserDefaults

    init() {
        // A fresh, unique suite name always yields a store.
        defaults = UserDefaults(suiteName: suiteName) ?? UserDefaults()
    }

    func remove() {
        defaults.removePersistentDomain(forName: suiteName)
    }
}
