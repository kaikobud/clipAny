import ClipShared
import Darwin
import Foundation

/// Large representations as files in `blobs/` (ADR-0010).
///
/// - Names are random (`<UUID>.bin`), so a name never reveals content identity.
/// - Writes go to `.tmp-<UUID>` (0600), are `fsync`ed and renamed into place.
/// - `scrub` overwrites the whole file with zeros, `fsync`s, truncates and unlinks
///   (`FileScrubber`, shared with Erase all data).
actor BlobStore {
    /// Representations up to this size stay inline in SQLite.
    static let inlineLimit = 256 * 1024
    static let temporaryPrefix = ".tmp-"
    static let blobExtension = "bin"

    let directory: URL
    /// Test seam: called after a scrub's zero-fill and `fsync`, before truncation.
    private let afterZeroFill: (@Sendable (URL) -> Void)?
    /// Test seam: an `errno` a write fails with once its bytes are in the temporary file.
    private let writeFault: (@Sendable () -> Int32?)?

    init(
        directory: URL,
        afterZeroFill: (@Sendable (URL) -> Void)? = nil,
        writeFault: (@Sendable () -> Int32?)? = nil
    ) {
        self.directory = directory
        self.afterZeroFill = afterZeroFill
        self.writeFault = writeFault
    }

    /// Writes `data` to a new blob file (mode 0600) and returns its name.
    func write(_ data: Data) throws -> String {
        try ensureDirectory()
        let identifier = UUID().uuidString
        let temporary = directory.appendingPathComponent(Self.temporaryPrefix + identifier)
        let name = "\(identifier).\(Self.blobExtension)"
        let descriptor = open(temporary.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, mode_t(AppPaths.filePermissions))
        guard descriptor >= 0 else { throw Self.posixError("create", errno) }
        do {
            try data.withUnsafeBytes { buffer in
                try FileScrubber.writeAll(descriptor, buffer)
            }
            if let code = writeFault?() {
                throw Self.posixError("write", code)
            }
            guard fsync(descriptor) == 0 else { throw Self.posixError("fsync", errno) }
            close(descriptor)
        } catch {
            close(descriptor)
            try? scrubFile(at: temporary)
            throw error
        }
        guard rename(temporary.path, url(for: name).path) == 0 else {
            let code = errno
            try? scrubFile(at: temporary)
            throw Self.posixError("rename", code)
        }
        return name
    }

    func read(_ name: String) throws -> Data {
        guard Self.isBlobName(name) else { throw HistoryStoreError.blobIO("invalid blob name") }
        do {
            return try Data(contentsOf: url(for: name))
        } catch {
            throw HistoryStoreError.blobIO("read failed: \(error.localizedDescription)")
        }
    }

    /// Zero-fills, `fsync`s, truncates and unlinks a blob. A missing file is not an error.
    func scrub(_ name: String) throws {
        guard Self.isBlobName(name) || name.hasPrefix(Self.temporaryPrefix), !name.contains("/") else {
            throw HistoryStoreError.blobIO("invalid blob name")
        }
        try scrubFile(at: url(for: name))
    }

    /// Scrubs every `.tmp-*` file and every blob not in `referenced`; returns the count.
    func sweepOrphans(referenced: Set<String>) throws -> Int {
        guard FileManager.default.fileExists(atPath: directory.path) else { return 0 }
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        var removed = 0
        for name in names where name.hasPrefix(Self.temporaryPrefix) || (Self.isBlobName(name) && !referenced.contains(name)) {
            try scrubFile(at: url(for: name))
            removed += 1
        }
        return removed
    }

    /// Re-asserts mode 0700 on the blob directory and 0600 on every file in it
    /// (NFR-13; at every open).
    func assertPermissions() throws {
        let fileManager = FileManager.default
        guard fileManager.fileExists(atPath: directory.path) else { return }
        try fileManager.setAttributes([.posixPermissions: AppPaths.directoryPermissions], ofItemAtPath: directory.path)
        for name in try fileManager.contentsOfDirectory(atPath: directory.path) {
            let path = url(for: name).path
            let attributes = try fileManager.attributesOfItem(atPath: path)
            guard attributes[.type] as? FileAttributeType == .typeRegular else { continue }
            try fileManager.setAttributes([.posixPermissions: AppPaths.filePermissions], ofItemAtPath: path)
        }
    }

    /// The total size of the files in the blob directory.
    func totalSize() throws -> Int64 {
        try storedNames().reduce(Int64(0)) { total, name in
            let attributes = try FileManager.default.attributesOfItem(atPath: url(for: name).path)
            return total + ((attributes[.size] as? NSNumber)?.int64Value ?? 0)
        }
    }

    /// The blob file names currently on disk (tests, sweeps).
    func storedNames() throws -> [String] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
    }

    // MARK: Internals

    private func url(for name: String) -> URL {
        directory.appendingPathComponent(name, isDirectory: false)
    }

    private func ensureDirectory() throws {
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: AppPaths.directoryPermissions]
        )
    }

    private func scrubFile(at url: URL) throws {
        try FileScrubber.scrub(at: url, afterZeroFill: afterZeroFill)
    }

    static func isBlobName(_ name: String) -> Bool {
        guard name.hasSuffix(".\(blobExtension)") else { return false }
        return UUID(uuidString: String(name.dropLast(blobExtension.count + 1))) != nil
    }

    private static func posixError(_ operation: String, _ code: Int32) -> HistoryStoreError {
        FileScrubber.posixError(operation, code)
    }
}
