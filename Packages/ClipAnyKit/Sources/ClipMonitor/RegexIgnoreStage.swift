import ClipShared
import Foundation
import os

/// The compiled "Ignore by regular expression" list (F-40).
///
/// `ClipboardMonitor` builds one per rules update, so the patterns are compiled
/// once, not per copy. Invalid patterns are skipped (and logged by position, never
/// by content): they are flagged in Settings and ignored at runtime (F-40 AC2).
public struct RegexIgnoreStage: Sendable {
    /// How long one pattern may take on one copy. A pattern that runs out of time
    /// counts as not matching (logged), so a catastrophic pattern can't stall capture
    /// (NFR-05); each pattern gets its own budget, so it can't starve the patterns
    /// after it either.
    public static let defaultTimeLimit: Duration = .milliseconds(100)

    /// The valid patterns with their list positions, in list order.
    private let entries: [(position: Int, regex: BoundedRegex)]
    /// The 0-based positions of invalid entries in the list.
    public let invalidPositions: [Int]
    let timeLimit: Duration
    private let logger = Log.logger(.monitor)

    public init(patterns: [String], timeLimit: Duration = RegexIgnoreStage.defaultTimeLimit) {
        var entries: [(position: Int, regex: BoundedRegex)] = []
        var invalid: [Int] = []
        for (position, pattern) in patterns.enumerated() {
            if let regex = try? BoundedRegex(pattern: pattern) {
                entries.append((position, regex))
            } else {
                invalid.append(position)
            }
        }
        self.entries = entries
        invalidPositions = invalid
        self.timeLimit = timeLimit
    }

    /// The number of valid patterns.
    public var count: Int {
        entries.count
    }

    /// Whether any pattern matches the first 100,000 characters of `text` (NFR-06).
    public func matches(_ text: String) -> Bool {
        guard !entries.isEmpty else { return false }
        let haystack = Self.capped(text)
        for (position, regex) in entries {
            switch regex.firstMatch(in: haystack, deadline: .now + timeLimit) {
            case .found:
                return true
            case .notFound:
                continue
            case .stopped:
                logger.notice("ignore pattern \(position, privacy: .public) ran out of time; treated as not matching")
            }
        }
        return false
    }

    static func capped(_ text: String) -> String {
        let cap = NewClip.searchTextLimit
        guard let end = text.index(text.startIndex, offsetBy: cap, limitedBy: text.endIndex), end < text.endIndex else {
            return text
        }
        return String(text[..<end])
    }
}
