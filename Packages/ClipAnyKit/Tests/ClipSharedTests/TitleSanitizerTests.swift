import ClipShared
import Testing

struct TitleSanitizerTests {
    @Test func testFirstLineOnly() {
        #expect(TitleSanitizer.title(from: "first\nsecond\nthird") == "first")
        #expect(TitleSanitizer.title(from: "first\r\nsecond") == "first")
        #expect(TitleSanitizer.title(from: "first\u{2028}second") == "first")
        #expect(TitleSanitizer.title(from: "single") == "single")
    }

    @Test func testHundredObjectReplacementCharactersStripped() {
        let text = String(repeating: "\u{FFFC}", count: 100)
        #expect(TitleSanitizer.title(from: text).isEmpty)
        #expect(TitleSanitizer.title(from: text + "after") == "after")
        #expect(TitleSanitizer.title(from: "a" + text + "b") == "ab")
        #expect(!TitleSanitizer.title(from: "x\u{FFFC}y\u{FFFC}").contains("\u{FFFC}"))
    }

    @Test func testSkipsBlankLeadingLines() {
        #expect(TitleSanitizer.title(from: "\n  \n\u{FFFC}\n  title  \nrest") == "  title  ")
        #expect(TitleSanitizer.title(from: "\n\n").isEmpty)
        #expect(TitleSanitizer.title(from: "").isEmpty)
    }

    /// F-50 AC2: any line break in the text means lines the title doesn't show, before
    /// or after it.
    @Test func testFirstLineTellsWhetherThereAreMore() {
        for text in ["a\nb", "a\r\nb", "a\u{2028}b", "a\n", "\n\na", " \n", "\n"] {
            #expect(TitleSanitizer.firstLine(of: text).hasMoreLines, "\(text.debugDescription)")
        }
        for text in ["", "a", "a\tb", "  a  ", "\u{FFFC}a"] {
            #expect(!TitleSanitizer.firstLine(of: text).hasMoreLines, "\(text.debugDescription)")
        }
        for text in ["", "a", "a\nb", "\n\n a \nb", "\u{FFFC}\nb", String(repeating: "x", count: 2000) + "\ny"] {
            #expect(TitleSanitizer.firstLine(of: text).title == TitleSanitizer.title(from: text))
        }
    }

    @Test func testKeepsLeadingAndTrailingSpacesAndTabs() {
        #expect(TitleSanitizer.title(from: "  x \nnext") == "  x ")
        #expect(TitleSanitizer.title(from: "a\tb") == "a\tb")
    }

    @Test func testCappedAt1000Characters() {
        let long = String(repeating: "é", count: 5000)
        let title = TitleSanitizer.title(from: long)
        #expect(title.count == TitleSanitizer.maxLength)
        #expect(TitleSanitizer.maxLength == 1000)
    }
}
