import ClipShared
import Foundation

/// Native colour copies (F-06 AC3, T-099).
extension ClipBuilder {
    /// A colour item: title, `searchText` and `colorHex` are the sRGB hex; every
    /// representation is kept, so pasting gives back a colour. `nil` when no colour
    /// representation decodes; the caller then classifies the copy by its other types.
    func colorClip(_ representations: [Representation], source: AppIdentity?, now: Date) -> NewClip? {
        let content = ClipContent(id: ItemID(0), kind: .color, representations: representations)
        guard let hex = content.nativeColorHex else { return nil }
        return NewClip(
            kind: .color,
            title: hex,
            searchText: hex,
            contentHash: .color(hex),
            representations: representations,
            source: source,
            colorHex: hex,
            capturedAt: now
        )
    }

    /// The kind of a copy whose colour data didn't decode, from its other types.
    static func kindIgnoringColor(_ representations: [Representation]) -> ItemKind? {
        KindClassifier.kind(ofTypes: Set(representations.map(\.type)).subtracting(PasteboardType.colorTypes))
    }
}
