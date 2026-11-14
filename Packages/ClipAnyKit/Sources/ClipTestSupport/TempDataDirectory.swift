import ClipShared
import Foundation

/// A unique temporary stand-in for the data directory (architecture §11), so tests
/// never touch `~/Library/Application Support/clipAny`. Call ``remove()`` when done.
public struct TempDataDirectory: Sendable {
    public let url: URL

    /// ``url`` as ``AppPaths``.
    public var paths: AppPaths {
        AppPaths.rooted(at: url)
    }

    /// Creates `<tmp>/clipAny-tests-<uuid>/`.
    public init(fileManager: FileManager = .default) throws {
        let url = fileManager.temporaryDirectory
            .appendingPathComponent("clipAny-tests-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        self.url = url.standardizedFileURL
    }

    /// Every regular file below ``url``, recursively, including hidden ones.
    public func allFiles(fileManager: FileManager = .default) -> [URL] {
        guard let enumerator = fileManager.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: []
        ) else { return [] }
        return enumerator.compactMap { element in
            guard let file = element as? URL,
                  (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
            else { return nil }
            return file
        }
    }

    /// The files below ``url`` whose bytes contain `needle` (a `grep -a` over the directory).
    public func filesContaining(_ needle: Data, fileManager: FileManager = .default) throws -> [URL] {
        try allFiles(fileManager: fileManager).filter { file in
            try Data(contentsOf: file).range(of: needle) != nil
        }
    }

    public func remove(fileManager: FileManager = .default) {
        try? fileManager.removeItem(at: url)
    }
}
