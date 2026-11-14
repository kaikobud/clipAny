import ClipShared
import Foundation
import ImageIO

/// Image metadata and thumbnails through ImageIO, off the main thread (NFR-04,
/// EC-02). The full image is never decoded: ImageIO reads the header for the pixel
/// size and decodes straight to the thumbnail size.
enum Thumbnailer {
    /// The longest side of a stored thumbnail (architecture §4.1).
    static let maxPixelSize = 400

    /// The image's pixel dimensions, from its header.
    static func pixelSize(of data: Data) -> PixelSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return PixelSize(width: width, height: height)
    }

    /// A PNG at most `maxPixelSize` on its longest side (never upscaled), with the
    /// image's orientation applied. `nil` if the data can't be decoded.
    static func thumbnailPNG(of data: Data, maxPixelSize: Int = maxPixelSize) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, PasteboardType.png as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, thumbnail, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}
