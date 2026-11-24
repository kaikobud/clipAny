import Darwin
import Foundation

/// Overwrites files with zeros before unlinking them (ADR-0010, F-65, NFR-13): the
/// one scrubbing routine behind blob deletes, orphan sweeps, Erase all data and
/// Reset history.
enum FileScrubber {
    private static let chunkSize = 1 << 20

    /// Zero-fills the whole file, `fsync`s, truncates to 0, `fsync`s and unlinks it.
    /// A missing file is not an error. `afterZeroFill` (tests) runs once the zeros
    /// are on disk, before the truncation.
    static func scrub(at url: URL, afterZeroFill: (@Sendable (URL) -> Void)? = nil) throws {
        let descriptor = open(url.path, O_WRONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else {
            if errno == ENOENT {
                return
            }
            throw posixError("open for scrub", errno)
        }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { throw posixError("fstat", errno) }
        let zeros = [UInt8](repeating: 0, count: chunkSize)
        var remaining = Int(info.st_size)
        while remaining > 0 {
            let count = min(remaining, zeros.count)
            try zeros.withUnsafeBytes { buffer in
                try writeAll(descriptor, UnsafeRawBufferPointer(rebasing: buffer[0 ..< count]))
            }
            remaining -= count
        }
        guard fsync(descriptor) == 0 else { throw posixError("fsync", errno) }
        afterZeroFill?(url)
        guard ftruncate(descriptor, 0) == 0 else { throw posixError("ftruncate", errno) }
        guard fsync(descriptor) == 0 else { throw posixError("fsync", errno) }
        guard unlink(url.path) == 0 || errno == ENOENT else { throw posixError("unlink", errno) }
    }

    /// Writes every byte of `buffer`, retrying on `EINTR`.
    static func writeAll(_ descriptor: Int32, _ buffer: UnsafeRawBufferPointer) throws {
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

    static func posixError(_ operation: String, _ code: Int32) -> HistoryStoreError {
        DiskFull.isCode(code) ? .diskFull : .blobIO("\(operation) failed: \(String(cString: strerror(code)))")
    }
}
