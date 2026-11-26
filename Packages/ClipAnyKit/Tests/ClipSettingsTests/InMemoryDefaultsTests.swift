import ClipSettings
import ClipTestSupport
import Foundation
import Testing

/// The tests' settings store (T-104, T-112): values never reach the preferences system,
/// and a settings store reopened over the same instance sees them.
@MainActor
struct InMemoryDefaultsTests {
    private static func preferencesFile(_ suiteName: String) -> URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Preferences/\(suiteName).plist")
    }

    /// The values stay in memory (no file appears), and removing the domain clears only
    /// this store's values.
    @Test func testSettingsStayInMemory() {
        let defaults = InMemoryDefaults.throwaway()
        let suiteName = defaults.suiteName
        #expect(suiteName.hasPrefix("test-"))
        defaults.set("one", forKey: "a")
        defaults.set(true, forKey: "b")
        defaults.set(Data([1, 2]), forKey: "c")
        #expect(defaults.string(forKey: "a") == "one")
        #expect(defaults.bool(forKey: "b"))
        #expect(defaults.data(forKey: "c") == Data([1, 2]))
        #expect(
            !FileManager.default.fileExists(atPath: Self.preferencesFile(suiteName).path),
            "the values never reach the preferences system"
        )

        defaults.removeObject(forKey: "a")
        #expect(defaults.object(forKey: "a") == nil)
        defaults.removePersistentDomain(forName: "com.clipany.app")
        #expect(defaults.bool(forKey: "b"), "another domain's name changes nothing")
        #expect(defaults.persistentDomain(forName: suiteName)?.isEmpty == false)
        defaults.removePersistentDomain(forName: suiteName)
        #expect(defaults.object(forKey: "b") == nil)
        #expect(defaults.dictionaryRepresentation().isEmpty)
    }

    /// A second `SettingsStore` over the same instance reads what the first wrote, as
    /// the app does after a relaunch; two throwaway stores share nothing.
    @Test func testSharedInstanceKeepsValuesAcrossStores() {
        let defaults = InMemoryDefaults.throwaway()
        SettingsStore(defaults: defaults).historySize = 321
        #expect(SettingsStore(defaults: defaults).historySize == 321)
        #expect(SettingsStore(defaults: InMemoryDefaults.throwaway()).historySize == 200)
    }
}
