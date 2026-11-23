import AppKit
import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipPopupUI

/// The row thumbnail cache (architecture §10, NFR-04, EC-02).
@MainActor
struct ThumbnailCacheTests {
    private static let thumbnailCost = 400 * 225 * 4

    private func row(_ id: Int64, seed: UInt64? = nil) -> RowModel {
        let png = PerfFixtures.png(size: PerfFixtures.thumbnailSize, seed: seed ?? UInt64(id))
        let summary = ClipSummary(
            id: ItemID(id), kind: .image, title: "", firstCopiedAt: .distantPast, lastCopiedAt: .distantPast,
            thumbnailPNG: png, pixelSize: PerfFixtures.imageSize, byteSize: 2_000_000
        )
        return RowModel(summary: summary, position: Int(id))
    }

    /// Each thumbnail is decoded once and charged its decoded size (400 × 225 × 4
    /// bytes), not its much smaller PNG size; the default limit is 20 MB.
    @Test func testCostIsDecodedSizeAndDecodedOnce() throws {
        #expect(ThumbnailCache.defaultCostLimit == 20 * 1_048_576)
        #expect(ThumbnailCache().costLimit == 20 * 1_048_576)
        #expect(ThumbnailCache.decodedCost(width: 400, height: 225) == Self.thumbnailCost)
        #expect(ThumbnailCache.decodedCost(width: -1, height: 5) == 0)
        let cache = ThumbnailCache()
        let first = row(1)
        let png = try #require(first.thumbnailPNG)
        #expect(png.count < Self.thumbnailCost, "the PNG is smaller than its bitmap")

        let image = try #require(cache.image(for: first))
        #expect(image.size == NSSize(width: 400, height: 225))
        #expect(cache.storedCount == 1)
        #expect(cache.storedCost == Self.thumbnailCost)
        #expect(cache.image(for: first) === image, "decoded once, then reused")
        #expect(cache.storedCount == 1)

        let text = RowModel(summary: ClipSummary(
            id: ItemID(9), kind: .text, title: "t", firstCopiedAt: .distantPast, lastCopiedAt: .distantPast, byteSize: 1
        ), position: 9)
        #expect(cache.image(for: text) == nil)
        let broken = RowModel(summary: ClipSummary(
            id: ItemID(10), kind: .image, title: "", firstCopiedAt: .distantPast, lastCopiedAt: .distantPast,
            thumbnailPNG: Data("not a png".utf8), byteSize: 1
        ), position: 10)
        #expect(cache.image(for: broken) == nil)
        #expect(cache.storedCount == 1)
    }

    /// NFR-04: the decoded total stays within the cost limit; the oldest go first.
    @Test func testCostLimitBoundsDecodedBytes() {
        let limit = 3 * Self.thumbnailCost + Self.thumbnailCost / 2
        let cache = ThumbnailCache(costLimit: limit)
        for id in 1 ... 10 {
            #expect(cache.image(for: row(Int64(id))) != nil)
            #expect(cache.storedCost <= limit)
        }
        #expect(cache.storedCount == 3)
        #expect(cache.storedCost == 3 * Self.thumbnailCost)
    }

    /// The popup closing purges every decoded thumbnail.
    @Test func testPurgeEmptiesCache() {
        let cache = ThumbnailCache()
        for id in 1 ... 5 {
            _ = cache.image(for: row(Int64(id)))
        }
        #expect(cache.storedCount == 5)
        cache.purge()
        #expect(cache.storedCount == 0)
        #expect(cache.storedCost == 0)
        #expect(cache.image(for: row(1)) != nil, "decoded again on the next opening")
        #expect(cache.storedCount == 1)
    }
}
