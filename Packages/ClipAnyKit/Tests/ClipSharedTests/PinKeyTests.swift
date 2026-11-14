import ClipShared
import Foundation
import Testing

struct PinKeyTests {
    @Test func testDisallowsAVWZAndDigits() {
        for rejected in ["A", "V", "W", "Z", "a", "v", "w", "z"] {
            #expect(PinKey(rawValue: rejected) == nil, "\(rejected) must not be a pin key")
        }
        for digit in 0 ... 9 {
            #expect(PinKey(rawValue: String(digit)) == nil)
        }
        for other in ["", "AB", "⌘", " ", "`", ",", "é", "KK"] {
            #expect(PinKey(rawValue: other) == nil, "\(other) must not be a pin key")
        }
    }

    @Test func testAllowsDocumentedSymbols() throws {
        for symbol in ["[", "]", ";", "'", ".", "/", "-", "=", "\\"] {
            let key = try #require(PinKey(rawValue: symbol))
            #expect(key.rawValue == symbol)
        }
    }

    @Test func testAllowedSetIsLettersBToYMinusVWThenSymbols() {
        let letters = "BCDEFGHIJKLMNOPQRSTUXY".map(String.init)
        let symbols = ["[", "]", ";", "'", ".", "/", "-", "=", "\\"]
        #expect(PinKey.allowed.map(\.rawValue) == letters + symbols)
        #expect(PinKey.allowed.count == 31)
    }

    @Test func testLowercaseLettersNormaliseToUppercase() {
        #expect(PinKey(rawValue: "k")?.rawValue == "K")
        #expect(PinKey(rawValue: "k") == PinKey(rawValue: "K"))
    }

    @Test func testCodableRoundTripAndRejectsInvalid() throws {
        let keys = try #require(["K", ".", "\\"].map(PinKey.init(rawValue:)) as [PinKey?])
        let data = try JSONEncoder().encode(keys)
        #expect(try JSONDecoder().decode([PinKey?].self, from: data) == keys)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(PinKey.self, from: Data(#""V""#.utf8)) }
    }
}
