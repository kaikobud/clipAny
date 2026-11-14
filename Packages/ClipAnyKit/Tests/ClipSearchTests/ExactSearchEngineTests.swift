import ClipShared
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
}
