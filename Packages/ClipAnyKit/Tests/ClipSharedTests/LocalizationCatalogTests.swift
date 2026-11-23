import Foundation
import Testing

/// The String Catalogs (NFR-15, F-56): `App/Resources/Localizable.xcstrings` holds every
/// user-facing string of the app and its modules (they look it up in the app's bundle),
/// `App/Resources/AppShortcuts.xcstrings` the App Shortcut phrases.
struct LocalizationCatalogTests {
    /// NFR-15: no stale, new or unreviewed entry, an English value for every key, and the
    /// catalog holds exactly the strings the sources use.
    @Test func testNoStaleOrMissingEntries() throws {
        for catalog in try Catalog.all() {
            #expect(catalog.sourceLanguage == "en")
            #expect(!catalog.entries.isEmpty, "\(catalog.name)")
            for (key, entry) in catalog.entries {
                #expect(entry.extractionState != "stale", "\(catalog.name): “\(key)” is stale")
                #expect(entry.comment?.isEmpty == false, "\(catalog.name): “\(key)” has no comment for translators")
                #expect(entry.localizations["en"]?.stringUnit?.value.isEmpty == false, "\(catalog.name): “\(key)” has no English value")
                for (language, localization) in entry.localizations {
                    #expect(localization.stringUnit?.state == "translated", "\(catalog.name): “\(key)” (\(language)) isn't translated")
                }
            }
        }
        let keys = try Set(Catalog.localizable().entries.keys.map(Catalog.normalized))
        let used = try SourceStrings.keys(under: ["App/Sources", "Packages/ClipAnyKit/Sources"])
        #expect(used.count > 250, "the scan found the sources' strings")
        #expect(used.subtracting(keys).isEmpty, "in the sources but not in the catalog: \(used.subtracting(keys).sorted())")
        #expect(keys.subtracting(used).isEmpty, "in the catalog but not in the sources: \(keys.subtracting(used).sorted())")

        let phrases = try Set(Catalog.appShortcuts().entries.keys)
        let usedPhrases = try SourceStrings.appShortcutPhrases()
        #expect(phrases == usedPhrases, "App Shortcut phrases")
    }

    /// F-56 AC1: every Settings string has a German translation, with the same arguments
    /// as the English one. So has every other string (German popups and alerts).
    @Test func testGermanCatalogCoversSettings() throws {
        let catalog = try Catalog.localizable()
        let settings = try SourceStrings.keys(under: ["Packages/ClipAnyKit/Sources/ClipSettingsUI"])
        #expect(settings.count > 150)
        let german = Dictionary(uniqueKeysWithValues: catalog.entries.map { (Catalog.normalized($0.key), $0.value.localizations["de"]) })
        for key in settings {
            #expect(german[key]??.stringUnit?.value.isEmpty == false, "Settings: no German for “\(key)”")
        }
        for catalog in try Catalog.all() {
            for (key, entry) in catalog.entries {
                let german = try #require(entry.localizations["de"]?.stringUnit?.value, "\(catalog.name): no German for “\(key)”")
                let english = try #require(entry.localizations["en"]?.stringUnit?.value)
                #expect(Catalog.arguments(in: german) == Catalog.arguments(in: english), "\(catalog.name): “\(key)” → “\(german)”")
            }
        }
        // The names and units that are the same in both languages; anything else equal to
        // its English is a forgotten translation.
        let same = Set(catalog.entries.filter { $0.value.localizations["de"]?.stringUnit?.value == $0.key }.keys)
        #expect(same == ["Mission Control", "Popup", "Position", "Standard", "Text", "Updates", "ms", "—"])
    }

    /// F-56 AC2: a string without a German translation shows in English, never as a raw
    /// key: the key is the English text itself, which is what the lookup returns for a
    /// string that the German table lacks. Checked on the compiled catalog.
    @Test func testMissingTranslationFallsBackToEnglish() throws {
        for catalog in try Catalog.all() {
            for (key, entry) in catalog.entries {
                #expect(entry.localizations["en"]?.stringUnit?.value == key, "\(catalog.name): the key “\(key)” isn't its English text")
            }
        }
        let missing = "Launch at login"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("clipany-catalog-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let german = try CompiledCatalog.compile(Catalog.url("Localizable"), removingGermanOf: missing, in: directory)

        #expect(german.localizedString(forKey: "General", value: nil, table: nil) == "Allgemein")
        #expect(german.localizedString(forKey: missing, value: nil, table: nil) == "Launch at login")
        #expect(String(localized: "Launch at login", bundle: german) == "Launch at login")
        #expect(String(localized: "Storage", bundle: german) == "Speicher")
    }
}

// MARK: - Reading the catalogs

private struct CatalogEntry: Decodable {
    let comment: String?
    let extractionState: String?
    let localizations: [String: CatalogLocalization]
}

private struct CatalogLocalization: Decodable {
    let stringUnit: CatalogUnit?
}

private struct CatalogUnit: Decodable {
    let state: String
    let value: String
}

private struct Catalog: Decodable {
    let sourceLanguage: String
    let strings: [String: CatalogEntry]
    var name = ""

