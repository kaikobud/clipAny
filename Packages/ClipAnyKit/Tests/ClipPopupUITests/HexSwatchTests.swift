import AppKit
import ClipHistory
import ClipMonitor
import ClipSettings
import ClipShared
import ClipTestSupport
import Foundation
import SwiftUI
import Testing
@testable import ClipPopupUI

/// The HEX colour swatch (F-06 AC1, AC2), from a real capture of "#FF8800".
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct HexSwatchTests {
    /// "#FF8800" copied through the real builder and stored in a real store: its row.
    private static func capturedHexRow() async throws -> RowModel {
        let store = try HistoryStore.inMemory()
        let snapshot = PasteboardSnapshot(
            changeCount: 1,
            items: [[TypedData(type: PasteboardType.plainText, data: Data("#FF8800".utf8))]],
            types: [PasteboardType.plainText]
        )
        let clip = try #require(try ClipBuilder().build(snapshot, source: nil, now: Date(timeIntervalSince1970: 1_800_000_000)))
        try await store.record(clip, policy: RetentionPolicy(historyLimit: 10, sort: .lastCopied))
        let summaries = try await store.summaries(sort: .lastCopied)
        return try #require(RowModel.rows(from: summaries, hits: nil, placement: .top).first)
    }

    /// F-06 AC1: with "HEX swatch" on (the default), copying "#FF8800" gives a row
    /// whose swatch is filled with RGB(255,136,0), next to the text, labelled for
    /// VoiceOver.
    @Test func testSwatchShownForHexWhenOn() async throws {
        #expect(SettingsDefaults.showHexSwatch, "on by default")
        let row = try await Self.capturedHexRow()
        #expect(row.title == "#FF8800", "the text stays")
        let swatch = try #require(row.swatchColor(showHexSwatch: true))
        #expect([swatch.red, swatch.green, swatch.blue] == [255, 136, 0])
        #expect(RowModel.swatchAccessibilityLabel(swatch) == "Colour #FF8800")

        // The swatch view's fill is exactly that sRGB colour.
        let fill = try #require(NSColor(ColorSwatchView.fill(for: swatch)).usingColorSpace(.sRGB))
        #expect(abs(fill.redComponent - 1) < 0.001)
        #expect(abs(fill.greenComponent - 136.0 / 255) < 0.001)
        #expect(abs(fill.blueComponent - 0) < 0.001)
        #expect(abs(fill.alphaComponent - 1) < 0.001)

        // Drawn next to the title: the row with the swatch is wider by about the
        // swatch and its spacing, and no taller (one line).
        let options = RowDisplayOptions(showHexSwatch: true)
        let withSwatch = Self.fittingSize(row, options)
        let without = Self.fittingSize(row, RowDisplayOptions(showHexSwatch: false))
        #expect(withSwatch.width > without.width + 10)
        #expect(withSwatch.height == PopupLayout.rowHeight)

        // An item without a colour code never gets one.
        let plain = RowModel(
            summary: ClipSummary(
                id: ItemID(9), kind: .text, title: "colour FF8800", firstCopiedAt: .now, lastCopiedAt: .now, byteSize: 13
            ),
            position: 1
        )
        #expect(plain.swatchColor(showHexSwatch: true) == nil)
    }

    /// F-06 AC2: with "HEX swatch" off, the same item shows no swatch.
    @Test func testNoSwatchWhenOff() async throws {
        let row = try await Self.capturedHexRow()
        #expect(row.summary.colorHex == "#FF8800", "the colour is still stored")
        #expect(row.swatchColor(showHexSwatch: false) == nil)

        // Off through Settings, as the popup reads it.
        let suiteName = "test-\(UUID().uuidString)"
        defer { UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName) }
        let settings = SettingsStore(defaults: UserDefaults(suiteName: suiteName) ?? UserDefaults())
        #expect(row.swatchColor(showHexSwatch: RowDisplayOptions(settings: settings).showHexSwatch) != nil)
        settings.showHexSwatch = false
        #expect(row.swatchColor(showHexSwatch: RowDisplayOptions(settings: settings).showHexSwatch) == nil)
    }

    private static func fittingSize(_ row: RowModel, _ options: RowDisplayOptions) -> CGSize {
        let view = NSHostingView(rootView: HistoryRowView(row: row, isSelected: false, options: options, thumbnail: nil).fixedSize())
        view.layoutSubtreeIfNeeded()
        return view.fittingSize
    }
}
