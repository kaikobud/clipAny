import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipSearch

struct FuzzySearchEngineTests {
    private let engine = FuzzySearchEngine()

    private func doc(_ id: Int64, _ title: String, text: String? = nil, ocr: String? = nil) -> SearchDocument {
        SearchDocument(id: ItemID(id), title: title, text: text ?? title, ocrText: ocr)
    }

    private func score(_ query: String, _ title: String) throws -> Int {
        try #require(FuzzyPattern(query)?.match(in: title, highlighting: false)).score
    }

    @Test func testHloMatchesHelloWorld() async throws {
        let docs = [doc(1, "hello world"), doc(2, "help"), doc(3, "low")]

        // F-15 AC2: "hlo" is a subsequence of "hello world" (h…l…o).
        #expect(try await engine.search("hlo", in: docs).map(\.id) == [ItemID(1)])
        // Order matters: "olh" is not.
        #expect(try await engine.search("olh", in: docs).isEmpty)
        // An empty query lists everything.
        #expect(try await engine.search("", in: docs).map(\.id) == docs.map(\.id))
    }

    @Test func testHlwdMatchesHelloWorldNotHelp() async throws {
        let docs = [doc(1, "hello world"), doc(2, "help")]

        // F-15 AC7: h…l…w…d in order.
        let hits = try await engine.search("hlwd", in: docs)

        #expect(hits.map(\.id) == [ItemID(1)])
        #expect(try #require(hits.first).score > 0)
    }

    @Test func testScoresConsecutiveAndBoundaryHigher() throws {
        // Consecutive characters beat scattered ones.
        #expect(try score("abc", "xxabcxx") > score("abc", "xaxbxcx"))
        // A match at a word boundary beats one inside a word.
        #expect(try score("fb", "foo bar") > score("fb", "fooxbar"))
        #expect(try score("fb", "foo_bar") > score("fb", "fooxbar"))
        // A camelCase hump counts as a boundary.
        #expect(try score("fb", "fooBar") > score("fb", "fooxbar"))
        // The haystack's first character scores higher still.
        #expect(try score("f", "foo") > score("f", "x foo"))
        // Longer gaps cost more.
        #expect(try score("ab", "a-b") > score("ab", "a---b"))
        // The exact numbers (ADR-0005): f(16 + 16 first) + o(16 + 8 consecutive) = 56.
        #expect(try score("fo", "foo") == 56)
        // h(16 + 16) gap(-3, -1) w(16 + 8 boundary) = 52 over the tight window "h w".
        #expect(try score("hw", "h  w") == 52)
    }

    @Test func testRanksBetterMatchesHigher() async throws {
        let docs = [doc(1, "axbxcxdxe scattered"), doc(2, "abc consecutive"), doc(3, "x abc after a boundary")]
        let hits = try await engine.search("abc", in: docs)

        // Hits stay in document order (stable); the score tells them apart.
        #expect(hits.map(\.id) == [ItemID(1), ItemID(2), ItemID(3)])
        let scores = Dictionary(uniqueKeysWithValues: hits.map { ($0.id, $0.score) })
        #expect(try #require(scores[ItemID(2)]) > #require(scores[ItemID(3)]))
        #expect(try #require(scores[ItemID(3)]) > #require(scores[ItemID(1)]))
    }

    @Test func testTightestWindowIsScored() throws {
        // The forward scan ends at the first "c"; the backward scan picks the "ab"
        // just before it, not the "a" at the start.
        let match = try #require(FuzzyPattern("abc")?.match(in: "a xx abc", highlighting: true))
        #expect(match.highlights == [5 ..< 8])
    }

    @Test func testHighlightsMatchedCharacters() async throws {
        // F-16 with Fuzzy: each matched character, adjacent ones merged.
        let hits = try await engine.search("hlo", in: [doc(1, "hello world")])
        #expect(hits.first?.titleHighlights == [0 ..< 1, 2 ..< 3, 4 ..< 5])
        #expect(try await engine.search("wor", in: [doc(1, "hello world")]).first?.titleHighlights == [6 ..< 9])

        // UTF-16 offsets: the emoji is two code units.
        let emoji = try await engine.search("hi", in: [doc(2, "👍 hi")])
        #expect(emoji.first?.titleHighlights == [3 ..< 5])
        let astral = try await engine.search("👍i", in: [doc(3, "a👍 hi")])
        #expect(astral.first?.titleHighlights == [1 ..< 3, 5 ..< 6])

        // A match only in the text (beyond the title) or in OCR text lists the item
        // without highlights.
        let deep = doc(4, "Notes", text: "Notes\n" + String(repeating: "x", count: 5000) + " zebra", ocr: nil)
        let image = doc(5, "", text: "", ocr: "Quarterly report")
        let found = try await engine.search("zbra", in: [deep, image])
        #expect(found.map(\.id) == [ItemID(4)])
        #expect(found.first?.titleHighlights == [])
        #expect(try await engine.search("qrep", in: [deep, image]).map(\.id) == [ItemID(5)])
    }

