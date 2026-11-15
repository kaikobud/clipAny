import ClipShared
import Foundation
import os
import Testing
@testable import ClipSearch

/// Wraps a real engine and records each query it was asked.
private final class SpyStage: SearchEngine, Sendable {
    private let engine: any SearchEngine
    private let calls = OSAllocatedUnfairLock(initialState: [String]())

    init(_ engine: any SearchEngine) {
        self.engine = engine
    }

    var queries: [String] {
        calls.withLock { $0 }
    }

    func search(_ query: String, in documents: [SearchDocument]) async throws -> [SearchHit] {
        calls.withLock { $0.append(query) }
        return try await engine.search(query, in: documents)
    }
}

/// The three real engines behind spies.
private struct Stages {
    let exact = SpyStage(ExactSearchEngine())
    let fuzzy = SpyStage(FuzzySearchEngine())
    let regex = SpyStage(RegexSearchEngine())

    var engine: MixedSearchEngine {
        MixedSearchEngine(exact: exact, fuzzy: fuzzy, regex: regex)
    }

    /// How many times each stage ran: exact, fuzzy, regex.
    var counts: [Int] {
        [exact.queries.count, fuzzy.queries.count, regex.queries.count]
    }
}

struct MixedSearchEngineTests {
    private func doc(_ id: Int64, _ title: String) -> SearchDocument {
        SearchDocument(id: ItemID(id), title: title, text: title)
    }

    @Test func testExactStageShortCircuits() async throws {
        let stages = Stages()
        let docs = [doc(1, "abc"), doc(2, "a-b-c")]

        // F-15 AC5: only "abc"; fuzzy would also have listed "a-b-c".
        let hits = try await stages.engine.search("abc", in: docs)

        #expect(hits.map(\.id) == [ItemID(1)])
        #expect(stages.counts == [1, 0, 0])
    }

    @Test func testRegexStageWhenExactAndFuzzyEmpty() async throws {
        let stages = Stages()
        let docs = [doc(1, "abc"), doc(2, "xyz")]

        // F-15 AC6: no literal "a.c", no a…"."…c subsequence, so the regex stage runs.
        let hits = try await stages.engine.search("a.c", in: docs)

        #expect(hits.map(\.id) == [ItemID(1)])
        #expect(stages.counts == [1, 1, 1])
    }

    @Test func testFuzzyStageWhenExactEmpty() async throws {
        let stages = Stages()
        let docs = [doc(1, "hello world"), doc(2, "help")]

        // F-15 AC7: exact finds nothing, fuzzy finds only "hello world"; regex doesn't run.
        let hits = try await stages.engine.search("hlwd", in: docs)

        #expect(hits.map(\.id) == [ItemID(1)])
        #expect(try #require(hits.first).score > 0)
        #expect(stages.counts == [1, 1, 0])
    }

    @Test func testLaterStagesNotRunAfterHit() async throws {
        let stages = Stages()
        let docs = [doc(1, "invoice 2024"), doc(2, "receipt")]

        _ = try await stages.engine.search("2024", in: docs)
        _ = try await stages.engine.search("rcpt", in: docs)
        _ = try await stages.engine.search("nothing at all", in: docs)
        _ = try await stages.engine.search("", in: docs)

        #expect(stages.exact.queries == ["2024", "rcpt", "nothing at all"])
        #expect(stages.fuzzy.queries == ["rcpt", "nothing at all"])
        #expect(stages.regex.queries == ["nothing at all"])
        // An empty query lists everything without running any stage.
        #expect(try await stages.engine.search("", in: docs).map(\.id) == [ItemID(1), ItemID(2)])
    }

    @Test func testInvalidRegexStageGivesNoResults() async throws {
        let stages = Stages()
        #expect(try await stages.engine.search("(", in: [doc(1, "abc")]).isEmpty)
        #expect(stages.counts == [1, 1, 1])
    }

    /// NFR-07, EC-19: a 1,000-character query runs every stage without a crash or a
    /// hang (fuzzy falls back to exact, regex is time-bounded).
    @Test(.timeLimit(.minutes(1)))
    func test1000CharQueryNoCrash() async throws {
        let query = String((0 ..< 1000).map { Character(UnicodeScalar(UInt8(97 + $0 % 26))) })
        let docs = [doc(1, "x " + query), doc(2, String(repeating: "abc", count: 30000))]
        let start = ContinuousClock.now

        #expect(try await MixedSearchEngine().search(query, in: docs).map(\.id) == [ItemID(1)])
        #expect(try await MixedSearchEngine().search(query + "!", in: docs).isEmpty)
        let brackets = String(repeating: "(", count: 1000)
        #expect(try await MixedSearchEngine().search(brackets, in: docs).isEmpty)
        #expect(ContinuousClock.now - start < .seconds(10))
    }
}
