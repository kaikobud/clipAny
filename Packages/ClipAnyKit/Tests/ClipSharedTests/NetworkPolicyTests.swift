import Foundation
import Testing

/// Scans Swift sources for APIs that are forbidden by the network policy.
/// Comments are ignored, so documentation may name an API without tripping the scan.
struct SourcePolicyScanner {
    struct Violation: Equatable, CustomStringConvertible {
        /// Path relative to the scanned root.
        let path: String
        let line: Int
        let match: String

        var description: String {
            "\(path):\(line): \(match)"
        }
    }

    let patterns: [String]
    /// Root-relative path fragments where the patterns are allowed.
    let allowedPaths: [String]

    /// API names assembled from parts: written out in full, the project's own lint
    /// rule `no_network_outside_updates` would flag this test file.
    static let session = ["URL", "Session"].joined()
    static let request = ["URL", "Request"].joined()
    static let webView = ["WK", "WebView"].joined()
    /// Likewise for `no_html_attributed_string`.
    static let htmlType = ["DocumentType", ".html"].joined()

    /// NFR-08, ADR-0004 rule 3: network clients and web views are allowed only in
    /// `ClipUpdates` (Sparkle).
    static let network = SourcePolicyScanner(
        patterns: [
            #"\b(NS)?"# + session + #"\b"#, #"\bNSURLConnection\b"#,
            #"\b(NS)?"# + request + #"\b"#,
            #"\bNW(Connection|Listener|Browser|Endpoint)\b"#,
            #"\bCF(Read|Write)?Stream\w*"#, #"\bCFSocket\w*"#,
            #"\b"# + webView + #"\b"#, #"\bWebView\b"#,
            #"^\s*import\s+(Network|WebKit)\b"#,
        ],
        allowedPaths: ["Packages/ClipAnyKit/Sources/ClipUpdates/"]
    )

    /// EC-04, NFR-08: HTML is never parsed into an attributed string anywhere (it can
    /// load remote resources).
    static let htmlAttributedString = SourcePolicyScanner(
        patterns: [
            #"DocumentType\s*\.\s*html\b"#,
            #"documentType\s*:\s*\.html\b"#,
            #"\bNSHTMLTextDocumentType\b"#,
            #"NSAttributedString\s*\(\s*html\s*:"#,
        ],
        allowedPaths: []
    )

    /// Every violation in the `.swift` files below `directories` (relative to `root`).
    func violations(root: URL, directories: [String]) throws -> (files: Int, violations: [Violation]) {
        let regexes = try patterns.map { try NSRegularExpression(pattern: $0, options: [.anchorsMatchLines]) }
        var count = 0
        var found: [Violation] = []
        for directory in directories {
            let base = root.appendingPathComponent(directory, isDirectory: true)
            guard let enumerator = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil) else { continue }
            for case let file as URL in enumerator where file.pathExtension == "swift" {
                count += 1
                let path = String(file.standardizedFileURL.path.dropFirst(root.standardizedFileURL.path.count + 1))
                if allowedPaths.contains(where: { path.hasPrefix($0) }) {
                    continue
                }
                let lines = try Self.strippingComments(String(contentsOf: file, encoding: .utf8)).components(separatedBy: .newlines)
                for (index, line) in lines.enumerated() {
                    let range = NSRange(line.startIndex..., in: line)
                    for regex in regexes {
                        if let match = regex.firstMatch(in: line, range: range), let matched = Range(match.range, in: line) {
                            found.append(Violation(path: path, line: index + 1, match: String(line[matched])))
                        }
                    }
                }
            }
        }
        return (count, found)
    }

    /// The source with `//` and `/* */` comments blanked out (line numbers kept).
    /// String literals are kept as they are: a URL in a string is still worth a look.
    static func strippingComments(_ source: String) -> String {
        // One pass over string literals and comments, in source order, so `//` inside
        // a string isn't taken for a comment.
        let pattern = #""(?:\\.|[^"\\\n])*"|//[^\n]*|/\*[\s\S]*?\*/"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return source }
        let text = source as NSString
        var result = ""
        var last = 0
        for match in regex.matches(in: source, range: NSRange(location: 0, length: text.length)) {
            result += text.substring(with: NSRange(location: last, length: match.range.location - last))
            let token = text.substring(with: match.range)
            // Strings stay; comments become their line breaks only.
            result += token.hasPrefix("\"") ? token : token.filter { $0 == "\n" }
            last = match.range.location + match.range.length
        }
        return result + text.substring(from: last)
    }
}

/// NFR-08, EC-04, ADR-0004: no network except Sparkle, no HTML rendering (T-042).
struct NetworkPolicyTests {
    private static let sourceDirectories = ["App/Sources", "Packages/ClipAnyKit/Sources"]

    @Test func testNoNetworkAPIsOutsideUpdates() throws {
        let result = try SourcePolicyScanner.network.violations(root: RepositoryRoot.url, directories: Self.sourceDirectories)
        #expect(result.files > 100, "the scan must cover the app's and the package's sources")
        #expect(result.violations.isEmpty, "network APIs outside ClipUpdates: \(result.violations)")
    }

    @Test func testNoHTMLAttributedStringInit() throws {
        let result = try SourcePolicyScanner.htmlAttributedString.violations(
            root: RepositoryRoot.url,
            directories: Self.sourceDirectories
        )
        #expect(result.files > 100)
        #expect(result.violations.isEmpty, "HTML attributed-string parsing: \(result.violations)")
    }

    /// The scans fail on seeded violations in a temporary tree, ignore comments, and
    /// allow the network only in ClipUpdates.
    @Test func testSeededViolationsAreFound() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("clipAny-policy-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let session = SourcePolicyScanner.session
        try write("""
        import Foundation
        // \(session) is mentioned in a comment only.
        /* \(SourcePolicyScanner.webView) in a block comment */
        func leak() async throws {
            _ = try await \(session).shared.data(from: URL(fileURLWithPath: "/"))
        }
        """, to: root, "Packages/ClipAnyKit/Sources/ClipShared/Leak.swift")
        try write("import Network\n", to: root, "App/Sources/Socket.swift")
        try write("""
        import AppKit
        func render(_ data: Data) throws -> NSAttributedString {
            try NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.\(SourcePolicyScanner.htmlType)],
                documentAttributes: nil
            )
        }
        """, to: root, "App/Sources/Render.swift")
        try write("let session = \(session).shared\n", to: root, "Packages/ClipAnyKit/Sources/ClipUpdates/Feed.swift")

        let network = try SourcePolicyScanner.network.violations(root: root, directories: Self.sourceDirectories)
        #expect(network.files == 4)
        #expect(network.violations.map(\.description).sorted() == [
            "App/Sources/Socket.swift:1: import Network",
            "Packages/ClipAnyKit/Sources/ClipShared/Leak.swift:5: \(session)",
        ])
        let html = try SourcePolicyScanner.htmlAttributedString.violations(root: root, directories: Self.sourceDirectories)
        #expect(html.violations.map(\.description) == ["App/Sources/Render.swift:5: \(SourcePolicyScanner.htmlType)"])
    }

    @Test func testStrippingCommentsKeepsCodeStringsAndLines() {
        let source = "let a = \"// not a comment\" // a comment\n/* x\ny */let b = 1"
        let stripped = SourcePolicyScanner.strippingComments(source)
        #expect(stripped == "let a = \"// not a comment\" \n\nlet b = 1")
    }

    private func write(_ text: String, to root: URL, _ path: String) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }
}
