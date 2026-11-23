import AppKit
import ClipShared
import ImageIO
import os

/// Decoded row thumbnails, keyed by item (ADR-0006, architecture §10, NFR-04).
///
/// - Each PNG is decoded **once**, into a bitmap, when its row is first drawn.
/// - Entries cost their **decoded** size (width × height × 4 bytes), not their PNG
///   size: a 400 × 225 thumbnail is ~360 KB in memory but often only ~30 KB as PNG,
///   so a PNG-byte limit would let the cache grow several times past its budget.
/// - `NSCache` keeps the total within ``costLimit`` (20 MB by default), evicting
///   least recently used entries, and also gives memory back under pressure.
/// - The popup calls ``purge()`` when it closes, so a closed popup holds no decoded
///   thumbnails (NFR-04, EC-02).
@MainActor
public final class ThumbnailCache {
    /// Architecture §10: 20 MB of decoded thumbnails.
    public static let defaultCostLimit = 20 * 1_048_576

    /// The total decoded bytes kept.
    public let costLimit: Int
    private let cache = NSCache<NSNumber, Entry>()
    private let ledger = Ledger()

    public init(costLimit: Int = ThumbnailCache.defaultCostLimit) {
        self.costLimit = costLimit
        cache.totalCostLimit = costLimit
        cache.delegate = ledger
    }

    /// The row's thumbnail, decoded on first use; `nil` for rows without one (or an
    /// undecodable PNG).
    public func image(for row: RowModel) -> NSImage? {
        guard let png = row.thumbnailPNG else { return nil }
        let key = NSNumber(value: row.id.rawValue)
        if let entry = cache.object(forKey: key) {
            return entry.image
        }
        guard let decoded = Self.decode(png) else { return nil }
        let entry = Entry(image: decoded.image, cost: decoded.cost)
        ledger.added(entry.cost)
        cache.setObject(entry, forKey: key, cost: entry.cost)
        return entry.image
    }

    /// Drops every decoded thumbnail (the popup closed).
    public func purge() {
        cache.removeAllObjects()
        ledger.reset()
    }

    /// The decoded bytes held now, as `NSCache` reports evictions.
    public var storedCost: Int {
        ledger.snapshot.cost
    }

    /// The number of thumbnails held now.
    public var storedCount: Int {
        ledger.snapshot.count
    }

    /// The memory a decoded image of `width` × `height` pixels takes (32-bit RGBA).
    public nonisolated static func decodedCost(width: Int, height: Int) -> Int {
        max(width, 0) * max(height, 0) * 4
    }

    /// Decodes `png` now (not lazily at first draw), so the cost charged is real.
    private static func decode(_ png: Data) -> (image: NSImage, cost: Int)? {
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, options)
        else { return nil }
        let size = NSSize(width: image.width, height: image.height)
        return (NSImage(cgImage: image, size: size), decodedCost(width: image.width, height: image.height))
    }

    /// One cached thumbnail and its cost.
    private final class Entry {
        let image: NSImage
        let cost: Int

        init(image: NSImage, cost: Int) {
            self.image = image
            self.cost = cost
        }
    }

    /// Follows what `NSCache` holds: additions here, evictions through its delegate,
    /// which `NSCache` may call on any thread (memory pressure), hence the lock.
    private final class Ledger: NSObject, NSCacheDelegate, Sendable {
        private let state = OSAllocatedUnfairLock(initialState: LedgerState())

        var snapshot: LedgerState {
            state.withLock { $0 }
        }

        func added(_ cost: Int) {
            state.withLock {
                $0.cost += cost
                $0.count += 1
            }
        }

        func reset() {
            state.withLock { $0 = LedgerState() }
        }

        func cache(_: NSCache<AnyObject, AnyObject>, willEvictObject object: Any) {
            guard let entry = object as? Entry else { return }
            let cost = entry.cost
            state.withLock {
                $0.cost = max($0.cost - cost, 0)
                $0.count = max($0.count - 1, 0)
            }
        }
    }
}

/// What a `ThumbnailCache` holds: the decoded bytes and the number of thumbnails.
private struct LedgerState {
    var cost = 0
    var count = 0
}
