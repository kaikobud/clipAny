import ClipShared
import Foundation
import Testing

/// `project.yml` is the single source of the bundle id and product name; the only
/// Swift copy is `AppConfig.fallback` (T-009 DoD).
struct AppConfigConsistencyTests {
    @Test func testFallbackMatchesProjectYML() throws {
        let bundleID = try #require(try RepositoryRoot.projectBaseSetting("APP_BUNDLE_ID"))
        let productName = try #require(try RepositoryRoot.projectBaseSetting("APP_PRODUCT_NAME"))
        #expect(AppConfig.fallback.bundleIdentifier == bundleID)
        #expect(AppConfig.fallback.productName == productName)
    }

    /// The grep check: across the app's and the package's production sources, each
    /// literal appears exactly once, on `AppConfig.fallback`'s line.
    @Test func testFallbackIsTheOnlySwiftLiteral() throws {
        let files = RepositoryRoot.swiftFiles(under: ["App/Sources", "Packages/ClipAnyKit/Sources"])
        #expect(files.count > 10)
        for literal in ["\"\(AppConfig.fallback.bundleIdentifier)\"", "\"\(AppConfig.fallback.productName)\""] {
            var hits: [String] = []
            for file in files {
                let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: .newlines)
                for line in lines where line.contains(literal) {
                    hits.append("\(file.lastPathComponent): \(line.trimmingCharacters(in: .whitespaces))")
                }
            }
            #expect(hits.count == 1, "\(literal) found \(hits.count) times: \(hits)")
            #expect(hits.first?.hasPrefix("AppConfig.swift: public static let fallback = AppConfig(") == true)
        }
        // The bare bundle id must not hide in a longer literal either ("com.clipany.app.x").
        let bundleIDMentions = try files.reduce(0) { count, file in
            let text = try String(contentsOf: file, encoding: .utf8)
            return count + text.components(separatedBy: AppConfig.fallback.bundleIdentifier).count - 1
        }
        #expect(bundleIDMentions == 1)
    }
}
