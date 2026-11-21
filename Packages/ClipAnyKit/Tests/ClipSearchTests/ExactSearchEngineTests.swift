import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipSearch

struct ExactSearchEngineTests {
    private let engine = ExactSearchEngine()

    private func doc(_ id: Int64, _ title: String, text: String? = nil, ocr: String? = nil) -> SearchDocument {
        SearchDocument(id: ItemID(id), title: title, text: text ?? title, ocrText: ocr)
    }

    @Test func testCaseInsensitiveSubstring() async throws {
        let docs = [doc(1, "Invoice 2024"), doc(2, "Receipt")]

        // F-14 AC1: "inv" lists only "Invoice 2024".
        #expect(try await engine.search("inv", in: docs).map(\.id) == [ItemID(1)])
        #expect(try await engine.search("INV", in: docs).map(\.id) == [ItemID(1)])
        #expect(try await engine.search("e", in: docs).map(\.id) == [ItemID(1), ItemID(2)])
        #expect(try await engine.search("2024", in: docs).first?.titleHighlights == [8 ..< 12])
        #expect(try await engine.search("invoices", in: docs).isEmpty)
    }

    @Test func testMatchDeepInLongText() async throws {
        // F-14 AC2: a 5,000-character item with "zebra" at position 4,500.
        var text = "Long document\n" + String(repeating: "lorem ipsum ", count: 500)
        text = String(text.prefix(4500)) + "zebra" + String(repeating: "x", count: 495)
        #expect(text.count == 5000)
        let docs = [doc(1, "Long document", text: text), doc(2, "Other")]

        let hits = try await engine.search("zebra", in: docs)

        #expect(hits.map(\.id) == [ItemID(1)])
        // The match is beyond the title, so nothing is highlighted.
        #expect(hits.first?.titleHighlights == [])
    }

    @Test func testExactDoesNotFuzzyMatch() async throws {
        let docs = [doc(1, "hello world")]

        // F-15 AC1: "hlo" is a subsequence, not a substring.
        #expect(try await engine.search("hlo", in: docs).isEmpty)
        #expect(try await engine.search("lo w", in: docs).map(\.id) == [ItemID(1)])
    }

    @Test func testHighlightsAllOccurrencesInTitle() async throws {
        let title = "Ab ab 👍AB x aB"
        let hits = try await engine.search("ab", in: [doc(1, title)])

        let ranges = try #require(hits.first?.titleHighlights)
        // UTF-16 offsets: the emoji is two code units.
        #expect(ranges == [0 ..< 2, 3 ..< 5, 8 ..< 10, 13 ..< 15])
        let nsTitle = title as NSString
        for range in ranges {
            #expect(nsTitle.substring(with: NSRange(location: range.lowerBound, length: range.count)).lowercased() == "ab")
        }
        // Non-overlapping, left to right.
        #expect(HighlightRanges.exact("aa", in: "aaaa a") == [0 ..< 2, 2 ..< 4])
        #expect(HighlightRanges.exact("", in: "abc").isEmpty)
        #expect(HighlightRanges.exact("é", in: "Café CAFÉ") == [3 ..< 4, 8 ..< 9])
    }

    @Test func testMatchesOCRText() async throws {
        let image = doc(1, "", text: "", ocr: "Quarterly Report Q3")
        let plain = doc(2, "", text: "")

        #expect(try await engine.search("quarterly", in: [image, plain]).map(\.id) == [ItemID(1)])
        #expect(try await engine.search("report q3", in: [image, plain]).first?.titleHighlights == [])
    }

    @Test func testCustomTitleMatches() async throws {
        let renamed = SearchDocument(id: ItemID(1), title: "Server password", text: "hunter2")
        #expect(try await engine.search("server", in: [renamed]).map(\.id) == [ItemID(1)])
        #expect(try await engine.search("", in: [renamed]).map(\.id) == [ItemID(1)])
    }

