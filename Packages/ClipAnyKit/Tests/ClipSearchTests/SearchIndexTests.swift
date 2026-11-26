import ClipShared
import Foundation
import os
import Testing
@testable import ClipSearch

/// An engine that records how many documents each call received.
private final class SpyEngine: SearchEngine, Sendable {
    private let calls = OSAllocatedUnfairLock(initialState: [Int]())

    var documentCounts: [Int] {
        calls.withLock { $0 }
    }

    func search(_ query: String, in documents: [SearchDocument]) async throws -> [SearchHit] {
        calls.withLock { $0.append(documents.count) }
        return try await ExactSearchEngine().search(query, in: documents)
    }
}

/// An engine whose first call reports that it started, then waits for `open()`
/// before checking for cancellation.
private final class GatedEngine: SearchEngine, Sendable {
    private struct State {
        var calls = 0
        var started: CheckedContinuation<Void, Never>?
        var hasStarted = false
        var gate: CheckedContinuation<Void, Never>?
        var isOpen = false
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    func search(_ query: String, in documents: [SearchDocument]) async throws -> [SearchHit] {
        let isFirst = state.withLock { state in
            state.calls += 1
            return state.calls == 1
        }
        if isFirst {
            let started = state.withLock { state in
                state.hasStarted = true
                defer { state.started = nil }
                return state.started
            }
            started?.resume()
            await withCheckedContinuation { continuation in
                let open = state.withLock { state in
                    if !state.isOpen {
                        state.gate = continuation
                    }
                    return state.isOpen
                }
                if open {
                    continuation.resume()
                }
            }
            try Task.checkCancellation()
        }
        return try await ExactSearchEngine().search(query, in: documents)
    }

    func waitUntilStarted() async {
        await withCheckedContinuation { continuation in
            let started = state.withLock { state in
                if !state.hasStarted {
                    state.started = continuation
                }
                return state.hasStarted
            }
            if started {
                continuation.resume()
            }
        }
    }

    func open() {
        let gate = state.withLock { state in
            state.isOpen = true
            defer { state.gate = nil }
            return state.gate
        }
        gate?.resume()
    }
}

@Suite(.timeLimit(.minutes(1)))
struct SearchIndexTests {
    private func doc(_ id: Int64, _ title: String, text: String? = nil, ocr: String? = nil) -> SearchDocument {
        SearchDocument(id: ItemID(id), title: title, text: text ?? title, ocrText: ocr)
    }

    private var sample: [SearchDocument] {
        [doc(1, "Invoice 2024"), doc(2, "Receipt"), doc(3, "invitation"), doc(4, "Inventory list")]
    }

    @Test func testEmptyQueryReturnsAll() async throws {
        let index = SearchIndex()
        await index.replaceAll(sample)
        _ = try await index.search("inv", mode: .exact)

        // F-14 AC3: clearing the query lists everything again, in index order.
        let hits = try await index.search("", mode: .exact)

        #expect(hits.map(\.id) == sample.map(\.id))
        #expect(hits.allSatisfy { $0.titleHighlights.isEmpty && $0.score == 0 })
    }

    @Test func testIndexesFirst100kCharacters() async throws {
        let early = String(repeating: "x", count: 99000) + "early"
        let text = early + String(repeating: "y", count: 30000) + "late"
        let index = SearchIndex()
        await index.replaceAll([doc(1, "big", text: text, ocr: String(repeating: "z", count: 100_000) + "ocrlate")])

        // NFR-06: only the first 100,000 characters are indexed.
        #expect(try await index.search("early", mode: .exact).map(\.id) == [ItemID(1)])
        #expect(try await index.search("late", mode: .exact).isEmpty)
        #expect(try await index.search("ocrlate", mode: .exact).isEmpty)
        let stored = try #require(await index.allDocuments.first)
        #expect(stored.text.count == 100_000)
        #expect(stored.ocrText?.count == 100_000)

        // A smaller cap, and short text kept as is.
        let small = SearchIndex(textCap: 5)
        await small.upsert(doc(2, "t", text: "abcdefgh", ocr: "ab"))
        #expect(await small.allDocuments.first == SearchDocument(id: ItemID(2), title: "t", text: "abcde", ocrText: "ab"))
    }

    @Test func testUpsertAndRemove() async throws {
        let index = SearchIndex()
        await index.replaceAll(sample)
        #expect(try await index.search("receipt", mode: .exact).map(\.id) == [ItemID(2)])

        // A new document becomes searchable; an existing one is replaced in place.
        await index.upsert(doc(5, "New receipt"))
        await index.upsert(doc(2, "Payslip"))
        #expect(try await index.search("receipt", mode: .exact).map(\.id) == [ItemID(5)])
        #expect(await index.allDocuments.map(\.id) == [1, 2, 3, 4, 5].map(ItemID.init))

        await index.remove([ItemID(5), ItemID(1)])
        #expect(try await index.search("receipt", mode: .exact).isEmpty)
        #expect(try await index.search("", mode: .exact).map(\.id) == [2, 3, 4].map(ItemID.init))
    }

    @Test func testNewKeystrokeCancelsPrevious() async throws {
        let engine = GatedEngine()
        let index = SearchIndex { _ in engine }
        await index.replaceAll(sample)

        let first = Task { try await index.search("in", mode: .exact) }
        await engine.waitUntilStarted()
        // The next keystroke arrives while "in" is still running.
        let second = try await index.search("inv", mode: .exact)
        engine.open()

        await #expect(throws: CancellationError.self) { try await first.value }
        #expect(second.map(\.id) == [ItemID(1), ItemID(3), ItemID(4)])
    }

