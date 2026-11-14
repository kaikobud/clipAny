import ClipShared
import Darwin
import Foundation

/// Large representations as files in `blobs/` (ADR-0010).
///
/// - Names are random (`<UUID>.bin`), so a name never reveals content identity.
/// - Writes go to `.tmp-<UUID>` (0600), are `fsync`ed and renamed into place.
/// - `scrub` overwrites the whole file with zeros, `fsync`s, truncates and unlinks.
actor BlobStore {
    /// Representations up to this size stay inline in SQLite.
    static let inlineLimit = 256 * 1024
    static let temporaryPrefix = ".tmp-"
    static let blobExtension = "bin"
    private static let chunkSize = 1 << 20

    let directory: URL
    /// Test seam: called after a scrub's zero-fill and `fsync`, before truncation.
    private let afterZeroFill: (@Sendable (URL) -> Void)?

    init(directory: URL, afterZeroFill: (@Sendable (URL) -> Void)? = nil) {
        self.directory = directory
        self.afterZeroFill = afterZeroFill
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
                try Self.writeAll(descriptor, buffer)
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
        let descriptor = open(url.path, O_WRONLY | O_CLOEXEC)
        guard descriptor >= 0 else {
            if errno == ENOENT {
                return
            }
            throw Self.posixError("open for scrub", errno)
        }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { throw Self.posixError("fstat", errno) }
        let zeros = [UInt8](repeating: 0, count: Self.chunkSize)
        var remaining = Int(info.st_size)
        while remaining > 0 {
            let count = min(remaining, zeros.count)
            try zeros.withUnsafeBytes { buffer in
                try Self.writeAll(descriptor, UnsafeRawBufferPointer(rebasing: buffer[0 ..< count]))
            }
            remaining -= count
        }
        guard fsync(descriptor) == 0 else { throw Self.posixError("fsync", errno) }
        afterZeroFill?(url)
        guard ftruncate(descriptor, 0) == 0 else { throw Self.posixError("ftruncate", errno) }
        guard fsync(descriptor) == 0 else { throw Self.posixError("fsync", errno) }
        guard unlink(url.path) == 0 || errno == ENOENT else { throw Self.posixError("unlink", errno) }
    }

    private static func writeAll(_ descriptor: Int32, _ buffer: UnsafeRawBufferPointer) throws {
        guard let base = buffer.baseAddress else { return }
        var offset = 0
        while offset < buffer.count {
            let written = Darwin.write(descriptor, base + offset, buffer.count - offset)
            if written < 0 {
                if errno == EINTR {
                    continue
                }
                throw posixError("write", errno)
            }
            offset += written
        }
    }

    static func isBlobName(_ name: String) -> Bool {
        guard name.hasSuffix(".\(blobExtension)") else { return false }
        return UUID(uuidString: String(name.dropLast(blobExtension.count + 1))) != nil
    }

    private static func posixError(_ operation: String, _ code: Int32) -> HistoryStoreError {
        .blobIO("\(operation) failed: \(String(cString: strerror(code)))")
    }
}
