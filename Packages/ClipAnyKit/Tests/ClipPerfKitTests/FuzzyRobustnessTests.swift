import ClipSearch
import ClipShared
import ClipTestSupport
import Foundation
import XCTest

/// NFR-07 / EC-19: fuzzy search never crashes on long queries. A query longer than
/// `FuzzySearchEngine.maxQueryLength` (64 scalars) is searched as an exact substring,
/// and every search stays under 50 ms × the multiplier (the NFR-02 keystroke budget).
///
/// Every search goes through a real `SearchIndex` filled from the standard fixture
/// recorded into an on-disk temporary store, as in the popup. The queries are
/// interleaved so that no search is narrowed to a previous one's hits: each one scans
/// the whole index.
///
/// Timing tests run only with `CLIPANY_PERF=1` (`make perf`, release build); the
/// coverage-instrumented `swift test` of `make ci` skips them.
final class FuzzyRobustnessTests: XCTestCase {
    static let budgetMilliseconds = 50.0
    /// How often each 1,000-character query is searched.
    static let repetitions = 20
    static let longQueryLength = 1000
    /// NFR-07's random queries: their number and the fixed seed that makes them reproducible.
    static let randomQueryCount = 10000
    static let randomQuerySeed: UInt64 = 0x4E46_5230_3745_4319

    func test1000CharQueryFuzzyNoCrash() async throws {
        let context = try await Self.context()
        let queries = try XCTUnwrap(LongQueries(context.documents, length: Self.longQueryLength))
        let exact = ExactSearchEngine()
        // The 64-scalar prefix of the subsequence query is within the fuzzy limit and
        // matches its source fuzzily: only the fallback stops the full query from matching.
        let fuzzyPrefix = try await context.index.search(
            String(String.UnicodeScalarView(queries.subsequence.unicodeScalars.prefix(64))),
            mode: .fuzzy
        )
        XCTAssertTrue(fuzzyPrefix.contains { $0.id == queries.source }, "a 64-scalar subsequence matches fuzzily")

        var samples: [Double] = []
        for _ in 0 ..< Self.repetitions {
            for query in queries.all {
                let (hits, milliseconds) = try await Self.timedSearch(context.index, query, .fuzzy)
                samples.append(milliseconds)
                let expected = try await exact.search(query, in: context.documents)
                XCTAssertEqual(hits, expected, "a \(query.unicodeScalars.count)-scalar fuzzy query has exact semantics")
            }
        }
        let substringHits = try await context.index.search(queries.substring, mode: .fuzzy)
        XCTAssertTrue(substringHits.contains { $0.id == queries.source }, "the 1,000-character substring finds its source")
        let subsequenceHits = try await context.index.search(queries.subsequence, mode: .fuzzy)
        XCTAssertFalse(subsequenceHits.contains { $0.id == queries.source }, "no fuzzy subsequence match past 64 scalars")
        try assertTimes(samples, name: "fuzzy_robustness.1000_char.fuzzy", budget: context.budget)
    }

    func test1000CharQueryMixedNoCrash() async throws {
        let context = try await Self.context()
        let queries = try XCTUnwrap(LongQueries(context.documents, length: Self.longQueryLength))
        let exact = ExactSearchEngine()

        var samples: [Double] = []
        for _ in 0 ..< Self.repetitions {
            for query in queries.all {
                let (hits, milliseconds) = try await Self.timedSearch(context.index, query, .mixed)
                samples.append(milliseconds)
                let expected = try await exact.search(query, in: context.documents)
                if !expected.isEmpty {
                    XCTAssertEqual(hits, expected, "Mixed returns the exact stage's hits")
                }
            }
        }
        let substringHits = try await context.index.search(queries.substring, mode: .mixed)
        XCTAssertTrue(substringHits.contains { $0.id == queries.source }, "the 1,000-character substring finds its source")
        // Exact finds nothing, fuzzy falls back to exact and finds nothing, and the
        // literal regex finds nothing: no fuzzy match sneaks in.
        let subsequenceHits = try await context.index.search(queries.subsequence, mode: .mixed)
        XCTAssertEqual(subsequenceHits, [], "no fuzzy subsequence match past 64 scalars")
        try assertTimes(samples, name: "fuzzy_robustness.1000_char.mixed", budget: context.budget)
    }

