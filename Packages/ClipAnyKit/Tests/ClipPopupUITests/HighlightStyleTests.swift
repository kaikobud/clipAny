import ClipSettings
import Foundation
import SwiftUI
import Testing
@testable import ClipPopupUI

/// F-16: the matched characters of a row title in the chosen style.
struct HighlightStyleTests {
    /// The highlighted text and each run's attributes, as plain values.
    private struct Run: Equatable {
        let text: String
        let font: Font?
        let underline: Text.LineStyle?
        let background: Color?
        let foreground: Color?
    }

    private func runs(_ title: String, _ ranges: [Range<Int>], _ style: HighlightStyle) -> [Run] {
        let attributed = HighlightRenderer.attributedTitle(title, highlights: ranges, style: style)
        #expect(String(attributed.characters) == title, "the text itself never changes")
        return attributed.runs.map { run in
            Run(
                text: String(attributed[run.range].characters),
                font: run.font,
                underline: run.underlineStyle,
                background: run.backgroundColor,
                foreground: run.foregroundColor
            )
        }
    }

    @Test func testBoldAppliesOnlyToMatchedRange() {
        // F-16 AC1: query "wor" in "hello world": "wor" bold, the rest regular.
        let result = runs("hello world", [6 ..< 9], .bold)

        #expect(result == [
            Run(text: "hello ", font: nil, underline: nil, background: nil, foreground: nil),
            Run(text: "wor", font: .body.bold(), underline: nil, background: nil, foreground: nil),
            Run(text: "ld", font: nil, underline: nil, background: nil, foreground: nil),
        ])
        #expect(HighlightStyle.allCases.count == 4)
        #expect(SettingsDefaults.highlightStyle == .bold)
    }

    @Test func testColourUsesYellowBackground() {
        // F-16 AC2: a yellow background, with black text for contrast in dark mode
        // and on a selected row.
        let result = runs("hello world", [6 ..< 9], .colour)

        #expect(result[1] == Run(text: "wor", font: nil, underline: nil, background: .yellow, foreground: .black))
        #expect(result[0].background == nil && result[2].background == nil)
        #expect(result[0].foreground == nil, "the rest keeps the row's own colour")
    }

    @Test func testItalicAndUnderline() {
        let italic = runs("hello world", [0 ..< 1, 2 ..< 3], .italic)
        #expect(italic.map(\.text) == ["h", "e", "l", "lo world"])
        #expect(italic.map(\.font) == [.body.italic(), nil, .body.italic(), nil])

        let underline = runs("hello world", [0 ..< 5], .underline)
        #expect(underline == [
            Run(text: "hello", font: nil, underline: .single, background: nil, foreground: nil),
            Run(text: " world", font: nil, underline: nil, background: nil, foreground: nil),
        ])
    }

    @Test func testRangesClampedToTitle() {
        // Past the end, overlapping, unsorted, empty and negative ranges never trap.
        let result = runs("hello", [3 ..< 50, -4 ..< 1, 2 ..< 2, 1 ..< 4, 90 ..< 99], .bold)
        #expect(result.map(\.text) == ["hello"])
        #expect(result.map(\.font) == [.body.bold()])

        // No ranges, or an empty title: plain text.
        #expect(runs("hello", [], .bold).map(\.font) == [nil])
        #expect(runs("", [0 ..< 3], .bold).isEmpty)

        // UTF-16 offsets: the emoji is two code units; a range splitting it widens
        // to the whole scalar.
        #expect(runs("👍 hi", [3 ..< 5], .bold).map(\.text) == ["👍 ", "hi"])
        #expect(runs("a👍b", [2 ..< 3], .bold).map(\.text) == ["a", "👍", "b"])
        #expect(runs("a👍b", [2 ..< 3], .bold).map(\.font) == [nil, .body.bold(), nil])
    }
}
