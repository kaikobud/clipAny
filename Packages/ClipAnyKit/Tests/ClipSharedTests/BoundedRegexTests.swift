import ClipShared
import Foundation
import Testing

struct BoundedRegexTests {
    private func later(_ duration: Duration = .seconds(10)) -> ContinuousClock.Instant {
        .now + duration
    }

    @Test func testValidAndInvalidPatterns() throws {
        #expect(BoundedRegex.isValid(#"^sk-[A-Za-z0-9]{20,}$"#))
        #expect(!BoundedRegex.isValid("("))
        #expect(!BoundedRegex.isValid("[a-"))
        // An empty pattern would match every text.
        #expect(!BoundedRegex.isValid(""))
        let error = #expect(throws: BoundedRegex.InvalidPattern.self) { try BoundedRegex(pattern: "(") }
        #expect(error?.pattern == "(")
        #expect(try BoundedRegex(pattern: "a+").pattern == "a+")
    }

    @Test func testFirstMatchAnchorsToWholeText() throws {
        let phone = try BoundedRegex(pattern: #"^\d{3}-\d{4}$"#)
        #expect(phone.firstMatch(in: "555-1234", deadline: later()) == .found)
        #expect(phone.firstMatch(in: "call 555-1234", deadline: later()) == .notFound)
        // `^` / `$` don't match at line breaks.
        #expect(phone.firstMatch(in: "note\n555-1234", deadline: later()) == .notFound)
    }

    @Test func testCaseSensitivity() throws {
        #expect(try BoundedRegex(pattern: "hello").firstMatch(in: "HELLO", deadline: later()) == .notFound)
        #expect(try BoundedRegex(pattern: "hello", caseInsensitive: true).firstMatch(in: "HELLO", deadline: later()) == .found)
        #expect(try BoundedRegex(pattern: "(?i)hello").firstMatch(in: "HELLO", deadline: later()) == .found)
    }

    @Test func testMatchRangesAreUTF16AndSkipEmptyMatches() throws {
        let regex = try BoundedRegex(pattern: "ab|x*")
        let result = regex.matchRanges(in: "👍ab ab", deadline: later())
        #expect(!result.stopped)
        // The emoji is two UTF-16 units; `x*`'s empty matches are dropped.
        #expect(result.ranges == [2 ..< 4, 5 ..< 7])
    }

    /// A catastrophic pattern is stopped at the deadline instead of hanging.
    @Test(.timeLimit(.minutes(1)))
    func testCatastrophicPatternStopsAtDeadline() throws {
        let regex = try BoundedRegex(pattern: "(a+)+$")
        let text = String(repeating: "a", count: 64) + "b"
        let start = ContinuousClock.now

        let first = regex.firstMatch(in: text, deadline: start + .milliseconds(50))
        let all = regex.matchRanges(in: text, deadline: .now + .milliseconds(50))

        #expect(first == .stopped)
        #expect(all.stopped)
        #expect(all.ranges.isEmpty)
        // Unbounded, this pattern runs for longer than the universe has existed.
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test func testPassedDeadlineOrCancellationStopsAtOnce() async throws {
        let regex = try BoundedRegex(pattern: "a")
        #expect(regex.firstMatch(in: "a", deadline: .now - .seconds(1)) == .stopped)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return regex.matchRanges(in: "aaa", deadline: .now + .seconds(10)).stopped
        }
        #expect(await task.value)
    }
}