    /// An older keystroke's search that reaches the index after it was cancelled
    /// throws without touching the newer search in flight.
    @Test func testStaleCancelledCallerDoesNotCancelNewerSearch() async throws {
        let engine = GatedEngine()
        let index = SearchIndex { _ in engine }
        await index.replaceAll(sample)

        let newer = Task { try await index.search("inv", mode: .exact) }
        await engine.waitUntilStarted()
        let stale = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await index.search("in", mode: .exact)
        }
        await #expect(throws: CancellationError.self) { try await stale.value }
        engine.open()

        #expect(try await newer.value.map(\.id) == [ItemID(1), ItemID(3), ItemID(4)])
    }

    @Test func testCallerCancellationPropagates() async throws {
        let engine = GatedEngine()
        let index = SearchIndex { _ in engine }
        await index.replaceAll(sample)

        let search = Task { try await index.search("in", mode: .exact) }
        await engine.waitUntilStarted()
        search.cancel()
        engine.open()

        await #expect(throws: CancellationError.self) { try await search.value }
    }

    /// Fuzzy mode uses the fuzzy engine, and narrowing is sound for it: every
    /// keystroke gives what a search over everything would, also across the 64-scalar
    /// fallback to exact (a substring is also a subsequence).
    @Test func testFuzzyNarrowingMatchesFullSearch() async throws {
        let long = String(repeating: "ab", count: 40)
        let docs = [doc(1, "hello world"), doc(2, "help"), doc(3, "x" + long), doc(4, long.map { "\($0)-" }.joined())]
        let index = SearchIndex()
        await index.replaceAll(docs)
        #expect(SearchIndex.standardEngine(for: .fuzzy) is FuzzySearchEngine)

        var query = ""
        for character in "hlwd" {
            query.append(character)
            let narrowed = try await index.search(query, mode: .fuzzy)
            // Computed first: Swift 6.1's #expect can't run a throwing call on the right (T-116).
            let expected = try FuzzySearchEngine.search(query, in: docs)
            #expect(narrowed == expected, "\(query)")
        }
        #expect(try await index.search("hlwd", mode: .fuzzy).map(\.id) == [ItemID(1)])

        query = String(long.prefix(60))
        _ = try await index.search(query, mode: .fuzzy)
        for character in long.dropFirst(60) {
            query.append(character)
            let narrowed = try await index.search(query, mode: .fuzzy)
            let expected = try FuzzySearchEngine.search(query, in: docs)
            #expect(narrowed == expected, "\(query.count) scalars")
        }
        #expect(try await index.search(long, mode: .fuzzy).map(\.id) == [ItemID(3)])
    }

    /// Each mode runs its own engine (F-15); an invalid regex is an empty result,
    /// not an error (AC4).
    @Test func testStandardEnginesPerMode() async throws {
        #expect(SearchIndex.standardEngine(for: .exact) is ExactSearchEngine)
        #expect(SearchIndex.standardEngine(for: .regex) is RegexSearchEngine)
        #expect(SearchIndex.standardEngine(for: .mixed) is MixedSearchEngine)
        let index = SearchIndex()
        await index.replaceAll([doc(1, "abc"), doc(2, "a-b-c"), doc(3, "555-1234")])

        #expect(try await index.search("abc", mode: .exact).map(\.id) == [ItemID(1)])
        #expect(try await index.search("abc", mode: .fuzzy).map(\.id) == [ItemID(1), ItemID(2)])
        #expect(try await index.search(#"^\d{3}-\d{4}$"#, mode: .regex).map(\.id) == [ItemID(3)])
        #expect(try await index.search("(", mode: .regex).isEmpty)
        #expect(try await index.search("a.c", mode: .mixed).map(\.id) == [ItemID(1)])
    }

    @Test func testIncrementalNarrowing() async throws {
        let engine = SpyEngine()
        let index = SearchIndex { _ in engine }
        await index.replaceAll(sample + (5 ... 20).map { doc(Int64($0), "filler \($0)") })

        #expect(try await index.search("in", mode: .exact).map(\.id) == [1, 3, 4].map(ItemID.init))
        #expect(try await index.search("inv", mode: .exact).map(\.id) == [1, 3, 4].map(ItemID.init))
        #expect(try await index.search("invo", mode: .exact).map(\.id) == [ItemID(1)])
        // Each extension searched only the previous hits.
        #expect(engine.documentCounts == [20, 3, 3])

        // Not an extension: everything again.
        _ = try await index.search("rec", mode: .exact)
        // Another mode: everything again; Regex never narrows.
        _ = try await index.search("rece", mode: .regex)
        _ = try await index.search("recei", mode: .regex)
        #expect(engine.documentCounts == [20, 3, 3, 20, 20, 20])

        // A change to the documents invalidates the previous result.
        _ = try await index.search("rec", mode: .exact)
        await index.upsert(doc(21, "Recent receipt"))
        #expect(try await index.search("rece", mode: .exact).map(\.id) == [ItemID(2), ItemID(21)])
        #expect(engine.documentCounts.suffix(2) == [20, 21])
    }
}
