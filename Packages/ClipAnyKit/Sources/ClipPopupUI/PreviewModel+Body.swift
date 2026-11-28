import AppKit
import ClipShared
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Building the preview's body (F-31, EC-01, EC-04, I-05), off the main actor.
extension PreviewModel {
    /// The body for `content`. Runs on the global executor, never on the main actor.
    nonisolated static func body(for content: ClipContent) async -> PreviewBody {
        if content.kind == .image, let image = imageBody(content) {
            return image
        }
        if content.kind == .file {
            let paths = content.fileURLs.map(\.path).joined(separator: "\n")
            return paths.isEmpty ? .unavailable : .text(paths, truncated: false)
        }
        // A native colour: its hex (F-06 AC3), not any text the copy carried.
        if content.kind == .color, let hex = content.nativeColorHex {
            return .text(hex, truncated: false)
        }
        if let rich = richTextBody(content) {
            return rich
        }
        if let plain = content.firstRepresentation(of: PasteboardType.plainText) {
            return cappedText(plain.data)
        }
        // RTFD or HTML-only content: its plain text. HTML is never rendered (I-05, EC-04).
        guard let text = content.plainText else { return .unavailable }
        return cappedText(Data(text.utf8))
    }

    /// RTF up to ``textLimit`` bytes, rendered with its formatting (AppKit
    /// attributes: fonts, colours). Larger RTF shows as capped plain text.
    nonisolated static func richTextBody(_ content: ClipContent) -> PreviewBody? {
        guard let rtf = content.firstRepresentation(of: PasteboardType.rtf), rtf.data.count <= textLimit,
              let attributed = NSAttributedString(rtf: rtf.data, documentAttributes: nil)
        else { return nil }
        let rich = (try? AttributedString(attributed, including: \.appKit)) ?? AttributedString(attributed)
        return .richText(rich)
    }

    /// The first ``textLimit`` bytes of UTF-8 `data`, cut at a character boundary.
    nonisolated static func cappedText(_ data: Data) -> PreviewBody {
        var end = min(data.count, textLimit)
        // Back up over UTF-8 continuation bytes (10xxxxxx) to a scalar boundary.
        while end < data.count, end > 0, data[data.startIndex + end] & 0xC0 == 0x80 {
            end -= 1
        }
        guard let text = String(bytes: data.prefix(end), encoding: .utf8) else { return .unavailable }
        return .text(text, truncated: end < data.count)
    }

    /// The first image representation, downsampled to ``imageMaxPixelSize`` with
    /// ImageIO and re-encoded as PNG.
    nonisolated static func imageBody(_ content: ClipContent) -> PreviewBody? {
        guard let data = PasteboardType.imagePreference.lazy.compactMap({ content.firstRepresentation(of: $0)?.data }).first,
              let source = CGImageSourceCreateWithData(data as CFData, nil)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: imageMaxPixelSize,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return .image(output as Data)
    }
}
