import ClipShared
import Foundation

/// Turns a `PasteboardSnapshot` into a `NewClip` (architecture §3.4). Pure and
/// `Sendable`: it runs inside the monitor's isolation, never on the main thread.
///
/// - Kind: file > image > colour > rich text > text (`KindClassifier`).
/// - Title: `TitleSanitizer` on the plain text (first non-blank line, U+FFFC
///   stripped, EC-18). Files: the first file name plus " +N" (F-05 AC1).
/// - `searchText`: at most the first 100,000 characters (NFR-06).
/// - `contentHash`: architecture §4.3 (`ContentHasher`).
/// - Images: a ≤ 400 px PNG thumbnail and the pixel size via ImageIO; the original
///   bytes are kept unchanged (F-04 AC2).
/// - `colorHex` for hex-colour text (F-06 AC1) and native colours (AC3,
///   `ClipBuilder+Color`).
public struct ClipBuilder: Sendable {
    /// Types that describe a copy rather than hold its content; not stored. (A
    /// stored Universal Clipboard marker would make clipAny's own re-copy look remote.)
    static let metadataTypes: Set = [SourceAppResolver.sourceType, CaptureRules.remoteClipboardType]

    public init() {}

    /// `nil` when the snapshot holds nothing clipAny stores. Throws
    /// `CancellationError` if the calling task was cancelled before image work.
    public func build(_ snapshot: PasteboardSnapshot, source: AppIdentity?, now: Date) throws -> NewClip? {
        let representations = Self.representations(of: snapshot)
        guard let kind = KindClassifier.kind(of: representations) else { return nil }
        return try build(kind, representations, source: source, now: now)
    }

    private func build(_ kind: ItemKind, _ representations: [Representation], source: AppIdentity?, now: Date) throws -> NewClip? {
        switch kind {
        case .file:
            return fileClip(representations, source: source, now: now)
        case .image:
            try Task.checkCancellation()
            return imageClip(representations, source: source, now: now)
        case .text, .richText:
            return textClip(kind: kind, representations, source: source, now: now)
        case .color:
            if let clip = colorClip(representations, source: source, now: now) {
                return clip
            }
            // Colour data that doesn't decode: the other types decide (never `.color`).
            guard let other = Self.kindIgnoringColor(representations) else { return nil }
            return try build(other, representations, source: source, now: now)
        }
    }

    static func representations(of snapshot: PasteboardSnapshot) -> [Representation] {
        snapshot.items.enumerated().flatMap { index, item in
            item.filter { !metadataTypes.contains($0.type) }
                .map { Representation(pasteboardItemIndex: index, type: $0.type, data: $0.data) }
        }
    }

    /// Plain text: `public.utf8-plain-text`, else derived from RTF / RTFD / HTML
    /// (never fetching anything, EC-04), else a bare `public.url`.
    static func plainText(of representations: [Representation]) -> String? {
        let content = ClipContent(id: ItemID(0), kind: .text, representations: representations)
        if let text = content.plainText {
            return text
        }
        return content.firstRepresentation(of: PasteboardType.url).flatMap { String(data: $0.data, encoding: .utf8) }
    }

    static func searchText(_ text: String) -> String {
        String(text.prefix(NewClip.searchTextLimit))
    }

    private func textClip(kind: ItemKind, _ representations: [Representation], source: AppIdentity?, now: Date) -> NewClip {
        let text = Self.plainText(of: representations) ?? ""
        let line = TitleSanitizer.firstLine(of: text)
        return NewClip(
            kind: kind,
            title: line.title,
            hasMoreLines: line.hasMoreLines,
            searchText: Self.searchText(text),
            contentHash: ContentHasher.text(text),
            representations: representations,
            source: source,
            colorHex: KindClassifier.colorHex(in: text),
            capturedAt: now
        )
    }

    private func fileClip(_ representations: [Representation], source: AppIdentity?, now: Date) -> NewClip? {
        let urls = ClipContent(id: ItemID(0), kind: .file, representations: representations).fileURLs
        guard let first = urls.first else { return nil }
        let name = TitleSanitizer.title(from: first.lastPathComponent)
        return NewClip(
            kind: .file,
            title: urls.count > 1 ? "\(name) +\(urls.count - 1)" : name,
            searchText: Self.searchText(urls.map(\.path).joined(separator: "\n")),
            contentHash: ContentHasher.files(urls),
            representations: representations,
            source: source,
            fileCount: urls.count,
            capturedAt: now
        )
    }

    private func imageClip(_ representations: [Representation], source: AppIdentity?, now: Date) -> NewClip? {
        guard let primary = ContentHasher.primaryImage(in: representations) else { return nil }
        let text = Self.plainText(of: representations) ?? ""
        return NewClip(
            kind: .image,
            title: TitleSanitizer.title(from: text),
            searchText: Self.searchText(text),
            contentHash: ContentHasher.images(in: representations),
            representations: representations,
            source: source,
            thumbnailPNG: Thumbnailer.thumbnailPNG(of: primary.data),
            pixelSize: Thumbnailer.pixelSize(of: primary.data),
            capturedAt: now
        )
    }
}
