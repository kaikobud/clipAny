import Foundation
import Testing
@testable import ClipShared

struct AppConfigTests {
    @Test func testFallbackValues() {
        #expect(AppConfig.fallback.bundleIdentifier == "com.clipany.app")
        #expect(AppConfig.fallback.productName == "clipAny")
    }

    @Test func testInfoDictionaryValuesWin() {
        let config = AppConfig.fromInfoDictionary(["CFBundleIdentifier": "org.example.x", "CFBundleName": "X"])
        #expect(config == AppConfig(bundleIdentifier: "org.example.x", productName: "X"))
    }

    @Test func testMissingOrEmptyInfoValuesFallBack() {
        #expect(AppConfig.fromInfoDictionary([:]) == .fallback)
        #expect(AppConfig.fromInfoDictionary(["CFBundleIdentifier": "org.example.x"]) == .fallback)
        #expect(AppConfig.fromInfoDictionary(["CFBundleIdentifier": "", "CFBundleName": "X"]) == .fallback)
        #expect(AppConfig.fromInfoDictionary(["CFBundleIdentifier": 42, "CFBundleName": "X"]) == .fallback)
    }

    @Test func testFromBundleWithoutInfoPlistFallsBack() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("noinfo-\(UUID().uuidString).bundle")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let bundle = try #require(Bundle(url: directory))
        #expect(AppConfig.fromBundle(bundle) == .fallback)
    }

    @Test func testCurrentIsNeverEmpty() {
        #expect(!AppConfig.current.bundleIdentifier.isEmpty)
        #expect(!AppConfig.current.productName.isEmpty)
    }
}
