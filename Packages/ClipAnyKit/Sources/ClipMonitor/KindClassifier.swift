import ClipShared
import Foundation

/// Decides what a copy is, from the types that were read (architecture §3.4).
///
/// Priority: file > image > colour > rich text > text. A native colour type (F-06 AC3)
/// outranks text; hex text stays text with a `colorHex` (F-06 AC1).
enum KindClassifier {
    static let richTextTypes: Set = [PasteboardType.rtf, PasteboardType.rtfd, PasteboardType.html]
    static let textTypes: Set = [PasteboardType.plainText, PasteboardType.url]
    static let colorTypes = Set(PasteboardType.colorTypes)

    /// `nil` when nothing in the copy is something clipAny stores.
    static func kind(of representations: [Representation]) -> ItemKind? {
        kind(ofTypes: Set(representations.map(\.type)))
    }

    /// The same decision from the type identifiers alone, before any building
    /// (the content-type filter, F-07).
    static func kind(ofTypes types: Set<String>) -> ItemKind? {
        if types.contains(PasteboardType.fileURL) {
            return .file
        }
        if !types.isDisjoint(with: PasteboardType.imagePreference) {
            return .image
        }
        if !types.isDisjoint(with: colorTypes) {
            return .color
        }
        if !types.isDisjoint(with: richTextTypes) {
            return .richText
        }
        if !types.isDisjoint(with: textTypes) {
            return .text
        }
        return nil
    }

    /// The uppercase `#RRGGBB(AA)` when the whole text (ignoring surrounding
    /// whitespace) matches `^#?[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$` (F-06).
    static func colorHex(in text: String) -> String? {
        HexColor.code(in: text)
    }
}
