/// Builds a row title from captured text (architecture §4.1 `item.title`).
///
/// - Uses the first line that has visible content, so a copy starting with blank
///   lines still gets a title. Leading and trailing spaces of that line are kept,
///   because F-52 can show them.
/// - Removes U+FFFC OBJECT REPLACEMENT CHARACTER (EC-18).
/// - Keeps at most ``maxLength`` characters.
/// - Work is bounded by the first non-blank line, so a 10 MB copy costs no more
///   than its first lines (NFR-06).
public enum TitleSanitizer {
    public static let maxLength = 1000
    static let objectReplacement: Character = "\u{FFFC}"

    /// The title, and whether the text has lines it doesn't show (F-50 AC2).
    public static func firstLine(of text: String) -> (title: String, hasMoreLines: Bool) {
        var index = text.startIndex
        var skippedLine = false
        while index < text.endIndex {
            let lineEnd = text[index...].firstIndex(where: \.isNewline) ?? text.endIndex
            var line = String(text[index ..< lineEnd])
            line.removeAll { $0 == objectReplacement }
            if line.contains(where: { !$0.isWhitespace }) {
                return (String(line.prefix(maxLength)), skippedLine || lineEnd < text.endIndex)
            }
            guard lineEnd < text.endIndex else { break }
            skippedLine = true
            index = text.index(after: lineEnd)
        }
        return ("", skippedLine)
    }

    public static func title(from text: String) -> String {
        firstLine(of: text).title
    }
}
