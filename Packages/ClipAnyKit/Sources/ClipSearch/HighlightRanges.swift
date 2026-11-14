import Foundation

/// Highlight ranges for row titles (F-16, architecture §9): UTF-16 offsets into the
/// title, which the row turns into attributed-string runs.
public enum HighlightRanges {
    /// Every non-overlapping, case-insensitive, literal occurrence of `query` in
    /// `title`, left to right.
    public static func exact(_ query: String, in title: String) -> [Range<Int>] {
        guard !query.isEmpty else { return [] }
        var ranges: [Range<Int>] = []
        var searchStart = title.startIndex
        var offset = 0 // UTF-16 offset of `searchStart`
        while searchStart < title.endIndex {
            let remaining = searchStart ..< title.endIndex
            guard let match = title.range(of: query, options: [.caseInsensitive, .literal], range: remaining), !match.isEmpty
            else { break }
            let lower = offset + title.utf16.distance(from: searchStart, to: match.lowerBound)
            let upper = lower + title.utf16.distance(from: match.lowerBound, to: match.upperBound)
            ranges.append(lower ..< upper)
            searchStart = match.upperBound
            offset = upper
        }
        return ranges
    }
}