    func testRandomizedQueriesNeverCrash() async throws {
        let context = try await Self.context()
        let queries = RandomQueries.make(count: Self.randomQueryCount, seed: Self.randomQuerySeed, documents: context.documents)
        let lengths = queries.map(\.unicodeScalars.count)
        XCTAssertEqual(queries.count, Self.randomQueryCount)
        XCTAssertEqual(lengths.min(), 1)
        XCTAssertLessThanOrEqual(lengths.max() ?? 0, RandomQueries.maxLength)
        let astral = queries.count(where: RandomQueries.hasAstralScalar)
        let long = lengths.count { $0 > FuzzySearchEngine.maxQueryLength }
        XCTAssertGreaterThan(astral, Self.randomQueryCount / 4, "astral-plane scalars are well represented")
        XCTAssertGreaterThan(long, Self.randomQueryCount / 4, "queries past the fuzzy limit are well represented")
        XCTAssertGreaterThan(lengths.count - long, Self.randomQueryCount / 4, "queries within the fuzzy limit are well represented")

        let exact = ExactSearchEngine()
        var run = RandomRun(budget: context.budget)
        for (number, query) in queries.enumerated() {
            let label = "query #\(number) (seed \(String(Self.randomQuerySeed, radix: 16)), \(lengths[number]) scalars)"
            let (fuzzyHits, fuzzyTime) = try await Self.timedSearch(context.index, query, .fuzzy)
            let (mixedHits, mixedTime) = try await Self.timedSearch(context.index, query, .mixed)
            run.record(label, fuzzy: fuzzyTime, mixed: mixedTime)
            guard lengths[number] > FuzzySearchEngine.maxQueryLength else { continue }
            let expected = try await exact.search(query, in: context.documents)
            run.longWithHits += expected.isEmpty ? 0 : 1
            if fuzzyHits != expected || (!expected.isEmpty && mixedHits != expected) {
                run.fallbackMismatches.append(label)
            }
        }

        PerfReport.write("fuzzy_robustness.random", [
            ("seed", String(Self.randomQuerySeed, radix: 16)),
            ("queries", "\(queries.count)"),
            ("searches", "\(run.searchCount)"),
            ("over_64_scalars", "\(long)"),
            ("with_astral", "\(astral)"),
            ("long_with_exact_hits", "\(run.longWithHits)"),
        ] + run.timings + [
            ("max_query", "\"\(run.worst.label)\""),
            ("budget_ms", PerfReport.format(context.budget)),
            ("multiplier", PerfReport.format(context.multiplier)),
        ])
        XCTAssertGreaterThan(run.longWithHits, 0, "some long queries are fixture excerpts that exact search finds")
        XCTAssertEqual(run.fallbackMismatches, [], "long queries have exact semantics in Fuzzy and Mixed")
        XCTAssertEqual(
            run.overBudget.prefix(10),
            [],
            "\(run.overBudget.count) of \(run.searchCount) searches took ≥ \(PerfReport.format(context.budget)) ms"
        )
    }

    /// The random run's measurements.
    private struct RandomRun {
        let budget: Double
        var fuzzySamples: [Double] = []
        var mixedSamples: [Double] = []
        var overBudget: [String] = []
        var fallbackMismatches: [String] = []
        var longWithHits = 0
        var worst = (milliseconds: 0.0, label: "")

        var searchCount: Int {
            fuzzySamples.count + mixedSamples.count
        }

