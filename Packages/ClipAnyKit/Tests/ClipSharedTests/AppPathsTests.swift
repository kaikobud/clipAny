import ClipTestSupport
import Foundation
import Testing
@testable import ClipShared

struct AppPathsTests {
    private let applicationSupport = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("Library/Application Support", isDirectory: true)

    @Test func testProductionPathIsApplicationSupportClipAny() throws {
        let systemApplicationSupport = try #require(
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        )
        let directory = AppPaths.productionDataDirectory(
            config: .fallback,
            applicationSupport: systemApplicationSupport,
            environment: [:],
            honoursOverride: true
        )
        #expect(directory.standardizedFileURL.path == applicationSupport.appendingPathComponent("clipAny").path)

        let paths = AppPaths.rooted(at: directory)
        #expect(paths.databaseURL.lastPathComponent == "history.sqlite")
        #expect(paths.databaseURL.deletingLastPathComponent().path == paths.dataDirectory.path)
        #expect(paths.blobsDirectory.lastPathComponent == "blobs")
        #expect(paths.blobsDirectory.deletingLastPathComponent().path == paths.dataDirectory.path)
    }

    @Test func testProductNameDrivesDirectoryName() {
        let config = AppConfig(bundleIdentifier: "org.example.other", productName: "Other")
        let directory = AppPaths.productionDataDirectory(
            config: config,
            applicationSupport: applicationSupport,
            environment: [:],
            honoursOverride: false
        )
        #expect(directory.lastPathComponent == "Other")
    }

    @Test func testCreatesDirectoryWith0700() throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let paths = AppPaths.rooted(at: temp.url.appendingPathComponent("nested/data", isDirectory: true))

        try paths.createDataDirectory()
        #expect(try permissions(of: paths.dataDirectory) == 0o700)
        let values = try paths.dataDirectory.resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)

        // Re-asserted on an existing directory with a looser mode (every launch).
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: paths.dataDirectory.path)
        try paths.createDataDirectory()
        #expect(try permissions(of: paths.dataDirectory) == 0o700)
    }

    @Test func testDataDirOverrideIgnoredInRelease() {
        let environment = [AppPaths.dataDirectoryEnvironmentKey: "/tmp/clipAny-override"]
        let release = AppPaths.productionDataDirectory(
            config: .fallback,
            applicationSupport: applicationSupport,
            environment: environment,
            honoursOverride: false
        )
        #expect(release.path == applicationSupport.appendingPathComponent("clipAny").path)

        let debug = AppPaths.productionDataDirectory(
            config: .fallback,
            applicationSupport: applicationSupport,
            environment: environment,
            honoursOverride: true
        )
        #expect(debug.path == "/tmp/clipAny-override")

        // Package tests are a DEBUG build, so the override is honoured there.
        #expect(AppPaths.isDebugBuild)
    }

    @Test func testEmptyOverrideIsIgnored() {
        let directory = AppPaths.productionDataDirectory(
            config: .fallback,
            applicationSupport: applicationSupport,
            environment: [AppPaths.dataDirectoryEnvironmentKey: ""],
            honoursOverride: true
        )
        #expect(directory.lastPathComponent == "clipAny")
    }

    private func permissions(of url: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes[.posixPermissions] as? NSNumber)?.intValue ?? -1
    }
}
