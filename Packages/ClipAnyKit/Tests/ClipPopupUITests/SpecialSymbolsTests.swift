import ClipHistory
import ClipMonitor
import ClipSettings
import ClipShared
import ClipTestSupport
import Foundation
import os
import SwiftUI
import Testing
@testable import ClipPopupUI

/// "Show special symbols" (F-52): applied when rows are drawn, never to stored content.
@Suite(.timeLimit(.minutes(1)))
struct SpecialSymbolsTests {
    private static func row(_ title: String, customTitle: String? = nil, highlights: [Range<Int>] = []) -> RowModel {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let summary = ClipSummary(
            id: ItemID(1), kind: .text, title: title, customTitle: customTitle,
            firstCopiedAt: date, lastCopiedAt: date, byteSize: Int64(title.utf8.count)
        )
        return RowModel(summary: summary, titleHighlights: highlights, position: 1)
    }

    /// F-52 AC1: "a\tb" shows a tab symbol between a and b; "  x " shows visible markers
    /// for the two leading spaces and the trailing one. Inner spaces stay spaces.
    @Test func testTabAndEdgeSpacesVisible() {
        #expect(Self.row("a\tb").displayTitle(showSpecialSymbols: true) == "a\u{21E5}b")
        #expect(Self.row("  x ").displayTitle(showSpecialSymbols: true) == "\u{2423}\u{2423}x\u{2423}")
        #expect(Self.row("a b").displayTitle(showSpecialSymbols: true) == "a b", "inner spaces are not edge spaces")
        #expect(Self.row(" a\tb c ").displayTitle(showSpecialSymbols: true) == "\u{2423}a\u{21E5}b c\u{2423}")
        // Spaces beside a leading or trailing tab are at the edge too.
        #expect(SpecialSymbols.map("\t x \t") == "\u{21E5}\u{2423}x\u{2423}\u{21E5}")
        // A no-break space at an edge, a carriage return and a line feed anywhere.
        #expect(SpecialSymbols.map("\u{00A0}x\r\ny") == "\u{2423}x\u{240D}\u{23CE}y")
        // Only blanks: every one is an edge space.
        #expect(SpecialSymbols.map("   ") == "\u{2423}\u{2423}\u{2423}")
        // Off: the title as stored.
        #expect(Self.row("  x\t ").displayTitle(showSpecialSymbols: false) == "  x\t ")
        // Every mapping is one UTF-16 unit for one, so offsets stay valid.
        for text in ["a\tb", "  x ", "\u{00A0}x\r\ny", "😀 \t", " é\u{301}\t"] {
            #expect(SpecialSymbols.map(text).utf16.count == text.utf16.count, "\(text)")
        }
        // A custom title with a line break shows its first line plus a newline symbol
        // (F-50 AC2), only with the option on.
        let custom = Self.row("x", customTitle: "Home\naddress")
        #expect(custom.hasMoreLines)
        #expect(custom.displayTitle(showSpecialSymbols: true) == "Home\u{23CE}")
        #expect(custom.displayTitle(showSpecialSymbols: false) == "Home")
        #expect(!Self.row("single line").hasMoreLines)
    }