        mutating func record(_ label: String, fuzzy: Double, mixed: Double) {
            fuzzySamples.append(fuzzy)
            mixedSamples.append(mixed)
            for (mode, time) in [("fuzzy", fuzzy), ("mixed", mixed)] {
                if time >= budget {
                    overBudget.append("\(label) \(mode) \(PerfReport.format(time)) ms")
                }
                if time > worst.milliseconds {
                    worst = (time, "\(label) \(mode)")
                }
            }
        }

        /// Median, p95 and maximum per mode.
        var timings: [(String, String)] {
            [("fuzzy", fuzzySamples), ("mixed", mixedSamples)].flatMap { mode, samples in
                [
                    ("\(mode)_median_ms", PerfReport.format(PerfStatistics.median(samples) ?? 0)),
                    ("\(mode)_p95_ms", PerfReport.format(PerfStatistics.percentile(95, of: samples) ?? 0)),
                    ("\(mode)_max_ms", PerfReport.format(samples.max() ?? 0)),
                ]
            }
        }
    }

    // MARK: Helpers

    private struct Context {
        let index: SearchIndex
        let documents: [SearchDocument]
        let budget: Double
        let multiplier: Double
    }

    private static func context() async throws -> Context {
        try XCTSkipUnless(PerfEnvironment.isEnabled(), "timing tests run in `make perf` (\(PerfEnvironment.enabledKey)=1)")
        let multiplier = try XCTUnwrap(PerfEnvironment.multiplier(), "\(PerfEnvironment.multiplierKey) must be a positive number")
        let (index, _) = try await PerfSearchFixture.loadedIndex()
        let documents = await index.allDocuments
        XCTAssertEqual(documents.count, 1000)
        return Context(index: index, documents: documents, budget: budgetMilliseconds * multiplier, multiplier: multiplier)
    }

    private static func timedSearch(_ index: SearchIndex, _ query: String, _ mode: SearchMode) async throws -> ([SearchHit], Double) {
        let start = ContinuousClock.now
        let hits = try await index.search(query, mode: mode)
        return (hits, PerfStatistics.milliseconds(ContinuousClock.now - start))
    }

    private func assertTimes(_ samples: [Double], name: String, budget: Double, file: StaticString = #filePath, line: UInt = #line) throws {
        let maximum = try XCTUnwrap(samples.max(), file: file, line: line)
        PerfReport.write(name, [
            ("searches", "\(samples.count)"),
            ("median_ms", PerfReport.format(PerfStatistics.median(samples) ?? 0)),
            ("max_ms", PerfReport.format(maximum)),
            ("budget_ms", PerfReport.format(budget)),
        ])
        XCTAssertLessThan(maximum, budget, "NFR-07: the slowest of \(samples.count) searches took \(maximum) ms", file: file, line: line)
    }
}

/// Three 1,000-scalar queries over the standard fixture.
struct LongQueries {
    /// The fixture item the first two come from.
    let source: ItemID
    /// A substring of the source's text: exact search finds it.
    let substring: String
    /// Every second character of 2,000 characters of the source's text: a fuzzy
    /// subsequence of it, but a substring of nothing.
    let subsequence: String
    /// Seeded scalars from every plane and class `RandomQueries` uses, astral included.
    let scrambled: String

    var all: [String] {
        [substring, subsequence, scrambled]
    }

    init?(_ documents: [SearchDocument], length: Int) {
        guard let document = documents.first(where: { $0.text.unicodeScalars.count > 2 * length + 100 }) else { return nil }
        let scalars = Array(document.text.unicodeScalars.dropFirst(100))
        source = document.id
        substring = String(String.UnicodeScalarView(scalars.prefix(length)))
        subsequence = String(String
            .UnicodeScalarView(scalars.prefix(2 * length).enumerated().filter { $0.offset.isMultiple(of: 2) }.map(\.element)))
        var generator = SeededGenerator(seed: 0x1000)
        scrambled = String(String.UnicodeScalarView((0 ..< length).map { _ in RandomQueries.scalar(using: &generator) }))
    }
}