    @Test func testCaseInsensitive() async throws {
        let docs = [doc(1, "Hello World"), doc(2, "CAFÉ CRÈME"), doc(3, "ΣΟΦΙΑ")]

        #expect(try await engine.search("hw", in: docs).map(\.id) == [ItemID(1)])
        #expect(try await engine.search("HW", in: docs).map(\.id) == [ItemID(1)])
        #expect(try await engine.search("hELLo", in: docs).map(\.id) == [ItemID(1)])
        #expect(try await engine.search("écrè", in: docs).map(\.id) == [ItemID(2)])
        #expect(try await engine.search("σφ", in: docs).map(\.id) == [ItemID(3)])
    }

    @Test func testQueryOver64FallsBackToExact() async throws {
        let long = String(repeating: "ab", count: 40) // 80 scalars
        let substring = doc(1, "x" + long + "y")
        let subsequenceOnly = doc(2, long.map { "\($0)-" }.joined())
        #expect(FuzzySearchEngine.maxQueryLength == 64)

        // NFR-07: past the limit the query is an exact substring, so only item 1.
        let hits = try await engine.search(long, in: [substring, subsequenceOnly])
        #expect(hits.map(\.id) == [ItemID(1)])
        #expect(hits.first?.score == 0)
        #expect(hits.first?.titleHighlights == [1 ..< 81])

        // At exactly 64 scalars the fuzzy matcher still runs.
        let sixtyFour = String(long.prefix(64))
        #expect(FuzzyPattern(sixtyFour)?.count == 64)
        #expect(FuzzyPattern(sixtyFour + "a") == nil)
        #expect(try await engine.search(sixtyFour, in: [substring, subsequenceOnly]).map(\.id) == [ItemID(1), ItemID(2)])
    }

    /// NFR-07, EC-19: a 1,000-character query never crashes or hangs.
    @Test(.timeLimit(.minutes(1)))
    func test1000CharQueryFallsBackWithoutCrash() async throws {
        let query = String((0 ..< 1000).map { index in
            Character(UnicodeScalar(UInt8(97 + index % 26)))
        })
        let docs = [
            doc(1, "prefix " + query + " suffix"),
            doc(2, String(query.prefix(999))),
            doc(3, String(repeating: "a", count: 100_000)),
        ]
        let start = ContinuousClock.now

        let hits = try await engine.search(query, in: docs)

        #expect(hits.map(\.id) == [ItemID(1)])
        #expect(ContinuousClock.now - start < .seconds(5))
        // Astral-plane scalars count as one each, so 1,000 emoji also fall back.
        let emoji = String(repeating: "👍", count: 1000)
        #expect(try await engine.search(emoji, in: docs).isEmpty)
    }

    @Test func testCancelledSearchThrows() async {
        let docs = (0 ..< 1000).map { doc(Int64($0), "item \($0)") }
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await FuzzySearchEngine().search("itm", in: docs)
        }
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func testBoundaryClassification() {
        #expect(FuzzyPattern.isBoundary(" ", "a"))
        #expect(FuzzyPattern.isBoundary("-", "1"))
        #expect(FuzzyPattern.isBoundary("o", "B"))
        #expect(FuzzyPattern.isBoundary("é", "Ç"))
        #expect(!FuzzyPattern.isBoundary("o", "b"))
        #expect(!FuzzyPattern.isBoundary("O", "B"))
        #expect(!FuzzyPattern.isBoundary("a", "-"))
        #expect(FuzzyPattern.isBoundary("。", "日"))
    }

    /// NFR-02 / NFR-07: the pre-check on the values that match each non-ASCII query
    /// scalar never changes a result. Seeded random queries over random documents
    /// give the same hits, scores and highlights as matching every field directly.
    @Test func testAnchorPrefilterKeepsEveryMatch() async throws {
        var generator = SeededGenerator(seed: 0xF022_0779)
        let pool = Array("aAsS kK ßẞſİıΣσςǅǄǆÅåΩωéÉ日本😀𐐀𐐨Ꭰꭰ\u{212A}\u{2126}\u{301}ι".unicodeScalars)
        func random(_ lengths: ClosedRange<Int>) -> String {
            String(String.UnicodeScalarView((0 ..< generator.next(in: lengths)).map { _ in
                pool[generator.next(in: 0 ... pool.count - 1)]
            }))
        }
        let docs = (0 ..< 80).map { doc(
            Int64($0),
            random(0 ... 12),
            text: random(0 ... 40),
            ocr: $0.isMultiple(of: 4) ? random(0 ... 12) : nil
        ) }
        var checked = 0
        for _ in 0 ..< 1500 {
            let query = random(1 ... 5)
            let pattern = try #require(FuzzyPattern(query))
            let expected = docs.compactMap { document -> SearchHit? in
                let title = pattern.match(in: document.title, highlighting: true)
                let scores = [title?.score, pattern.match(in: document.text, highlighting: false)?.score]
                    + [document.ocrText.flatMap { pattern.match(in: $0, highlighting: false)?.score }]
                guard let best = scores.compactMap(\.self).max() else { return nil }
                return SearchHit(id: document.id, score: best, titleHighlights: title?.highlights ?? [])
            }
            #expect(try await engine.search(query, in: docs) == expected, "\(query.debugDescription)")
            checked += expected.isEmpty ? 0 : 1
        }
        #expect(checked > 100, "enough queries have hits")
        // A CJK query never scans an ASCII document scalar by scalar.
        #expect(try await engine.search("日本", in: [doc(1, "x", text: String(repeating: "lorem ", count: 10000))]).isEmpty)
    }
}
