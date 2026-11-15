import Foundation

/// Damages a database file for the store-open-failure tests (architecture §6).
public enum DatabaseDamage {
    /// Overwrites the middle half of the file with `0xA5` bytes. The first page (the
    /// header and the schema) stays intact, so SQLite still opens the file, but
    /// `PRAGMA integrity_check` fails.
    public static func overwriteMiddle(of url: URL, pageSize: UInt64 = 4096) throws {
        let handle = try FileHandle(forUpdating: url)
        defer { try? handle.close() }
        let size = try handle.seekToEnd()
        let start = max(pageSize, size / 4)
        guard size > start else { return }
        let length = min(size / 2, size - start)
        try handle.seek(toOffset: start)
        try handle.write(contentsOf: Data(repeating: 0xA5, count: Int(length)))
        try handle.synchronize()
    }
}