    /// F-50 AC2 for a copied item: "Dear all,\nsee below" copied through the real builder
    /// into a real store shows its first line plus a newline symbol, only with the option
    /// on. A custom title replaces the captured text, so its own line breaks count then.
    @Test func testCopiedMultiLineItemGetsNewlineSymbol() async throws {
        func copiedRow(_ text: String, customTitle: String? = nil) async throws -> RowModel {
            let store = try HistoryStore.inMemory()
            let snapshot = PasteboardSnapshot(
                changeCount: 1,
                items: [[TypedData(type: PasteboardType.plainText, data: Data(text.utf8))]],
                types: [PasteboardType.plainText]
            )
            let clip = try #require(try ClipBuilder().build(snapshot, source: nil, now: Date(timeIntervalSince1970: 1_800_000_000)))
            let id = try await store.record(clip, policy: RetentionPolicy(historyLimit: 10, sort: .lastCopied)).id
            if let customTitle {
                try await store.setCustomTitle(customTitle, for: id)
            }
            return try await RowModel(summary: #require(store.summaries(sort: .lastCopied).first), position: 1)
        }
        let row = try await copiedRow("Dear all,\nsee below")
        #expect(row.title == "Dear all,")
        #expect(row.displayTitle(showSpecialSymbols: true) == "Dear all,\u{23CE}")
        #expect(row.displayTitle(showSpecialSymbols: false) == "Dear all,")
        #expect(try await copiedRow("one line").displayTitle(showSpecialSymbols: true) == "one line")
        #expect(try await copiedRow("Dear all,\nsee below", customTitle: "Mail").displayTitle(showSpecialSymbols: true) == "Mail")
    }

    /// F-52 AC2: the setting changes how existing items are drawn, not what is stored.
    /// Items already in the history show the symbols as soon as it is on, through the
    /// options the open popup reads from Settings, and the stored titles never change.
    @Test @MainActor func testToggleAppliesToExistingItems() async {
        let harness = await Harness([FakeHistory.text(1, "a\tb"), FakeHistory.text(2, "  x ")])
        #expect(!harness.settings.showSpecialSymbols, "off by default")
        var options = RowDisplayOptions(settings: harness.settings)
        #expect(harness.viewModel.rows.map { $0.displayTitle(showSpecialSymbols: options.showSpecialSymbols) } == ["a\tb", "  x "])

        let changed = ObservationFlag()
        withObservationTracking {
            _ = RowDisplayOptions(settings: harness.settings)
        } onChange: {
            changed.set()
        }
        harness.settings.showSpecialSymbols = true
        #expect(changed.value, "the popup's root view, which reads the options, is redrawn")

        options = RowDisplayOptions(settings: harness.settings)
        #expect(harness.viewModel.rows.map { $0.displayTitle(showSpecialSymbols: options.showSpecialSymbols) } == [
            "a\u{21E5}b", "\u{2423}\u{2423}x\u{2423}",
        ])
        // Stored content is untouched: the store's own titles and search documents.
        #expect(await harness.history.summaries(sort: .lastCopied).map(\.title) == ["a\tb", "  x "])
        #expect(await harness.history.searchDocuments().map(\.title) == ["a\tb", "  x "])
        #expect(harness.viewModel.rows.map(\.title) == ["a\tb", "  x "])

        harness.settings.showSpecialSymbols = false
        options = RowDisplayOptions(settings: harness.settings)
        #expect(harness.viewModel.rows.map { $0.displayTitle(showSpecialSymbols: options.showSpecialSymbols) } == ["a\tb", "  x "])
    }

    /// Search highlights stay on the same characters after the mapping: the matched
    /// text is the same in the stored and the drawn title, including a match on a tab
    /// or an edge space (which then highlights its symbol).
    @Test @MainActor func testHighlightsSurviveSymbolMapping() async throws {
        // A real search: "foo" in "\t  foo bar " via the exact engine.
        let harness = await Harness([FakeHistory.text(1, "\t  foo bar "), FakeHistory.text(2, "other")])
        await harness.type("foo")
        let row = try #require(harness.viewModel.rows.first)
        #expect(row.titleHighlights == [3 ..< 6])
        let drawn = row.displayTitle(showSpecialSymbols: true)
        #expect(drawn == "\u{21E5}\u{2423}\u{2423}foo bar\u{2423}")
        #expect(Self.highlighted(drawn, row.titleHighlights) == ["foo"])
        #expect(Self.highlighted(row.title, row.titleHighlights) == ["foo"])

        // The rendered attributed string bolds exactly "foo".
        let attributed = HighlightRenderer.attributedTitle(drawn, highlights: row.titleHighlights, style: .bold)
        let bold = attributed.runs.filter { $0.font != nil }.map { String(attributed[$0.range].characters) }
        #expect(bold == ["foo"])

        // Matches on a tab, text and an edge space after an emoji (two UTF-16 units)
        // keep their place.
        let title = "😀\tab  "
        let ranges = [2 ..< 3, 4 ..< 5, 6 ..< 7]
        let mapped = SpecialSymbols.map(title)
        #expect(mapped == "😀\u{21E5}ab\u{2423}\u{2423}")
        #expect(Self.highlighted(mapped, ranges) == ["\u{21E5}", "b", "\u{2423}"])
        #expect(Self.highlighted(title, ranges) == ["\t", "b", " "])
        let underlined = HighlightRenderer.attributedTitle(mapped, highlights: [2 ..< 3], style: .underline)
        let marked = underlined.runs.filter { $0.underlineStyle != nil }.map { String(underlined[$0.range].characters) }
        #expect(marked == ["\u{21E5}"])
    }

    /// The substrings of `text` at the UTF-16 `ranges`, as the renderer finds them.
    private static func highlighted(_ text: String, _ ranges: [Range<Int>]) -> [String] {
        HighlightRenderer.scalarRanges(in: text, ranges).map { String(text[$0]) }
    }
}

/// Set once by an observation's `onChange`, which runs on the mutating thread.
final class ObservationFlag: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: false)

    func set() {
        state.withLock { $0 = true }
    }

    var value: Bool {
        state.withLock { $0 }
    }
}
