import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipSearch

struct RegexSearchEngineTests {
    private let engine = RegexSearchEngine()

    private func doc(_ id: Int64, _ title: String, text: String? = nil, ocr: String? = nil) -> SearchDocument {
        SearchDocument(id: ItemID(id), title: title, text: text ?? title, ocrText: ocr)
    }

    @Test func testAnchoredPhonePattern() async throws {
        let docs = [doc(1, "555-1234"), doc(2, "call 555-1234"), doc(3, "note", text: "note\n555-1234")]

        // F-15 AC3: `^` and `$` anchor to the whole text, not to lines.
        let hits = try await engine.search(#"^\d{3}-\d{4}$"#, in: docs)

        #expect(hits.map(\.id) == [ItemID(1)])
        #expect(hits.first?.titleHighlights == [0 ..< 8])
        // Unanchored, all three match.
        #expect(try await engine.search(#"\d{3}-\d{4}"#, in: docs).map(\.id) == [ItemID(1), ItemID(2), ItemID(3)])
    }

    @Test func testInvalidPatternReturnsEmptyNoCrash() async throws {
        let docs = [doc(1, "(parenthesis)"), doc(2, "plain")]

        // F-15 AC4: "(" is not a valid pattern: no hits, no error.
        #expect(try await engine.search("(", in: docs).isEmpty)
        #expect(try await engine.search("[a-", in: docs).isEmpty)
        #expect(try await engine.search("*", in: docs).isEmpty)
        // An empty query lists everything.
        #expect(try await engine.search("", in: docs).map(\.id) == [ItemID(1), ItemID(2)])
    }

    @Test func testCaseInsensitive() async throws {
        let docs = [doc(1, "Invoice 2024"), doc(2, "RECEIPT")]

        #expect(try await engine.search("^invoice", in: docs).map(\.id) == [ItemID(1)])
        #expect(try await engine.search("receipt|INVOICE", in: docs).map(\.id) == [ItemID(1), ItemID(2)])
        #expect(try await engine.search("i", in: [doc(3, "Ii i")]).first?.titleHighlights == [0 ..< 1, 1 ..< 2, 3 ..< 4])
    }

    @Test func testMatchesTextAndOCRBeyondTitle() async throws {
        let deep = doc(1, "Notes", text: "Notes\n" + String(repeating: "x", count: 4500) + " zebra")
        let image = doc(2, "", text: "", ocr: "Total: 42 EUR")

        let hits = try await engine.search(#"zebra|\d+ eur"#, in: [deep, image])

        #expect(hits.map(\.id) == [ItemID(1), ItemID(2)])
        let highlights = hits.map(\.titleHighlights)
        #expect(highlights == [[], []])
    }

    /// A catastrophic pattern is stopped at the time limit; the search returns what it
    /// found, without hanging or crashing.
    @Test(.timeLimit(.minutes(1)))
    func testCatastrophicPatternBoundedByTimeLimit() async throws {
        let slow = RegexSearchEngine(timeLimit: .milliseconds(50))
        let docs = [doc(1, "aaaa")] + (2 ... 200).map { doc(Int64($0), String(repeating: "a", count: 40) + "b") }
        let start = ContinuousClock.now

        let hits = try await slow.search("(a+)+$", in: docs)

        #expect(ContinuousClock.now - start < .seconds(5))
        #expect(hits.map(\.id) == [ItemID(1)])
        #expect(RegexSearchEngine.defaultTimeLimit <= .milliseconds(250))
    }

    @Test func testCancelledSearchThrows() async {
        let docs = (0 ..< 1000).map { doc(Int64($0), "item \($0)") }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await RegexSearchEngine().search("item", in: docs)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    /// NFR-02 / NFR-07: the literal scalars every match needs, read conservatively.
    @Test func testRequiredLiterals() {
        func required(_ pattern: String) -> String {
            String(String.UnicodeScalarView(RegexLiterals.required(in: pattern.unicodeScalars)))
        }
        func branches(_ pattern: String) -> [String]? {
            RegexLiterals.branches(of: pattern)?.map { String(String.UnicodeScalarView($0)) }
        }
        #expect(required(".日本") == "日本")
        #expect(required("^a.b$") == "ab")
        #expect(required("ab?c*d+e") == "ade", "? and * make a literal optional; + doesn't")
        #expect(required("ab{0,2}") == "a", "a counted literal may be optional")
        #expect(required("x[日]本") == "x", "the scan stops at a class")
        #expect(required("x(日)?本") == "x", "the scan stops at a group")
        #expect(required("x\\d日") == "x", "the scan stops at an escape")
        #expect(branches("日|本") == ["日", "本"])
        #expect(branches("a(b|c)|d\\|e|\\Qf|g\\E") == ["a(b|c)", "d\\|e", "\\Qf|g\\E"], "only top-level | splits")
        #expect(branches("a|[|]") == ["a", "[|]"], "a | in a class doesn't split (T-116)")
        #expect(branches("a[b|c]d|e") == ["a[b|c]d", "e"])
        #expect(branches("[a[b|c]]|d") == ["[a[b|c]]", "d"], "nested sets")
        #expect(branches("[\\]|]|e") == ["[\\]|]", "e"], "an escaped ] stays in the class")
        #expect(branches("a|[(]|b") == ["a", "[(]", "b"], "a ( in a class is a literal")
        #expect(branches("[[:alpha:]|]|x") == ["[[:alpha:]|]", "x"], "a POSIX-style set")
        #expect(branches("[]|]|e") == nil, "a class starting with ]: no split")
        #expect(branches("[^]|]|e") == nil, "a class starting with ^]: no split")
        #expect(branches("a|[b") == nil, "an unterminated class")
        #expect(branches("a|(?x)b") == nil, "an inline flag: no split")
        #expect(branches("a)|b") == nil, "unbalanced")
        #expect(RegexLiterals.anchors(for: ".日|.本") != nil)
        #expect(RegexLiterals.anchors(for: ".日|.b") == nil, "a branch without an anchor may match anything")
        #expect(RegexLiterals.anchors(for: ".ab") == nil, "ASCII literals make no anchor")
        let anchors = RegexLiterals.anchors(for: ".日|.本")
        #expect(anchors?.mayMatch("x本") == true)
        #expect(anchors?.mayMatch(String(repeating: "lorem ", count: 100)) == false)
    }

    /// The pre-check never changes a result: seeded random patterns over random
    /// texts with case-related scalars give the same hits as ICU on every document.
    @Test func testLiteralPrefilterAgreesWithICU() async throws {
        var generator = SeededGenerator(seed: 0x4E6E_0779)
        let letters = Array("aAsSkK ßẞſﬁİıΣσςΐǰÅåΩωéÉ日本😀𐐀𐐨ᎠꭰǅǄǆ\u{212A}\u{2126}\u{212B}\u{301}\u{307}\u{308}ι".unicodeScalars)
        let syntax = Array(".^$?*+|()[]{}\\-,0123QE".unicodeScalars)
        func random(_ pool: [Unicode.Scalar], _ lengths: ClosedRange<Int>) -> String {
            String(String.UnicodeScalarView((0 ..< generator.next(in: lengths)).map { _ in
                pool[generator.next(in: 0 ... pool.count - 1)]
            }))
        }
        let docs = (0 ..< 60).map { doc(
            Int64($0),
            "t",
            text: random(letters, 0 ... 30),
            ocr: $0.isMultiple(of: 3) ? random(letters, 0 ... 10) : nil
        ) }
        var compared = 0
        var disagreements: [String] = []
        for _ in 0 ..< 1500 {
            let pattern = random(letters + syntax + letters, 1 ... 6)
            guard let expression = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let expected = docs.filter { document in
                ([document.text] + (document.ocrText.map { [$0] } ?? [])).contains { text in
                    expression.firstMatch(in: text, range: NSRange(location: 0, length: text.utf16.count)) != nil
                }
            }.map(\.id)
            let hits = try await engine.search(pattern, in: docs).map(\.id)
            compared += 1
            if hits != expected {
                disagreements.append(pattern.debugDescription)
            }
        }
        #expect(compared > 500)
        #expect(disagreements.isEmpty, "\(disagreements.count) of \(compared): \(disagreements.prefix(5))")
    }
}
