import ClipShared
import Foundation
import os

/// ICU regular-expression search (F-15 AC3, AC4; ADR-0005).
///
/// - The query is compiled once per call, inside the call, with `.caseInsensitive`
///   and without `.anchorsMatchLines`, so `^\d{3}-\d{4}$` matches "555-1234" but not
///   "call 555-1234" (AC3).
/// - An invalid pattern returns no hits, never an error (AC4): the popup shows its
///   "no results" state.
/// - Matching runs over `text`, then `ocrText`; highlights are the matches in `title`.
/// - One search may spend at most ``timeLimit`` matching. A pathological pattern is
///   stopped there (`BoundedRegex`), and the documents not yet searched are left out
///   (logged), so one keystroke can't hang the popup (NFR-02).
/// - A document that lacks a literal scalar every match needs (up to case,
///   ``RegexLiterals``, `ScalarAnchors`) is skipped without running ICU on it. A
///   pattern such as `.𝐇` has no literal prefix for ICU to scan for, so ICU would
///   try a match at every position of every text (NFR-02, NFR-07).
public struct RegexSearchEngine: SearchEngine {
    /// The default budget for one search over all documents.
    public static let defaultTimeLimit: Duration = .milliseconds(250)

    public let timeLimit: Duration

    public init(timeLimit: Duration = RegexSearchEngine.defaultTimeLimit) {
        self.timeLimit = timeLimit
    }

    public func search(_ query: String, in documents: [SearchDocument]) async throws -> [SearchHit] {
        try searchNow(query, in: documents)
    }

    func searchNow(_ query: String, in documents: [SearchDocument]) throws -> [SearchHit] {
        guard !query.isEmpty else {
            return documents.map { SearchHit(id: $0.id) }
        }
        guard let regex = try? BoundedRegex(pattern: query, caseInsensitive: true) else { return [] }
        let anchors = RegexLiterals.anchors(for: query)
        let deadline = ContinuousClock.now + timeLimit
        var hits: [SearchHit] = []
        for (index, document) in documents.enumerated() {
            if index.isMultiple(of: SearchCancellation.stride) {
                try Task.checkCancellation()
            }
            if let anchors, !anchors.mayMatch(document.text), document.ocrText.map(anchors.mayMatch) != true {
                continue
            }
            switch Self.firstMatch(regex, in: document, deadline: deadline) {
            case .found:
                hits.append(SearchHit(id: document.id, titleHighlights: regex.matchRanges(in: document.title, deadline: deadline).ranges))
            case .notFound:
                continue
            case .stopped:
                try Task.checkCancellation()
                Log.logger(.search).notice(
                    "regex search ran out of time after \(index, privacy: .public) of \(documents.count, privacy: .public) items"
                )
                return hits
            }
        }
        return hits
    }

    private static func firstMatch(
        _ regex: BoundedRegex,
        in document: SearchDocument,
        deadline: ContinuousClock.Instant
    ) -> BoundedRegex.Search {
        let inText = regex.firstMatch(in: document.text, deadline: deadline)
        guard inText == .notFound, let ocrText = document.ocrText else { return inText }
        return regex.firstMatch(in: ocrText, deadline: deadline)
    }
}

/// The literal scalars that every match of an ICU pattern contains (NFR-02, NFR-07).
///
/// Deliberately conservative, so it never names a scalar a match could do without:
/// - the pattern is split at its top-level `|` (``branches(of:)``), and a text that
///   matches contains every named scalar of at least one branch;
/// - in a branch, the scan reads top-level literals left to right and stops at the
///   first `\\`, `[`, `(` or `{`, whose syntax it doesn't follow;
/// - a literal followed by `?` or `*` (zero or more) is optional and not named; `+`
///   keeps it required. `.`, `^` and `$` are not literals.
///
/// Matching is case-insensitive, so a named scalar stands for its case relatives
/// (`ScalarAnchors`, `CaseRelations`).
enum RegexLiterals {
    /// At most this many branches are checked.
    static let maxBranches = 4

    /// A text can match `pattern` only if some branch's anchors may match it; `nil`
    /// when that can't be told (then every text is searched).
    static func anchors(for pattern: String) -> RegexAnchors? {
        guard let branches = branches(of: pattern), branches.count <= maxBranches else { return nil }
        var anchors: [ScalarAnchors] = []
        for branch in branches {
            // A branch without a useful anchor may match any text.
            guard let branchAnchors = ScalarAnchors(required: required(in: branch)) else { return nil }
            anchors.append(branchAnchors)
        }
        return RegexAnchors(branches: anchors)
    }

