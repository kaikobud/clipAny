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

    @Test func testBundleIdentifierComesFromAppBundleID() throws {
        let bundleID = try RepositoryFiles.projectBaseSetting("APP_BUNDLE_ID")
        let productName = try RepositoryFiles.projectBaseSetting("APP_PRODUCT_NAME")
        #expect(!bundleID.isEmpty)
        #expect(!productName.isEmpty)

        #expect(Bundle.main.bundleIdentifier == bundleID)
        #expect(Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String == productName)
        #expect(Bundle.main.bundleURL.lastPathComponent == "\(productName).app")

        // project.yml mentions each literal exactly once: on its APP_* line.
        let projectYML = try RepositoryFiles.projectYML()
        #expect(projectYML.components(separatedBy: bundleID).count == 2)
        #expect(projectYML.contains("PRODUCT_BUNDLE_IDENTIFIER: $(APP_BUNDLE_ID)\n"))
        #expect(projectYML.contains("PRODUCT_NAME: $(APP_PRODUCT_NAME)\n"))
    }
}