/// NFR-07's seeded random queries: 1 to 2,000 Unicode scalars each.
///
/// - Lengths: half are drawn from 1…96 (around the 64-scalar fuzzy limit), half
///   from 1…2,000.
/// - Content, by query: a quarter are excerpts of fixture text (exact search finds
///   them), a quarter are such excerpts with one astral-plane scalar inserted, and
///   half are scalars drawn from ASCII (regex metacharacters included), controls and
///   format characters, Latin, Greek and Cyrillic, combining marks, CJK, and the
///   astral planes (emoji, mathematical alphanumerics, CJK Extension B and any
///   supplementary scalar).
enum RandomQueries {
    static let maxLength = 2000

    static func make(count: Int, seed: UInt64, documents: [SearchDocument]) -> [String] {
        var generator = SeededGenerator(seed: seed)
        let texts = documents.map { Array($0.text.unicodeScalars) }.filter { $0.count >= 100 }
        return (0 ..< count).map { _ in
            let length = generator.next(in: 0 ... 1) == 0 ? generator.next(in: 1 ... 96) : generator.next(in: 1 ... maxLength)
            switch generator.next(in: 0 ... 3) {
            case 0:
                return excerpt(length, from: texts, using: &generator)
            case 1:
                var scalars = Array(excerpt(max(length - 1, 1), from: texts, using: &generator).unicodeScalars)
                scalars.insert(astralScalar(using: &generator), at: generator.next(in: 0 ... scalars.count))
                return String(String.UnicodeScalarView(scalars.prefix(maxLength)))
            default:
                return String(String.UnicodeScalarView((0 ..< length).map { _ in scalar(using: &generator) }))
            }
        }
    }

    static func hasAstralScalar(_ query: String) -> Bool {
        query.unicodeScalars.contains { $0.value > 0xFFFF }
    }

    /// `length` consecutive scalars of a fixture text (shorter if no text is that long).
    private static func excerpt(_ length: Int, from texts: [[Unicode.Scalar]], using generator: inout SeededGenerator) -> String {
        guard !texts.isEmpty else { return "x" }
        let text = texts[generator.next(in: 0 ... texts.count - 1)]
        let take = min(length, text.count)
        let start = generator.next(in: 0 ... text.count - take)
        return String(String.UnicodeScalarView(text[start ..< start + take]))
    }

    /// Format and control characters, plus NUL.
    private static let specials: [UInt32] = [0x00, 0x09, 0x0A, 0x0D, 0xAD, 0x200B, 0x200D, 0x202E, 0xFE0F, 0xFEFF, 0xFFFD]

    /// One scalar from a seeded mix of classes and planes.
    static func scalar(using generator: inout SeededGenerator) -> Unicode.Scalar {
        let value: UInt32 = switch generator.next(in: 0 ... 99) {
        case 0 ..< 35: UInt32(generator.next(in: 0x20 ... 0x7E))
        case 35 ..< 40: specials[generator.next(in: 0 ... specials.count - 1)]
        case 40 ..< 50: UInt32(generator.next(in: 0xA0 ... 0x24F))
        case 50 ..< 55: UInt32(generator.next(in: 0x370 ... 0x4FF))
        case 55 ..< 60: UInt32(generator.next(in: 0x300 ... 0x36F))
        case 60 ..< 70: UInt32(generator.next(in: 0x4E00 ... 0x9FFF))
        default: astralScalar(using: &generator).value
        }
        return Unicode.Scalar(value) ?? "?"
    }

    /// A scalar above U+FFFF (a surrogate pair in UTF-16).
    static func astralScalar(using generator: inout SeededGenerator) -> Unicode.Scalar {
        let value = switch generator.next(in: 0 ... 3) {
        case 0: generator.next(in: 0x1F300 ... 0x1FAFF)
        case 1: generator.next(in: 0x1D400 ... 0x1D7FF)
        case 2: generator.next(in: 0x20000 ... 0x2A6DF)
        default: generator.next(in: 0x10000 ... 0x10FFFF)
        }
        return Unicode.Scalar(UInt32(value)) ?? "\u{1F600}"
    }
}
