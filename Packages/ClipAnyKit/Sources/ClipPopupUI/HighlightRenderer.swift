import ClipSettings
import Foundation
import SwiftUI

/// Turns a row title and its match ranges into an `AttributedString` in the F-16
/// style (architecture §9):
///
/// - bold: `.font(.body.bold())`
/// - italic: `.font(.body.italic())`
/// - underline: `.underlineStyle(.single)`
/// - colour: a yellow background with black text, so the match stays readable in
///   dark mode and on the selected row; with Increase Contrast it is underlined too,
///   because yellow on a light background hardly stands out (NFR-14).
///
/// Ranges are UTF-16 offsets (`SearchHit.titleHighlights`). They are clamped to the
/// title, merged when they overlap, and widened to whole Unicode scalars, so a bad
/// range can never trap. Only visible rows build one (the list is lazy).
public enum HighlightRenderer {
    public static func attributedTitle(
        _ title: String,
        highlights: [Range<Int>],
        style: HighlightStyle,
        increaseContrast: Bool = false
    ) -> AttributedString {
        var attributed = AttributedString(title)
        for range in scalarRanges(in: title, highlights) {
            guard let target = Range(range, in: attributed) else { continue }
            apply(style, increaseContrast: increaseContrast, to: &attributed[target])
        }
        return attributed
    }

    private static func apply(_ style: HighlightStyle, increaseContrast: Bool, to text: inout AttributedSubstring) {
        switch style {
        case .bold:
            text.font = .body.bold()
        case .italic:
            text.font = .body.italic()
        case .underline:
            text.underlineStyle = .single
        case .colour:
            text.backgroundColor = .yellow
            text.foregroundColor = .black
            if increaseContrast {
                text.underlineStyle = .single
            }
        }
    }

    /// The UTF-16 ranges clamped to `title`, merged, and widened to scalar
    /// boundaries, as `String` index ranges.
    static func scalarRanges(in title: String, _ highlights: [Range<Int>]) -> [Range<String.Index>] {
        let length = title.utf16.count
        let clamped = highlights
            .map { range in
                let lower = min(max(range.lowerBound, 0), length)
                return lower ..< min(max(range.upperBound, lower), length)
            }
            .filter { !$0.isEmpty }
            .sorted { $0.lowerBound < $1.lowerBound }
        var merged: [Range<Int>] = []
        for range in clamped {
            if let last = merged.last, range.lowerBound <= last.upperBound {
                merged[merged.count - 1] = last.lowerBound ..< max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        let utf16 = title.utf16
        return merged.map { range in
            var lower = utf16.index(utf16.startIndex, offsetBy: range.lowerBound)
            var upper = utf16.index(utf16.startIndex, offsetBy: range.upperBound)
            // Inside a surrogate pair: widen to the whole scalar.
            while lower > utf16.startIndex, lower.samePosition(in: title.unicodeScalars) == nil {
                utf16.formIndex(before: &lower)
            }
            while upper < utf16.endIndex, upper.samePosition(in: title.unicodeScalars) == nil {
                utf16.formIndex(after: &upper)
            }
            return lower ..< upper
        }
    }
}
