import Foundation

/// The repository checkout, found from this file's path
/// (`<root>/Packages/ClipAnyKit/Tests/ClipSharedTests/RepositoryRoot.swift`).
enum RepositoryRoot {
    static let url: URL = .init(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // ClipSharedTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // ClipAnyKit
        .deletingLastPathComponent() // Packages
        .deletingLastPathComponent()

    /// The value of `settings.base.<key>` at the top level of `project.yml`, without quotes.
    static func projectBaseSetting(_ key: String) throws -> String? {
        let text = try String(contentsOf: url.appendingPathComponent("project.yml"), encoding: .utf8)
        var inSettings = false
        var inBase = false
        for line in text.components(separatedBy: .newlines) {
            if !line.hasPrefix(" "), !line.isEmpty, !line.hasPrefix("#") {
                inSettings = line == "settings:"
                inBase = false
                continue
            }
            if inSettings, line == "  base:" {
                inBase = true
                continue
            }
            guard inSettings, inBase, line.hasPrefix("    \(key):") else { continue }
            let value = line.dropFirst("    \(key):".count).trimmingCharacters(in: .whitespaces)
            return value.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }
        return nil
    }

    /// Every `.swift` file below the given repository-relative directories.
    static func swiftFiles(under directories: [String]) -> [URL] {
        directories.flatMap { directory -> [URL] in
            let base = url.appendingPathComponent(directory, isDirectory: true)
            guard let enumerator = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil) else {
                return []
            }
            return enumerator.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        }
    }
}
