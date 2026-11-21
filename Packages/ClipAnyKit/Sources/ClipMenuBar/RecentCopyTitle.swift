import ClipShared
import Foundation

/// The text shown next to the menu bar icon (F-48). Pure.
///
/// - Only text items show text: images, files and colours show the icon alone.
/// - The text is the item's sanitised title (`TitleSanitizer`: its first line,
///   control characters removed), never its custom title.
/// - It is cut to the configured length (5–60 characters, default 20) plus "…".
/// - Concealed and transient copies are never recorded (NFR-11), so they never get
///   here; a skipped copy leaves the title as it was.
public enum RecentCopyTitle {
    /// Appended to a cut title.
    public static let ellipsis = "…"

    /// The text a `summary` contributes: its title for text and rich text, else `nil`.
    public static func text(for summary: ClipSummary?) -> String? {
        guard let summary, summary.kind == .text || summary.kind == .richText else { return nil }
        return summary.title
    }

    /// What the menu bar shows for `text`: `nil` (icon only) when the option is off
    /// or there is no text; else the text cut to `length` characters plus "…".
    public static func display(_ text: String?, enabled: Bool, length: Int) -> String? {
        guard enabled, let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let limit = max(length, 1)
        guard trimmed.count > limit else { return trimmed }
        return String(trimmed.prefix(limit)) + ellipsis
    }
}
