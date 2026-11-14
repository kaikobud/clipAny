// AppKit is imported for `NSAttributedString(rtf:documentAttributes:)` and
// `NSAttributedString(rtfd:documentAttributes:)` only: on macOS these Foundation-class
// initialisers are declared in AppKit, not Foundation. They parse locally, never
// touch the network (EC-04), and are safe off the main thread. No UI is used here.
import AppKit
import Foundation

public extension ClipContent {
    /// The item's text: `public.utf8-plain-text` if present, else derived from RTF /
    /// RTFD, else from HTML with its tags stripped (no network, EC-04, I-05).
    /// `nil` when there is no textual representation.
    var plainText: String? {
        if let text = utf8String(of: PasteboardType.plainText) {
            return text
        }
        if let text = attributedString(of: PasteboardType.rtf)?.string {
            return text
        }
        if let text = attributedString(of: PasteboardType.rtfd)?.string {
            return text
        }
        return utf8String(of: PasteboardType.html).map(HTMLText.plainText(from:))
    }

    private func utf8String(of type: String) -> String? {
        firstRepresentation(of: type).flatMap { String(data: $0.data, encoding: .utf8) }
    }

    private func attributedString(of type: String) -> NSAttributedString? {
        guard let representation = firstRepresentation(of: type) else { return nil }
        return type == PasteboardType.rtfd
            ? NSAttributedString(rtfd: representation.data, documentAttributes: nil)
            : NSAttributedString(rtf: representation.data, documentAttributes: nil)
    }

    /// The `public.file-url` URLs in pasteboard-item order (EC-03).
    var fileURLs: [URL] {
        representations.enumerated()
            .filter { $0.element.type == PasteboardType.fileURL }
            .sorted { ($0.element.pasteboardItemIndex, $0.offset) < ($1.element.pasteboardItemIndex, $1.offset) }
            .compactMap { URL(dataRepresentation: $0.element.data, relativeTo: nil) }
    }

    /// The first representation of `type`, by pasteboard item index, then stored order.
    func firstRepresentation(of type: String) -> Representation? {
        representations.enumerated()
            .filter { $0.element.type == type }
            .min { ($0.element.pasteboardItemIndex, $0.offset) < ($1.element.pasteboardItemIndex, $1.offset) }?
            .element
    }
}

/// Turns HTML into plain text by stripping markup. Pure string processing: nothing
/// is fetched or rendered (EC-04, NFR-08).
public enum HTMLText {
    private static let blockTags = "br|p|div|li|tr|h[1-6]|blockquote|pre|ul|ol|table|section|article|header|footer"

    public static func plainText(from html: String) -> String {
        var text = html
        // Content that is never visible text.
        text = replace(#"<!--.*?-->"#, in: text, with: "")
        text = replace(#"<(script|style|head|title|template)\b[^>]*>.*?</\1\s*>"#, in: text, with: "")
        // HTML whitespace collapses; block boundaries become line breaks.
        text = replace(#"\s+"#, in: text, with: " ")
        text = replace("</?(?:\(blockTags))\\b[^>]*>", in: text, with: "\n")
        text = replace(#"<[^>]*>"#, in: text, with: "")
        text = decodeEntities(text)
        // One line per non-empty block.
        return text
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    private static func replace(_ pattern: String, in text: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators])
        else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, range: range, withTemplate: template)
    }

    private static let namedEntities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ",
        "ndash": "–", "mdash": "—", "hellip": "…", "copy": "©", "reg": "®",
    ]

    private static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var output = ""
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            guard character == "&",
                  let semicolon = text[index...].prefix(12).firstIndex(of: ";"),
                  let decoded = decodeEntity(String(text[text.index(after: index) ..< semicolon]))
            else {
                output.append(character)
                index = text.index(after: index)
                continue
            }
            output.append(decoded)
            index = text.index(after: semicolon)
        }
        return output
    }

    private static func decodeEntity(_ name: String) -> String? {
        if let named = namedEntities[name.lowercased()] {
            return named
        }
        guard name.hasPrefix("#") else { return nil }
        let number = name.dropFirst()
        let value: UInt32? = if number.hasPrefix("x") || number.hasPrefix("X") {
            UInt32(number.dropFirst(), radix: 16)
        } else {
            UInt32(number, radix: 10)
        }
        guard let value, let scalar = UnicodeScalar(value) else { return nil }
        return String(Character(scalar))
    }
}
