import Foundation

/// Read-only access to the copies of the committed `project.yml`, entitlements file and
/// `Package.resolved` that the build puts into this test bundle's resources, so
/// app-hosted tests can compare the built product with the project definition.
enum RepositoryFiles {
    enum Failure: Error, CustomStringConvertible {
        case missingResource(String)
        case missingSetting(String)

        var description: String {
            switch self {
            case let .missingResource(name): "test bundle has no resource \(name)"
            case let .missingSetting(key): "project.yml has no top-level settings.base.\(key)"
            }
        }
    }

    private final class BundleToken {}

    private static func url(_ name: String, _ ext: String) throws -> URL {
        guard let url = Bundle(for: BundleToken.self).url(forResource: name, withExtension: ext) else {
            throw Failure.missingResource("\(name).\(ext)")
        }
        return url
    }

    static func projectYML() throws -> String {
        try String(contentsOf: url("project", "yml"), encoding: .utf8)
    }

    /// A file of `Tests/ClipAnyAppTests/Fixtures`.
    static func fixture(_ name: String, _ ext: String) throws -> Data {
        try Data(contentsOf: url(name, ext))
    }

    /// The identities of the packages in `Packages/ClipAnyKit/Package.resolved`.
    static func resolvedPackageIdentities() throws -> Set<String> {
        let data = try Data(contentsOf: url("Package", "resolved"))
        let object = try JSONSerialization.jsonObject(with: data)
        guard let pins = (object as? [String: Any])?["pins"] as? [[String: Any]] else {
            throw Failure.missingResource("pins in Package.resolved")
        }
        return Set(pins.compactMap { $0["identity"] as? String })
    }

    /// The app's entitlements file.
    static func entitlements() throws -> [String: Any] {
        try entitlements(named: "clipAny")
    }

    /// The ad-hoc release's entitlements file (T-114), passed on the command line only.
    static func adHocReleaseEntitlements() throws -> [String: Any] {
        try entitlements(named: "clipAny-AdHoc")
    }

    private static func entitlements(named name: String) throws -> [String: Any] {
        let data = try Data(contentsOf: url(name, "entitlements"))
        let plist = try PropertyListSerialization.propertyList(from: data, format: nil)
        guard let entitlements = plist as? [String: Any] else { throw Failure.missingResource("a dictionary in \(name).entitlements") }
        return entitlements
    }

    /// The value of `settings.base.<key>` at the top level of `project.yml`
    /// (four-space indentation under `settings:` / `base:`), without quotes.
    static func projectBaseSetting(_ key: String) throws -> String {
        let lines = try projectYML().components(separatedBy: .newlines)
        var inSettings = false
        var inBase = false
        for line in lines {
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
        throw Failure.missingSetting(key)
    }
}
