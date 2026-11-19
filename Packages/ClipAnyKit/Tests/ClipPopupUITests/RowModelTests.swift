import ClipSettings
import ClipShared
import CoreGraphics
import Foundation
import Testing
@testable import ClipPopupUI

/// What a row shows, independent of SwiftUI (F-04, F-20, F-26).
struct RowModelTests {
    private static let date = Date(timeIntervalSince1970: 1_800_000_000)

    private static func summary(
        _ id: Int64,
        kind: ItemKind = .text,
        pinKey: PinKey? = nil,
        pinOrder: Int? = nil,
        thumbnail: Data? = nil,
        pixelSize: PixelSize? = nil,
        source: AppIdentity? = nil
    ) -> ClipSummary {
        ClipSummary(
            id: ItemID(id), kind: kind, title: "item \(id)", isPinned: pinOrder != nil, pinKey: pinKey, pinOrder: pinOrder,
            firstCopiedAt: date, lastCopiedAt: date, source: source, thumbnailPNG: thumbnail, pixelSize: pixelSize, byteSize: 10
        )
    }

    private static let safari = AppIdentity(bundleID: "com.apple.Safari", name: "Safari")

    @Test func testShortcutHintOnlyForFirstNine() {
        let rows = RowModel.rows(from: (1 ... 12).map { Self.summary($0) }, hits: nil, placement: .top)
        #expect(rows.prefix(9).map(\.shortcutHint) == (1 ... 9).map { "⌘\($0)" })
        #expect(rows.dropFirst(9).allSatisfy { $0.shortcutHint == nil })
        #expect(rows[0].accessibilityHint?.contains("1") == true)
    }

    @Test func testPinnedRowHasIndicatorAndKey() throws {
        let key = try #require(PinKey(rawValue: "k"))
        let rows = RowModel.rows(
            from: [Self.summary(1), Self.summary(2, pinKey: key, pinOrder: 0), Self.summary(3, pinOrder: 1)],
            hits: nil,
            placement: .top
        )
        let pinned = try #require(rows.first { $0.id == ItemID(2) })
        #expect(pinned.showsPinIndicator)
        #expect(pinned.pinKeyHint == "⌘K")
        #expect(pinned.accessibilityLabel.contains(String(localized: "Pinned", comment: "VoiceOver: the item is pinned.")))

        let pinnedWithoutKey = try #require(rows.first { $0.id == ItemID(3) })
        #expect(pinnedWithoutKey.showsPinIndicator)
        #expect(pinnedWithoutKey.pinKeyHint == nil)

        let unpinned = try #require(rows.first { $0.id == ItemID(1) })
        #expect(!unpinned.showsPinIndicator)
        #expect(unpinned.pinKeyHint == nil)
    }

    @Test func testImageRowUsesThumbnail() throws {
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        let rows = RowModel.rows(
            from: [
                Self.summary(1, kind: .image, thumbnail: png, pixelSize: PixelSize(width: 1920, height: 1080)),
                Self.summary(2, kind: .image, thumbnail: png, pixelSize: PixelSize(width: 20, height: 10)),
                Self.summary(3, kind: .text, thumbnail: png),
            ],
            hits: nil,
            placement: .top
        )
        // Large image: scaled down to the image-height setting, aspect kept (F-04 AC1).
        #expect(rows[0].thumbnailPNG == png)
        let size = try #require(rows[0].thumbnailSize(imageHeight: 40))
        #expect(size.height <= 40)
        #expect(abs(size.width / size.height - 1920.0 / 1080.0) < 0.01)
        // Small image: never scaled up.
        #expect(rows[1].thumbnailSize(imageHeight: 40) == CGSize(width: 20, height: 10))
        // Only image rows use a thumbnail.
        #expect(rows[2].thumbnailPNG == nil)
        #expect(rows[2].thumbnailSize(imageHeight: 40) == nil)
    }

    /// F-32 AC1: an item copied from Safari names Safari as its source (row and
    /// preview metadata); an item from an unknown app names none.
    @Test func testSourceNameIsSafari() {
        let rows = RowModel.rows(from: [Self.summary(1, source: Self.safari), Self.summary(2)], hits: nil, placement: .top)
        #expect(rows[0].sourceName == "Safari")
        #expect(rows[1].sourceName == nil)
        let metadata = PreviewMetadata(summary: rows[0].summary)
        #expect(metadata.source == "Safari")
        #expect(metadata.sourceBundleID == "com.apple.Safari")
    }

    /// F-32 AC2: with "Show app icons" on the row shows its source app's icon; off
    /// (the default) it shows none. Without a known bundle id there is no icon either.
    @Test func testAppIconShownOnlyWhenEnabled() {
        let rows = RowModel.rows(
            from: [
                Self.summary(1, source: Self.safari),
                Self.summary(2),
                Self.summary(3, source: AppIdentity(bundleID: nil, name: "Other device", isRemoteDevice: true)),
            ],
            hits: nil,
            placement: .top
        )
        #expect(!SettingsDefaults.showAppIcons, "off by default")
        #expect(rows.map { $0.appIconBundleID(showAppIcons: SettingsDefaults.showAppIcons) } == [nil, nil, nil])
        #expect(rows.map { $0.appIconBundleID(showAppIcons: true) } == ["com.apple.Safari", nil, nil])
    }
}
