import ClipShared
import Foundation

/// Erasing the whole data directory: Erase all data (NFR-10) and Reset history after
/// a failed open (architecture §6) share this path.
public extension HistoryStore {
    /// Scrubs every file below the data directory (the database, `-wal`, `-shm`,
    /// blobs and anything else: zero-fill, `fsync`, truncate, unlink), then removes
    /// the directory. Symbolic links are removed, never followed. A missing
    /// directory is not an error. Runs off the main actor.
    ///
    /// The store over `paths` must be closed first (``close()``).
    /// - Parameter afterZeroFill: test seam, called for each file once its zeros are
    ///   on disk.
    /// - Returns: the number of files scrubbed.
    @discardableResult
    static func eraseOnDisk(paths: AppPaths, afterZeroFill: (@Sendable (URL) -> Void)? = nil) async throws -> Int {
        let fileManager = FileManager.default
        let directory = paths.dataDirectory
        guard fileManager.fileExists(atPath: directory.path) else { return 0 }
        guard let enumerator = fileManager.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
            options: []
        ) else {
            throw HistoryStoreError.blobIO("cannot list the data directory")
        }
        // Listed first, then scrubbed: the directory doesn't change under the enumerator.
        let urls = enumerator.compactMap { $0 as? URL }
        var scrubbed = 0
        for url in urls {
            let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
            if values.isSymbolicLink == true {
                try fileManager.removeItem(at: url)
            } else if values.isRegularFile == true {
                try FileScrubber.scrub(at: url, afterZeroFill: afterZeroFill)
                scrubbed += 1
            }
        }
        try fileManager.removeItem(at: directory)
        Log.logger(.store).info("erased the data directory (\(scrubbed, privacy: .public) files scrubbed)")
        return scrubbed
    }
}