    enum CodingKeys: CodingKey {
        case sourceLanguage, strings
    }

    var entries: [String: CatalogEntry] {
        strings
    }

    static func url(_ name: String) -> URL {
        RepositoryRoot.url.appendingPathComponent("App/Resources/\(name).xcstrings")
    }

    private static func load(_ name: String) throws -> Catalog {
        var catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: url(name)))
        catalog.name = name
        return catalog
    }

    static func localizable() throws -> Catalog {
        try load("Localizable")
    }

    static func appShortcuts() throws -> Catalog {
        try load("AppShortcuts")
    }

    static func all() throws -> [Catalog] {
        try [localizable(), appShortcuts()]
    }

    /// The key with every argument written as `%@`.
    static func normalized(_ key: String) -> String {
        key.replacing(/%(?:\d+\$)?(?:@|lld)/, with: "%@")
    }

    /// The arguments of a format string, sorted ("%@", "%lld", "${applicationName}").
    static func arguments(in text: String) -> [String] {
        text.matches(of: /%(?:\d+\$)?(?:@|lld)|\$\{applicationName\}/)
            .map { String($0.output).replacing(/\d+\$/, with: "") }
            .sorted()
    }
}

/// The real catalog compiled with Xcode's `xcstringstool`.
private enum CompiledCatalog {
    /// The German table as a bundle, without `key`'s German translation.
    static func compile(_ catalog: URL, removingGermanOf key: String, in directory: URL) throws -> Bundle {
        var root = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: catalog)) as? [String: Any])
        var strings = try #require(root["strings"] as? [String: Any])
        var entry = try #require(strings[key] as? [String: Any])
        var localizations = try #require(entry["localizations"] as? [String: Any])
        #expect(localizations.removeValue(forKey: "de") != nil)
        entry["localizations"] = localizations
        strings[key] = entry
        root["strings"] = strings
        let copy = directory.appendingPathComponent("Localizable.xcstrings")
        try JSONSerialization.data(withJSONObject: root).write(to: copy)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = ["xcstringstool", "compile", copy.path, "--output-directory", directory.path]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        return try #require(Bundle(url: directory.appendingPathComponent("de.lproj")))
    }
}

// MARK: - Reading the sources

/// The localised strings in the Swift sources: the literals of `String(localized:)` and
/// `LocalizedStringResource(…)`, with every interpolation as `%@`
/// (``Catalog/normalized(_:)`` does the same to the catalog's `%lld`).
private enum SourceStrings {
    static func keys(under directories: [String]) throws -> Set<String> {
        var keys: Set<String> = []
        for file in RepositoryRoot.swiftFiles(under: directories) {
            let source = try String(contentsOf: file, encoding: .utf8)
            for match in source.matches(of: /(?:localized:|LocalizedStringResource\(|LocalizedStringResource = \.init\()\s*(?=")/) {
                let literal = Substring(source[match.range.upperBound...])
                keys.insert(key(of: literal))
            }
        }
        return keys
    }

    static func appShortcutPhrases() throws -> Set<String> {
        let file = RepositoryRoot.url.appendingPathComponent("App/Sources/Intents/ClipAnyShortcuts.swift")
        let source = try String(contentsOf: file, encoding: .utf8)
        return Set(source.matches(of: /phrases: \["([^"]+)"\]/).map { match in
            String(match.output.1).replacing("\\(.applicationName)", with: "${applicationName}")
        })
    }

    /// The catalog key of the string literal that `source` starts with.
    private static func key(of source: Substring) -> String {
        let isMultiline = source.hasPrefix("\"\"\"")
        let body = source.dropFirst(isMultiline ? 3 : 1)
        var key = ""
        var index = body.startIndex
        while index < body.endIndex {
            let character = body[index]
            if character == "\"", !isMultiline || body[index...].hasPrefix("\"\"\"") {
                break
            }
            index = body.index(after: index)
            guard character == "\\", index < body.endIndex else {
                key.append(character)
                continue
            }
            let escaped = body[index]
            index = body.index(after: index)
            switch escaped {
            case "(":
                skipInterpolation(in: body, from: &index)
                key += "%@"
            case "\n": // a multi-line literal's line continuation, then indentation
                index = body[index...].firstIndex { $0 != " " } ?? body.endIndex
            case "n": key += "\n"
            default: key.append(escaped)
            }
        }
        guard isMultiline else { return key }
        // The closing delimiter's indentation is removed from every line.
        let lines = key.split(separator: "\n", omittingEmptySubsequences: false).map { $0.drop { $0 == " " } }
        return lines.joined(separator: "\n").trimmingCharacters(in: .newlines)
    }

    private static func skipInterpolation(in body: Substring, from index: inout Substring.Index) {
        var depth = 1
        while index < body.endIndex {
            let character = body[index]
            index = body.index(after: index)
            depth += character == "(" ? 1 : character == ")" ? -1 : 0
            if depth == 0 {
                break
            }
        }
    }
}
