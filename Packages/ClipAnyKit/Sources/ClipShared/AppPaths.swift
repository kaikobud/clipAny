import Foundation
import os

/// Where clipAny keeps its data (architecture §3.1, NFR-09).
///
/// Everything lives in one directory, `~/Library/Application Support/<productName>/`:
/// the database (`history.sqlite` plus its `-wal` / `-shm` files) and `blobs/`.
public struct AppPaths: Sendable, Equatable {
    /// Debug-only environment override for the data directory (UI tests, ADR-0012 §9).
    public static let dataDirectoryEnvironmentKey = "CLIPANY_DATA_DIR"

    /// The POSIX mode of the data directory and its subdirectories (NFR-13).
    public static let directoryPermissions: Int16 = 0o700
    /// The POSIX mode of every file in the data directory (NFR-13).
    public static let filePermissions: Int16 = 0o600

    public let dataDirectory: URL

    /// `<data>/history.sqlite`
    public var databaseURL: URL {
        dataDirectory.appendingPathComponent("history.sqlite", isDirectory: false)
    }

    /// `<data>/blobs/`
    public var blobsDirectory: URL {
        dataDirectory.appendingPathComponent("blobs", isDirectory: true)
    }

    private init(dataDirectory: URL) {
        self.dataDirectory = dataDirectory.standardizedFileURL
    }

    /// Paths under an arbitrary directory (tests). Creates nothing.
    public static func rooted(at url: URL) -> AppPaths {
        AppPaths(dataDirectory: url)
    }

    /// The production data directory, created with mode 0700 and excluded from backups.
    ///
    /// In DEBUG builds only, `CLIPANY_DATA_DIR` overrides the location.
    public static func production(config: AppConfig, fileManager: FileManager = .default) throws -> AppPaths {
        productionResolutions.withLock { $0 += 1 }
        let applicationSupport = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        let directory = productionDataDirectory(
            config: config,
            applicationSupport: applicationSupport,
            environment: ProcessInfo.processInfo.environment,
            honoursOverride: isDebugBuild
        )
        let paths = AppPaths(dataDirectory: directory)
        try paths.createDataDirectory(fileManager: fileManager)
        return paths
    }

    /// How often this process resolved ``production(config:fileManager:)``. Tests
    /// assert it stays 0: they never touch the real data directory (architecture §11).
    public static var productionResolutionCount: Int {
        productionResolutions.withLock { $0 }
    }

    private static let productionResolutions = OSAllocatedUnfairLock(initialState: 0)

    /// Whether this is a DEBUG build, the only kind that honours `CLIPANY_DATA_DIR`.
    static var isDebugBuild: Bool {
        #if DEBUG
            true
        #else
            false
        #endif
    }

    /// Resolves the production data directory without touching the file system.
    static func productionDataDirectory(
        config: AppConfig,
        applicationSupport: URL,
        environment: [String: String],
        honoursOverride: Bool
    ) -> URL {
        if honoursOverride, let override = environment[dataDirectoryEnvironmentKey], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        return applicationSupport.appendingPathComponent(config.productName, isDirectory: true)
    }

    /// Creates the data directory if needed, (re-)asserts mode 0700 and excludes it
    /// from backups (ADR-0001, I-15). Safe to call at every launch.
    public func createDataDirectory(fileManager: FileManager = .default) throws {
        try fileManager.createDirectory(
            at: dataDirectory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: Self.directoryPermissions]
        )
        try fileManager.setAttributes([.posixPermissions: Self.directoryPermissions], ofItemAtPath: dataDirectory.path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = dataDirectory
        try url.setResourceValues(values)
    }
}
