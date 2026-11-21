import Foundation

/// An ICU regular expression (`NSRegularExpression`) whose matching stops at a
/// deadline (F-15, F-40, NFR-02).
///
/// A pathological pattern such as `(a+)+$` backtracks exponentially. Matching runs
/// with `.reportProgress`, so ICU calls back periodically even inside one match
/// attempt; the callback stops the match once the deadline has passed or the
/// current task was cancelled. The caller learns that the result is incomplete
/// (``Search/stopped``) and decides what that means.
///
/// The ignore list (F-40) and the regex search engine (F-15) both use it, so a
/// pattern that Settings accepts is exactly a pattern the monitor and search accept.
public struct BoundedRegex: Sendable {
    /// The outcome of ``firstMatch(in:deadline:)``.
    public enum Search: Sendable, Equatable {
        case found
        case notFound
        /// The deadline passed (or the task was cancelled) before an answer.
        case stopped
    }

    /// The pattern isn't valid ICU syntax, or is empty.
    public struct InvalidPattern: Error, Equatable {
        public let pattern: String
    }

    public let pattern: String
    private let expression: NSRegularExpression

    /// - Parameter caseInsensitive: search uses it (ADR-0005); the ignore list
    ///   matches as written (a pattern can still say `(?i)`).
    /// - Throws: ``InvalidPattern`` for invalid syntax or an empty pattern (an empty
    ///   pattern matches everything, which is never what a list entry means).
    public init(pattern: String, caseInsensitive: Bool = false) throws {
        guard !pattern.isEmpty else { throw InvalidPattern(pattern: pattern) }
        do {
            // No `.anchorsMatchLines`: `^` and `$` anchor to the whole text (F-15 AC3).
            expression = try NSRegularExpression(pattern: pattern, options: caseInsensitive ? [.caseInsensitive] : [])
        } catch {
            throw InvalidPattern(pattern: pattern)
        }
        self.pattern = pattern
    }

    /// Whether ``init(pattern:caseInsensitive:)`` accepts `pattern`.
    public static func isValid(_ pattern: String) -> Bool {
        (try? BoundedRegex(pattern: pattern)) != nil
    }

    /// Whether the pattern matches anywhere in `text`.
    public func firstMatch(in text: String, deadline: ContinuousClock.Instant) -> Search {
        var outcome = Search.notFound
        enumerate(in: text, deadline: deadline) { range in
            guard range != nil else {
                outcome = .stopped
                return false
            }
            outcome = .found
            return false
        }
        return outcome
    }

    /// Every non-empty match in `text`, left to right, as UTF-16 offsets, and
    /// whether matching stopped early (the list is then a prefix).
    public func matchRanges(in text: String, deadline: ContinuousClock.Instant) -> (ranges: [Range<Int>], stopped: Bool) {
        var ranges: [Range<Int>] = []
        var stopped = false
        enumerate(in: text, deadline: deadline) { range in
            guard let range else {
                stopped = true
                return false
            }
            if !range.isEmpty {
                ranges.append(range)
            }
            return true
        }
        return (ranges, stopped)
    }

    /// Calls `body` with each match (`nil` once when stopped); `body` returns whether
    /// to continue.
    private func enumerate(in text: String, deadline: ContinuousClock.Instant, _ body: (Range<Int>?) -> Bool) {
        if Self.mustStop(deadline) {
            _ = body(nil)
            return
        }
        let whole = NSRange(location: 0, length: text.utf16.count)
        var progressCalls = 0
        expression.enumerateMatches(in: text, options: [.reportProgress], range: whole) { result, _, stop in
            if let result, result.range.location != NSNotFound {
                let range = result.range.location ..< result.range.location + result.range.length
                if !body(range) {
                    stop.pointee = true
                }
                return
            }
            // A progress callback (no result). ICU calls back once per character
            // while scanning, and about every 0.1 ms while backtracking, so reading
            // the clock on every 64th call keeps a scan cheap (NFR-02) and still
            // stops a runaway match within milliseconds of the deadline.
            progressCalls &+= 1
            if progressCalls % Self.progressCheckInterval == 0, Self.mustStop(deadline) {
                // Past the deadline or cancelled: give up on this text.
                _ = body(nil)
                stop.pointee = true
            }
        }
    }

    /// Progress callbacks between two deadline and cancellation checks.
    public static let progressCheckInterval = 64

    private static func mustStop(_ deadline: ContinuousClock.Instant) -> Bool {
        Task.isCancelled || ContinuousClock.now >= deadline
    }
}
