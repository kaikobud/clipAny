import AppKit
import ClipSettings
import ClipShared
import ClipTestSupport
import CoreGraphics
import Foundation
import SwiftUI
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
        source: AppIdentity? = nil,
        title: String? = nil,
        customTitle: String? = nil,
        colorHex: String? = nil
    ) -> ClipSummary {
        ClipSummary(
            id: ItemID(id), kind: kind, title: title ?? "item \(id)", customTitle: customTitle, isPinned: pinOrder != nil, pinKey: pinKey,
            pinOrder: pinOrder,
            firstCopiedAt: date, lastCopiedAt: date, source: source, thumbnailPNG: thumbnail, pixelSize: pixelSize, byteSize: 10,
            colorHex: colorHex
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

    /// F-51 AC1: with "Image height" 40, image rows are at most 40 pt tall, their
    /// thumbnails fit inside (aspect ratio kept), and text rows keep their height.
    @MainActor
    @Test func testImageRowHeightCapped() throws {
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        let rows = RowModel.rows(
            from: [
                Self.summary(1, kind: .image, thumbnail: png, pixelSize: PixelSize(width: 1000, height: 2000)),
                Self.summary(2, kind: .image, thumbnail: png, pixelSize: PixelSize(width: 4000, height: 300)),
                Self.summary(3),
            ],
            hits: nil,
            placement: .top
        )
        #expect(SettingsDefaults.imageHeight == 40)
        for row in rows.prefix(2) {
            #expect(row.rowHeight(imageHeight: 40) <= 40)
            let size = try #require(row.thumbnailSize(imageHeight: 40))
            #expect(size.height <= row.rowHeight(imageHeight: 40))
        }
        #expect(rows[2].rowHeight(imageHeight: 40) == PopupLayout.rowHeight)
        // The smallest setting never makes an image row shorter than a text row.
        #expect(rows[0].rowHeight(imageHeight: 16) == PopupLayout.rowHeight)
        #expect(try #require(rows[0].thumbnailSize(imageHeight: 16)).height <= 16)

        // Drawn: the tall image's row is 40 pt, with a real thumbnail.
        let thumbnail = NSImage(size: NSSize(width: 1000, height: 2000))
        #expect(Self.renderedHeight(rows[0], options: RowDisplayOptions(imageHeight: 40), thumbnail: thumbnail) == 40)
    }

    /// F-51 AC2: changing "Image height" to 100 redraws visible image rows without
    /// reopening: the popup's root view reads the setting (through
    /// `RowDisplayOptions(settings:)`) and is invalidated when it changes; the same
    /// row then draws 100 pt tall.
    @MainActor
    @Test func testImageHeightChangeUpdatesLive() async throws {
        let png = Data([0x89, 0x50, 0x4E, 0x47])
        let image = Self.summary(1, kind: .image, thumbnail: png, pixelSize: PixelSize(width: 1000, height: 2000))
        let harness = await Harness([image, FakeHistory.text(2, "text")])
        let row = try #require(harness.viewModel.rows.first)
        let thumbnail = NSImage(size: NSSize(width: 1000, height: 2000))
        #expect(RowDisplayOptions(settings: harness.settings).imageHeight == 40)
        #expect(Self.renderedHeight(row, options: RowDisplayOptions(settings: harness.settings), thumbnail: thumbnail) == 40)

        let changed = ObservationFlag()
        withObservationTracking {
            _ = RowDisplayOptions(settings: harness.settings)
        } onChange: {
            changed.set()
        }
        harness.settings.imageHeight = 100
        #expect(changed.value, "the open popup's root view is redrawn")
        let options = RowDisplayOptions(settings: harness.settings)
        #expect(options.imageHeight == 100)
        #expect(row.rowHeight(imageHeight: options.imageHeight) == 100)
        #expect(Self.renderedHeight(row, options: options, thumbnail: thumbnail) == 100)
        #expect(harness.viewModel.rows.first?.id == row.id, "still the same rows; nothing reopened")

        // Clamped to the setting's range (16–200).
        harness.settings.imageHeight = 500
        #expect(RowDisplayOptions(settings: harness.settings).imageHeight == 200)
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

    /// F-06 AC3: a native colour item's row shows its swatch whatever "Show HEX colour
    /// swatch" says; that setting covers hex text only (F-06 AC1, AC2).
    @Test func testColorItemShowsSwatch() throws {
        let rows = RowModel.rows(
            from: [
                Self.summary(1, kind: .color, title: "#FF8800", colorHex: "#FF8800"),
                Self.summary(2, title: "#00AAFF", colorHex: "#00AAFF"),
            ],
            hits: nil,
            placement: .top
        )
        for showHexSwatch in [true, false] {
            let swatch = try #require(rows[0].swatchColor(showHexSwatch: showHexSwatch), "setting \(showHexSwatch)")
            #expect([swatch.red, swatch.green, swatch.blue] == [255, 136, 0])
        }
        #expect(rows[0].kindDescription == "Colour")
        #expect(rows[1].swatchColor(showHexSwatch: true) != nil, "hex text follows the setting")
        #expect(rows[1].swatchColor(showHexSwatch: false) == nil, "hex text follows the setting")
    }

    /// EC-03: a file row says when its files were moved or deleted, VoiceOver included;
    /// a row whose files are there, or weren't checked, and other kinds say nothing.
    @MainActor
    @Test func testMissingFileBadge() {
        let file = Self.summary(1, kind: .file)
        let row = RowModel.rows(from: [file], hits: nil, placement: .top)[0]
        let text = RowModel.rows(from: [Self.summary(2)], hits: nil, placement: .top)[0]
        #expect(row.missingBadge(nil) == nil)
        #expect(row.missingBadge(MissingFiles(missing: 0, total: 1)) == nil)
        #expect(row.missingBadge(MissingFiles(missing: 1, total: 1)) == "Missing")
        #expect(row.missingBadge(MissingFiles(missing: 2, total: 3)) == "2 of 3 missing")
        #expect(text.missingBadge(MissingFiles(missing: 1, total: 1)) == nil)

        // The badge keeps the row one line tall.
        let gone = MissingFiles(missing: 1, total: 1)
        let view = NSHostingView(rootView: HistoryRowView(
            row: row, isSelected: false, options: RowDisplayOptions(), thumbnail: nil, missingFiles: gone
        ).frame(width: PopupLayout.minimumWidth))
        #expect(view.fittingSize.height == PopupLayout.rowHeight)
    }

    /// The row view hosted at `width`, laid out; its fitting height.
    @MainActor
    private static func renderedHeight(
        _ row: RowModel,
        width: CGFloat = 450,
        options: RowDisplayOptions = RowDisplayOptions(),
        thumbnail: NSImage? = nil
    ) -> CGFloat {
        let view = NSHostingView(rootView: HistoryRowView(
            row: row, isSelected: false, options: options, thumbnail: thumbnail
        ).frame(width: width))
        view.layoutSubtreeIfNeeded()
        return view.fittingSize.height
    }

    /// F-50 AC1: a 300-character single-line item in a 450 pt popup shows one line,
    /// cut at the end with "…": the row keeps the whole title (the preview shows all
    /// of it), and the view limits it to one line with tail truncation, so it stays
    /// one row tall although the text is far wider than the row.
    @MainActor
    @Test func testLongLineTruncatesWithEllipsis() throws {
        let long = String(String(repeating: "Lorem ipsum dolor sit amet ", count: 12).prefix(300))
        #expect(long.count == 300)
        let summary = Self.summary(1, title: TitleSanitizer.title(from: long))
        let row = try #require(RowModel.rows(from: [summary], hits: nil, placement: .top).first)
        #expect(row.title == long)
        #expect(HistoryRowView.titleLineLimit == 1)
        #expect(HistoryRowView.titleTruncation == .tail)
        let textWidth = (long as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: NSFont.systemFontSize)]).width
        #expect(textWidth > 450 * 3, "far wider than the row: it must be cut")
        #expect(Self.renderedHeight(row, width: 450) == PopupLayout.rowHeight, "one line")
    }

    /// F-50 AC2: a multi-line item's row shows only its first line, also for a custom
    /// title with a line break (the newline symbol: `SpecialSymbolsTests`).
    @MainActor
    @Test func testMultilineShowsFirstLineOnly() {
        let captured = TitleSanitizer.title(from: "first line\nsecond line\nthird line")
        #expect(captured == "first line")
        let rows = RowModel.rows(
            from: [Self.summary(1, title: captured), Self.summary(2, title: "x", customTitle: "Home\naddress")],
            hits: nil,
            placement: .top
        )
        #expect(rows.map(\.title) == ["first line", "Home"])
        #expect(Self.renderedHeight(rows[0], width: 450) == PopupLayout.rowHeight)
    }
}
