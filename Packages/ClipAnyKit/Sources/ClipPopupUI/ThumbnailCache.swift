import AppKit
import ClipShared

/// Decoded thumbnails, keyed by item (ADR-0006, NFR-04). PNG data is decoded into an
/// `NSImage` once and kept within a cost limit; ``purge()`` runs when the popup closes.
@MainActor
public final class ThumbnailCache {
    private let cache = NSCache<NSNumber, NSImage>()

    /// - Parameter costLimit: the total PNG bytes kept (architecture §10: 20 MB).
    public init(costLimit: Int = 20 * 1_048_576) {
        cache.totalCostLimit = costLimit
    }

    /// The row's thumbnail, decoded on first use; `nil` for rows without one.
    public func image(for row: RowModel) -> NSImage? {
        guard let png = row.thumbnailPNG else { return nil }
        let key = NSNumber(value: row.id.rawValue)
        if let image = cache.object(forKey: key) {
            return image
        }
        guard let image = NSImage(data: png) else { return nil }
        cache.setObject(image, forKey: key, cost: png.count)
        return image
    }

    public func purge() {
        cache.removeAllObjects()
    }
}
