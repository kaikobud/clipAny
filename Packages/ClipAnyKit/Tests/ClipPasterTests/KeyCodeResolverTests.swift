import ClipShared
import Foundation
import Testing
@testable import ClipPaster

/// EC-22 with real, installed system layouts (always present on macOS).
@MainActor
struct KeyCodeResolverTests {
    private static let ansiV: UInt16 = 9
    /// The QWERTY "." key, which types "v" on plain Dvorak.
    private static let ansiPeriod: UInt16 = 47

    private func resolver(_ inputSourceID: String) throws -> KeyCodeResolver {
        let layout = try #require(KeyboardLayout.installed(inputSourceID: inputSourceID), "layout \(inputSourceID) not installed")
        return KeyCodeResolver { layout }
    }

    @Test func testQWERTYReturnsANSIV() throws {
        #expect(try resolver("com.apple.keylayout.US").keyCodeTypingV() == Self.ansiV)
    }

    /// Dvorak – QWERTY ⌘ switches to QWERTY while ⌘ is held, so ⌘V is the ANSI V key.
    @Test func testDvorakQwertyCommandUsesQwertyV() throws {
        #expect(try resolver("com.apple.keylayout.DVORAK-QWERTYCMD").keyCodeTypingV() == Self.ansiV)
    }

    @Test func testAZERTYFindsV() throws {
        let layout = try #require(KeyboardLayout.installed(inputSourceID: "com.apple.keylayout.French"))
        let keyCode = KeyCodeResolver { layout }.keyCodeTypingV()
        #expect(layout.characters(forKeyCode: keyCode, carbonModifiers: KeyboardLayout.CarbonModifier.command) == "v")
        #expect(keyCode == Self.ansiV)
    }

    /// Control: on plain Dvorak "v" is elsewhere, so the search really runs.
    @Test func testPlainDvorakFindsTheMovedKey() throws {
        #expect(try resolver("com.apple.keylayout.Dvorak").keyCodeTypingV() == Self.ansiPeriod)
    }

    @Test func testMissingLayoutFallsBackToANSIV() {
        #expect(KeyCodeResolver { nil }.keyCodeTypingV() == Self.ansiV)
    }

    @Test func testInvalidLayoutDataFallsBackToANSIV() {
        let layout = KeyboardLayout(data: Data([0, 1, 2]), keyboardType: 0)
        #expect(KeyCodeResolver { layout }.keyCodeTypingV() == Self.ansiV)
    }

    @Test func testCurrentLayoutResolvesAKeyCode() {
        #expect(KeyCodeResolver().keyCodeTypingV() < 128)
    }
}
