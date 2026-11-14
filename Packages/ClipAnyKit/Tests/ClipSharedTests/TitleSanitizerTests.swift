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
