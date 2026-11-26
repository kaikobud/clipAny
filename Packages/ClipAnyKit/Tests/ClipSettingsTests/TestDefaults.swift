import ClipTestSupport
import Foundation

/// A throwaway settings store kept in memory, so tests never touch `.standard` or leave
/// a file in `~/Library/Preferences` (architecture §11, T-112).
struct TestDefaults {
    let defaults = InMemoryDefaults.throwaway()

    var suiteName: String {
        defaults.suiteName
    }

    func remove() {
        defaults.removePersistentDomain(forName: suiteName)
    }
}
