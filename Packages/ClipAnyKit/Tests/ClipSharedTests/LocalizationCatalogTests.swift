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

    /// F-56 AC2: English is the only language (human decision of 2026-11-26). Every entry
    /// of both catalogs has an English value and nothing else, so a translation added
    /// later fails here first.
    @Test func testCatalogsAreEnglishOnly() throws {
        for catalog in try Catalog.all() {
            #expect(!catalog.entries.isEmpty, "\(catalog.name)")
            for (key, entry) in catalog.entries {
                #expect(Set(entry.localizations.keys) == ["en"], "\(catalog.name): “\(key)” has \(entry.localizations.keys.sorted())")
            }
        }
    }

    /// F-56 AC1: whatever the system's language, the interface is in English and never
    /// shows a raw key. The compiled catalog has an English table only, so English is the
    /// language chosen for a German or Polish system; and every key is its English text,
    /// so even a failed lookup shows English.
    @Test func testOtherSystemLanguagesShowEnglish() throws {
        for catalog in try Catalog.all() {
            for (key, entry) in catalog.entries {
                #expect(entry.localizations["en"]?.stringUnit?.value == key, "\(catalog.name): the key “\(key)” isn't its English text")
            }
        }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("clipany-catalog-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let languages = try CompiledCatalog.compile(Catalog.url("Localizable"), in: directory)
        #expect(languages == ["en"])

        for preferences in [["de"], ["pl"], ["de-DE", "pl-PL"]] {
            #expect(Bundle.preferredLocalizations(from: languages, forPreferences: preferences) == ["en"], "\(preferences)")
        }
        let english = try #require(Bundle(url: directory.appendingPathComponent("en.lproj")))
        #expect(String(localized: "Launch at login", bundle: english) == "Launch at login")
        #expect(english.localizedString(forKey: "Storage", value: nil, table: nil) == "Storage")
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
}

/// The real catalog compiled with Xcode's `xcstringstool`.
private enum CompiledCatalog {
    /// Compiles `catalog` into `directory` and returns the languages it wrote a table
    /// for (one `<language>.lproj` folder each).
    static func compile(_ catalog: URL, in directory: URL) throws -> [String] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = ["xcstringstool", "compile", catalog.path, "--output-directory", directory.path]
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        return try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasSuffix(".lproj") }
            .map { String($0.dropLast(".lproj".count)) }
            .sorted()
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
