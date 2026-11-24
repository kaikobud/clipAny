import ClipShared
import Foundation

/// Picks the canonical input of the de-duplication key per kind (architecture §4.3,
/// F-37, EC-12) and hashes it with `ContentHash`.
enum ContentHasher {
    /// Text and rich text: the full plain text (not trimmed, not capped), so the
    /// same text with different type sets (a Safari URL copy) is one item.
    static func text(_ plainText: String) -> ContentHash {
        .text(plainText)
    }

    /// Files: the ordered file paths.
    static func files(_ urls: [URL]) -> ContentHash {
        .files(urls)
    }

    /// Images: the bytes of every pasteboard item's image, in order (EC-33), each in its
    /// preferred format (PNG > TIFF > JPEG > HEIC): several formats are one image.
    static func images(in representations: [Representation]) -> ContentHash {
        let byItem = Dictionary(grouping: representations, by: \.pasteboardItemIndex)
        return .images(byItem.keys.sorted().compactMap { primaryImage(in: byItem[$0] ?? [])?.data })
    }

    /// The representation an image item is thumbnailed from.
    static func primaryImage(in representations: [Representation]) -> Representation? {
        for type in PasteboardType.imagePreference {
            if let representation = representations.first(where: { $0.type == type }) {
                return representation
            }
        }
        return nil
    }
}
