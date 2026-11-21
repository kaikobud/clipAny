import ClipShared
import Testing

struct HexColorTests {
    @Test func testParsesHashRRGGBB() throws {
        let color = try #require(HexColor("#FF8800"))
        #expect(color.red == 255)
        #expect(color.green == 136)
        #expect(color.blue == 0)
        #expect(color.alpha == nil)
        #expect(color.hexString == "#FF8800")
        #expect(HexColor("#ff8800") == color)
        #expect(HexColor("  #FF8800\n") == color)
    }

    @Test func testParsesHashRRGGBBAA() throws {
        let color = try #require(HexColor("#0a0B0c80"))
        #expect(color == HexColor(red: 10, green: 11, blue: 12, alpha: 128))
        #expect(color.hexString == "#0A0B0C80")
    }

    @Test func testRejectsOtherForms() {
        for text in ["FF8800", "#F80", "#FF880", "#FF8800F", "#GG8800", "#FF8800 x", "", "#", "##FF8800", "#FF88 00"] {
            #expect(HexColor(text) == nil, "\(text) must not parse")
        }
    }

    /// F-06: the colour code of a whole text, as a copy's or a typed item's `colorHex`:
    /// with or without "#", surrounding whitespace ignored, uppercased; anything else
    /// (extra words, three digits, long text) has none.
    @Test func testCodeInText() {
        #expect(HexColor.code(in: "#ff8800") == "#FF8800")
        #expect(HexColor.code(in: "  FF8800\n") == "#FF8800")
        #expect(HexColor.code(in: "#FF880080") == "#FF880080")
        #expect(HexColor.code(in: "#F80") == nil)
        #expect(HexColor.code(in: "colour #FF8800") == nil)
        #expect(HexColor.code(in: String(repeating: " ", count: 70) + "#FF8800") == nil)
    }
}