    @Test func testCancelledSearchThrows() async {
        let docs = (0 ..< 1000).map { doc(Int64($0), "item \($0)") }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await ExactSearchEngine().search("item", in: docs)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    /// NFR-02: the ASCII fast path gives exactly Foundation's case-insensitive literal
    /// answer. A byte scan decides hits and misses in ASCII text; a miss in text with
    /// non-ASCII characters asks Foundation, whose case folding matches "ß" ~ "ss",
    /// Kelvin "K" ~ "k", "ﬁ" ~ "fi" and "ſ" ~ "s".
    @Test func testASCIIFastPathAgreesWithFoundation() async throws {
        let cases: [(text: String, query: String)] = [
            ("Invoice 2024", "INV"), ("Invoice 2024", "voice 20"), ("Invoice 2024", "invoices"),
            ("strasse", "STRASSE"), ("stra\u{DF}e", "strasse"), ("\u{212A}elvin", "kelvin"), ("\u{FB01}le", "file"),
            ("\u{17F}un", "sun"), ("\u{130}stanbul", "istanbul"), ("cafe\u{301}", "cafe"), ("Café", "cafe"),
            ("emoji 😀 then text", "THEN"), ("emoji 😀", "absent"), ("a\u{0}b", "a\u{0}b"), ("short", "much longer query"),
            ("", "x"), ("[brackets] and $", "] AND $"), ("tab\there", "B\tH"),
        ]
        for (text, query) in cases {
            let foundation = text.range(of: query, options: [.caseInsensitive, .literal]) != nil
            #expect(ExactQuery(query).contains(text) == foundation, "\(text) / \(query)")
            #expect(ExactSearchEngine.matches(query, doc(1, "t", text: text)) == (foundation || "t".contains(query)))
        }
        #expect(ASCIIQuery("") == nil)
        #expect(ASCIIQuery("café") == nil, "a non-ASCII query never takes the ASCII byte scan of itself")
        #expect(ASCIIQuery("abc")?.find(in: "xxABCxx") == .found)
        #expect(ASCIIQuery("abc")?.find(in: "xxABxCx") == .notFound, "ASCII text: the miss is certain")
        #expect(ASCIIQuery("abc")?.find(in: "xx😀xx") == .undecided, "non-ASCII text: undecided")
        #expect(ExactQuery("café").contains("Straße") == false)
        #expect(ExactQuery("CAFÉ").contains("Café au lait"))
        // Through the engine, with a long ASCII document and a deep match.
        let long = String(repeating: "lorem ipsum ", count: 10000) + "Needle"
        #expect(try await engine.search("NEEDLE", in: [doc(1, "x", text: long), doc(2, "y")]).map(\.id) == [ItemID(1)])
    }

    /// NFR-02 / NFR-07: the fast paths for non-ASCII queries (a case-folded ASCII scan,
    /// and the case-related anchor scalars) give Foundation's answer for every pair:
    /// tricky case pairs by hand, then seeded random texts and queries.
    @Test func testNonASCIIFastPathsAgreeWithFoundation() async throws {
        let tricky = [
            "Straße", "STRASSE", "straẞe", "\u{212A}elvin", "Kelvin", "\u{FB01}le", "file", "\u{17F}un", "İstanbul", "istanbul",
            "ΣΊΣΥΦΟΣ", "σίσυφος", "σίσυφος", "ǰ", "J\u{30C}", "ΐ", "Ꭰ", "ꭰ", "𐐀𐐨", "𐐨𐐀", "Café", "CAFÉ", "cafe\u{301}",
            "日本語のテキスト", "😀 emoji", "ﬀ", "FF", "Ǆ", "ǅ", "ǆ", "Ω", "\u{2126}", "Å", "\u{212B}", "a\u{0}b", "",
        ]
        var pairs: [(text: String, query: String)] = []
        for text in tricky {
            for query in tricky where !query.isEmpty {
                pairs.append((text, query))
                pairs.append(("prefix " + text + " suffix", query))
            }
        }
        var generator = SeededGenerator(seed: 0xE4AC_7F01)
        let pool = Array("aAsSkKiI ßẞſﬁﬀİıΣσςΐǰÅåΩωéÉ日本😀𐐀𐐨ᎠꭰǅǄǆ\u{212A}\u{2126}\u{212B}\u{301}\u{307}".unicodeScalars)
        for _ in 0 ..< 3000 {
            let text = String(String.UnicodeScalarView((0 ..< generator.next(in: 0 ... 40)).map { _ in
                pool[generator.next(in: 0 ... pool.count - 1)]
            }))
            let scalars = Array(text.unicodeScalars)
            let query: String
            if !scalars.isEmpty, generator.next(in: 0 ... 1) == 0 {
                let start = generator.next(in: 0 ... scalars.count - 1)
                let end = generator.next(in: start + 1 ... scalars.count)
                let slice = String(String.UnicodeScalarView(scalars[start ..< end]))
                query = generator.next(in: 0 ... 1) == 0 ? slice.uppercased() : slice.lowercased()
            } else {
                query = String(String.UnicodeScalarView((1 ... generator.next(in: 1 ... 4)).map { _ in
                    pool[generator.next(in: 0 ... pool.count - 1)]
                }))
            }
            guard !query.isEmpty else { continue }
            pairs.append((text, query))
        }
        var disagreements: [String] = []
        for (text, query) in pairs {
            let foundation = text.range(of: query, options: [.caseInsensitive, .literal]) != nil
            if ExactQuery(query).contains(text) != foundation {
                disagreements.append("\(text.debugDescription) / \(query.debugDescription): Foundation \(foundation)")
            }
        }
        #expect(disagreements.isEmpty, "\(disagreements.count) of \(pairs.count): \(disagreements.prefix(5))")
        // An ASCII text never contains a CJK query, without asking Foundation.
        let anchors = try #require(ScalarAnchors("日本"))
        #expect(!anchors.mayMatch(String(repeating: "lorem ipsum ", count: 1000)))
        #expect(anchors.mayMatch("x 日本 y"))
        #expect(ScalarAnchors("\u{17F}") == nil, "ſ is related to ASCII s: no useful anchor")
        // Through the engine: a long ASCII document, a deep non-ASCII match.
        let long = String(repeating: "lorem ipsum ", count: 10000)
        let hits = try await engine.search("CAFÉ 😀", in: [doc(1, "x", text: long), doc(2, "y", text: long + "café 😀")])
        #expect(hits.map(\.id) == [ItemID(2)])
    }
}
