import ClipShared
import Foundation
import Testing

/// NFR-16 and ADR-0002: the built app targets macOS 14 / arm64 only, and its
/// identity comes from the single `APP_BUNDLE_ID` / `APP_PRODUCT_NAME` settings.
struct BuildSettingsTests {
    @Test func testDeploymentTargetIs14AndArm64Only() throws {
        #expect(try RepositoryFiles.projectBaseSetting("MACOSX_DEPLOYMENT_TARGET") == "14.0")
        #expect(try RepositoryFiles.projectBaseSetting("ARCHS") == "arm64")

        let minimumSystemVersion = Bundle.main.object(forInfoDictionaryKey: "LSMinimumSystemVersion") as? String
        #expect(minimumSystemVersion == "14.0")

        let architectures = (Bundle.main.executableArchitectures ?? []).map(\.intValue)
        #expect(architectures == [NSBundleExecutableArchitectureARM64])
    }

    /// The oldest supported macOS, read from the running system rather than from a build
    /// setting. CI runs this on macOS 14, a local `make ci` on the current macOS.
    @Test func testRunningOnMacOS14OrLater() throws {
        let minimum = try #require(Bundle.main.object(forInfoDictionaryKey: "LSMinimumSystemVersion") as? String)
        let parts = minimum.split(separator: ".").compactMap { Int($0) }
        try #require(parts.count == 2)
        let oldest = OperatingSystemVersion(majorVersion: parts[0], minorVersion: parts[1], patchVersion: 0)
        #expect(oldest.majorVersion == 14)
        #expect(ProcessInfo.processInfo.isOperatingSystemAtLeast(oldest))
    }

    @Test func testBundleIdentifierComesFromAppBundleID() throws {
        let bundleID = try RepositoryFiles.projectBaseSetting("APP_BUNDLE_ID")
        let productName = try RepositoryFiles.projectBaseSetting("APP_PRODUCT_NAME")
        #expect(!bundleID.isEmpty)
        #expect(!productName.isEmpty)

        // Hosted tests run on the Debug build, which has a suffix (see below).
        let debugSuffix = try RepositoryFiles.projectBaseSetting("APP_BUNDLE_ID_SUFFIX[config=Debug]")
        #expect(Bundle.main.bundleIdentifier == bundleID + debugSuffix)
        #expect(Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String == productName)
        #expect(Bundle.main.bundleURL.lastPathComponent == "\(productName).app")

        // project.yml mentions each literal exactly once: on its APP_* line.
        let projectYML = try RepositoryFiles.projectYML()
        #expect(projectYML.components(separatedBy: bundleID).count == 2)
        #expect(projectYML.contains("PRODUCT_BUNDLE_IDENTIFIER: $(APP_BUNDLE_ID)$(APP_BUNDLE_ID_SUFFIX)\n"))
        #expect(projectYML.contains("PRODUCT_NAME: $(APP_PRODUCT_NAME)\n"))
    }

    /// Debug builds have their own bundle id, so their own preferences domain: what AppKit
    /// and KeyboardShortcuts save in the standard defaults during tests (a hidden status
    /// item, the default shortcut) never reaches the released app's preferences. Release
    /// keeps the plain id.
    @Test func testDebugBuildsNeverUseTheReleasePreferencesDomain() throws {
        #expect(try RepositoryFiles.projectBaseSetting("APP_BUNDLE_ID_SUFFIX").isEmpty)
        #expect(try RepositoryFiles.projectBaseSetting("APP_BUNDLE_ID_SUFFIX[config=Debug]") == ".debug")
        #expect(AppConfig.current.bundleIdentifier != AppConfig.fallback.bundleIdentifier)
    }
}