    /// The pattern split at its top-level `|`. A `|` inside a class (`[a|b]`, nested
    /// sets included) is a literal and doesn't split (T-116: before, any class with a
    /// `|` gave up, so a long pattern with both searched every text with ICU). `nil`
    /// when the split can't be done safely: an inline flag or comment (`(?`, which can
    /// change how the rest is read), a class that starts with `]` or `^]` (whether ICU
    /// reads that `]` as a literal isn't modelled), or unbalanced parentheses or classes.
    static func branches(of pattern: String) -> [[Unicode.Scalar]]? {
        let scalars = Array(pattern.unicodeScalars)
        guard scalars.contains("|") else { return [scalars] }
        guard !zip(scalars, scalars.dropFirst()).contains(where: { $0 == "(" && $1 == "?" }) else {
            return nil
        }
        var branches: [[Unicode.Scalar]] = []
        var current: [Unicode.Scalar] = []
        var depth = 0
        var index = 0
        while index < scalars.count {
            let end: Int
            switch scalars[index] {
            case "\\":
                // An escape: `\Q` quotes up to `\E`; any other escapes one scalar.
                end = escapeEnd(scalars, from: index)
            case "[":
                // A class, whose `|`, `(` and `)` are literals.
                guard let classEnd = classEnd(scalars, from: index) else { return nil }
                end = classEnd
            case "(", ")":
                depth += scalars[index] == "(" ? 1 : -1
                guard depth >= 0 else { return nil }
                end = index + 1
            case "|" where depth == 0:
                branches.append(current)
                current = []
                index += 1
                continue
            default:
                end = index + 1
            }
            current += scalars[index ..< end]
            index = end
        }
        return depth == 0 ? branches + [current] : nil
    }

    /// The index after the class that starts at `start` (a `[`), nested sets and
    /// escapes included; `nil` when a set starts with `]` or `^]` or isn't closed.
    private static func classEnd(_ scalars: [Unicode.Scalar], from start: Int) -> Int? {
        var depth = 0
        var index = start
        while index < scalars.count {
            switch scalars[index] {
            case "\\":
                index = escapeEnd(scalars, from: index)
                continue
            case "[":
                let next = index + 1 < scalars.count ? scalars[index + 1] : nil
                let afterCaret = index + 2 < scalars.count ? scalars[index + 2] : nil
                guard next != "]", next != "^" || afterCaret != "]" else { return nil }
                depth += 1
            case "]":
                depth -= 1
                if depth == 0 {
                    return index + 1
                }
            default:
                break
            }
            index += 1
        }
        return nil
    }

    /// The index after the escape that starts at `index` (a `\`).
    private static func escapeEnd(_ scalars: [Unicode.Scalar], from index: Int) -> Int {
        guard index + 1 < scalars.count else { return scalars.count }
        guard scalars[index + 1] == "Q" else { return index + 2 }
        var end = index + 2
        while end < scalars.count {
            if scalars[end] == "\\", end + 1 < scalars.count, scalars[end + 1] == "E" {
                return end + 2
            }
            end += 1
        }
        return scalars.count
    }

    /// The literal scalars every match of `branch` (a pattern without a top-level
    /// `|`) contains.
    static func required(in branch: some Collection<Unicode.Scalar>) -> [Unicode.Scalar] {
        var required: [Unicode.Scalar] = []
        var pending: Unicode.Scalar?
        for scalar in branch {
            switch scalar {
            case "?", "*":
                // The pending literal may occur zero times.
                pending = nil
            case "+":
                continue
            case "\\", "[", "(", "{", ")", "|":
                if scalar != "{", let literal = pending {
                    required.append(literal)
                }
                return required
            case ".", "^", "$":
                if let literal = pending {
                    required.append(literal)
                }
                pending = nil
            default:
                if let literal = pending {
                    required.append(literal)
                }
                pending = scalar
            }
        }
        if let literal = pending {
            required.append(literal)
        }
        return required
    }
}

/// The anchors of each top-level branch of a pattern: a text may match when it may
/// match some branch.
struct RegexAnchors {
    let branches: [ScalarAnchors]

    func mayMatch(_ text: String) -> Bool {
        branches.contains { $0.mayMatch(text) }
    }
}
