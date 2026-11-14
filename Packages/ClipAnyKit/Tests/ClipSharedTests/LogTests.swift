import ClipShared
import Testing

struct LogTests {
    @Test func testSubsystemIsBundleIdentifier() {
        let config = AppConfig(bundleIdentifier: "org.example.logs", productName: "Logs")
        for category in LogCategory.allCases {
            let identity = Log.identity(category, config: config)
            #expect(identity.subsystem == "org.example.logs")
            #expect(identity.category == category.rawValue)
        }
        #expect(Log.identity(.store).subsystem == AppConfig.current.bundleIdentifier)
        _ = Log.logger(.store, config: config)
    }

    @Test func testCategoriesMatchArchitecture() {
        #expect(LogCategory.allCases.map(\.rawValue) == [
            "app", "monitor", "store", "search", "popup", "menuBar", "hotkeys",
            "paster", "permissions", "settings", "updates", "intents", "perf",
        ])
    }
}
