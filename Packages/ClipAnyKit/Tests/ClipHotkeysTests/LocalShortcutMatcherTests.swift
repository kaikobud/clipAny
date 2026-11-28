import AppKit
import Carbon.HIToolbox
import ClipShared
import KeyboardShortcuts
import Testing
@testable import ClipHotkeys

private func press(_ keyCode: Int, _ characters: String = "", _ modifiers: KeyModifiers = [], types typed: String = "") -> KeyPress {
    KeyPress(keyCode: UInt16(keyCode), charactersIgnoringModifiers: characters, modifiers: modifiers, characters: typed)
}

private func pin(_ raw: String) throws -> PinKey {
    try #require(PinKey(rawValue: raw))
}

@MainActor
struct LocalShortcutMatcherTests {
    private let matcher = LocalShortcutMatcher(bindings: .defaults)

    private func command(_ press: KeyPress, matcher: LocalShortcutMatcher? = nil, markedText: Bool = false) -> PopupCommand? {
        (matcher ?? self.matcher).command(for: press, context: MatchContext(hasMarkedText: markedText))
    }

    /// F-19 AC3: ↓ ⌃N ⌃J move down; ↑ ⌃P ⌃K move up. AppKit's Fn flag on arrows is ignored.
    @Test func testArrowAndEmacsNavigation() {
        #expect(command(press(kVK_DownArrow, "\u{F701}", .function)) == .moveDown)
        #expect(command(press(kVK_UpArrow, "\u{F700}", .function)) == .moveUp)
        #expect(command(press(kVK_ANSI_N, "n", .control)) == .moveDown)
        #expect(command(press(kVK_ANSI_J, "j", .control)) == .moveDown)
        #expect(command(press(kVK_ANSI_P, "p", .control)) == .moveUp)
        #expect(command(press(kVK_ANSI_K, "k", .control)) == .moveUp)
        // Modified arrows are left to the field (e.g. ⇧↓ text selection).
        #expect(command(press(kVK_DownArrow, "", [.shift, .function])) == nil)
    }

    @Test func testPageUpPageDown() {
        #expect(command(press(kVK_PageDown, "", .function)) == .pageDown)
        #expect(command(press(kVK_PageUp, "", .function)) == .pageUp)
    }

    /// F-20 AC1: ⌘1…⌘9 (top row and keypad, any layout: AZERTY's ⌘1 types "&").
    @Test func testCommandDigitsQuickSelect() {
        let topRow = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        for (index, keyCode) in topRow.enumerated() {
            #expect(command(press(keyCode, "\(index + 1)", .command)) == .quickSelect(index + 1, .primary))
        }
        #expect(command(press(kVK_ANSI_1, "&", .command)) == .quickSelect(1, .primary))
        #expect(command(press(kVK_ANSI_Keypad7, "7", .command)) == .quickSelect(7, .primary))
        // ⌘0 is the snippets (F-64), never a row; a bare digit is typed into the query.
        #expect(command(press(kVK_ANSI_0, "0", .command)) == .toggleSnippets)
        #expect(command(press(kVK_ANSI_2, "2")) == nil)
    }

    /// F-20 AC2: ⌥2 pastes item 2.
    @Test func testOptionDigitPaste() {
        #expect(command(press(kVK_ANSI_2, "2", .option)) == .quickSelect(2, .alternate))
        #expect(command(press(kVK_ANSI_9, "9", .option)) == .quickSelect(9, .alternate))
    }

    @Test func testOptionShiftDigitPlain() {
        #expect(command(press(kVK_ANSI_3, "#", [.option, .shift])) == .quickSelect(3, .plain))
        #expect(command(press(kVK_ANSI_3, "3", [.command, .shift])) == nil)
    }

    /// ↩ / ⌥↩ / ⌥⇧↩ (and keypad Enter) select with the three gestures.
    @Test func testReturnVariants() {
        #expect(command(press(kVK_Return, "\r")) == .select(.primary))
        #expect(command(press(kVK_Return, "\r", .option)) == .select(.alternate))
        #expect(command(press(kVK_Return, "\r", [.option, .shift])) == .select(.plain))
        #expect(command(press(kVK_ANSI_KeypadEnter, "\u{3}", .function)) == .select(.primary))
        #expect(command(press(kVK_Return, "\r", .command)) == nil)
    }

    @Test func testDefaultDeleteIsOptionBackspace() {
        #expect(command(press(kVK_Delete, "\u{7F}", .option)) == .deleteSelected)
        #expect(command(press(kVK_Delete, "\u{7F}")) == nil)
    }

    /// F-25 AC2: rebound to ⌘⌫, ⌘⌫ deletes (instead of clearing the query) and ⌥⌫ no longer does.
    @Test func testReboundDeleteCommandBackspace() {
        var bindings = LocalBindings.defaults
        bindings.delete = LocalShortcut(KeyboardShortcuts.Shortcut(.delete, modifiers: [.command]))
        let rebound = LocalShortcutMatcher(bindings: bindings)

        #expect(command(press(kVK_Delete, "\u{7F}", .command), matcher: rebound) == .deleteSelected)
        #expect(command(press(kVK_Delete, "\u{7F}", .option), matcher: rebound) == nil)
        // With the default binding, ⌘⌫ clears the query (F-17).
        #expect(command(press(kVK_Delete, "\u{7F}", .command)) == .clearQuery)
    }

    /// F-26: ⌥P toggles the pin; a rebound shortcut replaces it.
    @Test func testOptionPTogglesPin() {
        #expect(command(press(kVK_ANSI_P, "p", .option)) == .togglePinSelected)
        #expect(command(press(kVK_Space, " ", .control)) == .togglePreview)
        var bindings = LocalBindings.defaults
        bindings.togglePin = LocalShortcut(keyCode: UInt16(kVK_ANSI_L), modifiers: [.command, .shift])
        let rebound = LocalShortcutMatcher(bindings: bindings)
        #expect(command(press(kVK_ANSI_L, "l", [.command, .shift]), matcher: rebound) == .togglePinSelected)
        #expect(command(press(kVK_ANSI_P, "p", .option), matcher: rebound) == nil)
    }

    /// F-67: ⌥L protects; a rebound shortcut replaces it, and a pin shortcut recorded as
    /// ⌥L wins over the default.
    /// F-64 AC2: ⌘0 (top row or keypad, any layout's character) toggles the snippets;
    /// 0 with other modifiers, or alone, is left to the search field.
    @Test func testCommandZeroTogglesSnippets() {
        #expect(command(press(kVK_ANSI_0, "0", .command)) == .toggleSnippets)
        #expect(command(press(kVK_ANSI_0, "à", .command)) == .toggleSnippets, "French layout")
        #expect(command(press(kVK_ANSI_Keypad0, "0", .command)) == .toggleSnippets)
        #expect(command(press(kVK_ANSI_0, "0", .option)) == nil)
        #expect(command(press(kVK_ANSI_0, "0", [.command, .shift])) == nil)
        #expect(command(press(kVK_ANSI_0, "0")) == nil)
    }

    @Test func testOptionLTogglesProtect() {
        #expect(command(press(kVK_ANSI_L, "l", .option)) == .toggleProtectSelected)
        #expect(command(press(kVK_ANSI_L, "l", .option, types: "¬")) == .toggleProtectSelected, "US keyboard")
        #expect(command(press(kVK_ANSI_L, "L", [.option, .capsLock], types: "¬")) == .toggleProtectSelected)
        #expect(command(press(kVK_ANSI_L, "l")) == nil)
        var bindings = LocalBindings.defaults
        bindings.toggleProtect = LocalShortcut(keyCode: UInt16(kVK_ANSI_K), modifiers: [.command, .shift])
        let rebound = LocalShortcutMatcher(bindings: bindings)
        #expect(command(press(kVK_ANSI_K, "k", [.command, .shift]), matcher: rebound) == .toggleProtectSelected)
        #expect(command(press(kVK_ANSI_L, "l", .option), matcher: rebound) == nil)
        bindings = .defaults
        bindings.togglePin = bindings.toggleProtect
        #expect(command(press(kVK_ANSI_L, "l", .option), matcher: LocalShortcutMatcher(bindings: bindings)) == .togglePinSelected)
    }

    /// The default ⌥L gives way where it types text ("@" on a German keyboard, "ł" on a
    /// Polish one), so that it can be searched for; a recorded ⌥L doesn't.
    @Test func testDefaultProtectGivesWayToText() {
        for typed in ["@", "ł", "|"] {
            #expect(command(press(kVK_ANSI_L, "l", .option, types: typed)) == nil, "\(typed) goes to the search field")
        }
        for symbol in ["¬", "ﬁ", "∆", "ˆ", "\u{A0}", ""] {
            #expect(command(press(kVK_ANSI_L, "l", .option, types: symbol)) == .toggleProtectSelected, "\(symbol) is no text")
        }
        let registry = FakeHotkeyRegistry()
        #expect(LocalBindings.current(registry: registry, pinKeys: []).protectYieldsToText)
        registry.recorderStores(KeyboardShortcuts.Shortcut(.l, modifiers: [.option]), for: .protectItem)
        let recorded = LocalBindings.current(registry: registry, pinKeys: [])
        #expect(!recorded.protectYieldsToText)
        #expect(command(press(kVK_ANSI_L, "l", .option, types: "@"), matcher: LocalShortcutMatcher(bindings: recorded))
            == .toggleProtectSelected)
    }

    /// EC-23: Caps Lock changes what ⌥L types ("Ò" on a US keyboard), but not whether it is
    /// the shortcut: the key press carries what it types without Caps Lock.
    @Test func testKeyPressIgnoresCapsLockInWhatItTypes() throws {
        func event(_ flags: NSEvent.ModifierFlags, _ characters: String) throws -> NSEvent {
            try #require(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                characters: characters, charactersIgnoringModifiers: "l", isARepeat: false, keyCode: UInt16(kVK_ANSI_L)
            ))
        }
        #expect(try KeyPress(event: event(.option, "¬"))?.characters == "¬")
        let capsLocked = try event([.option, .capsLock], "Ò")
        let press = try #require(KeyPress(event: capsLocked))
        #expect(press.characters == capsLocked.characters(byApplyingModifiers: .option) ?? "")
        #expect(press.modifiers.contains(.capsLock))
    }

    /// F-33.
    @Test func testCommandCommaOpensSettings() {
        #expect(command(press(kVK_ANSI_Comma, ",", .command)) == .openSettings)
        #expect(command(press(kVK_ANSI_Comma, ",")) == nil)
    }

    /// F-34: plain Esc only.
    @Test func testEscape() {
        #expect(command(press(kVK_Escape, "\u{1B}")) == .escape)
        #expect(command(press(kVK_Escape, "\u{1B}", .command)) == nil)
    }

    /// F-43: ⌥⌘⌫ clears unpinned items, ⇧⌥⌘⌫ clears everything.
    @Test func testClearChords() {
        #expect(command(press(kVK_Delete, "\u{7F}", [.command, .option])) == .clear(.unpinned))
        #expect(command(press(kVK_Delete, "\u{7F}", [.command, .option, .shift])) == .clear(.all))
    }

    /// F-17: ⌃W, ⌃H, ⌃U edit the query.
    @Test func testFieldEditingChords() {
        #expect(command(press(kVK_ANSI_W, "w", .control)) == .deleteWordBackward)
        #expect(command(press(kVK_ANSI_H, "h", .control)) == .deleteCharBackward)
        #expect(command(press(kVK_ANSI_U, "u", .control)) == .clearQuery)
        // ⌘V pastes into the field (F-17); only with exactly ⌘.
        #expect(command(press(kVK_ANSI_V, "v", .command)) == .pasteIntoField)
        #expect(command(press(kVK_ANSI_V, "V", [.command, .capsLock])) == .pasteIntoField)
        #expect(command(press(kVK_ANSI_V, "v", [.command, .shift])) == nil)
        #expect(command(press(kVK_ANSI_V, "v")) == nil)
    }

    /// F-68 (T-100): ⌘S is "save image" unless a pin uses S, which keeps ⌘S (F-28); the
    /// popup decides whether the preview shows an image. ⇧⌘S and a bare S go to the field.
    @Test func testCommandSIsSaveImageUnlessAPinUsesS() throws {
        #expect(command(press(kVK_ANSI_S, "s", .command)) == .saveImage)
        #expect(command(press(kVK_ANSI_S, "S", [.command, .capsLock])) == .saveImage)
        #expect(command(press(kVK_ANSI_S, "s", [.command, .shift])) == nil)
        #expect(command(press(kVK_ANSI_S, "s")) == nil)
        let keyS = try pin("S")
        let withPinOnS = LocalShortcutMatcher(bindings: LocalBindings(
            delete: LocalBindings.defaults.delete,
            togglePin: LocalBindings.defaults.togglePin,
            togglePreview: LocalBindings.defaults.togglePreview,
            pinKeys: [keyS]
        ))
        #expect(command(press(kVK_ANSI_S, "s", .command), matcher: withPinOnS) == .pin(keyS))
    }

    /// EC-23: Caps Lock changes nothing, for the customisable keys and pin keys alike.
    @Test func testCapsLockIgnored() throws {
        let withPins = try LocalShortcutMatcher(bindings: LocalBindings(
            delete: LocalBindings.defaults.delete,
            togglePin: LocalBindings.defaults.togglePin,
            togglePreview: LocalBindings.defaults.togglePreview,
            pinKeys: [pin("K")]
        ))
        #expect(command(press(kVK_ANSI_P, "P", [.option, .capsLock])) == .togglePinSelected)
        #expect(command(press(kVK_Delete, "\u{7F}", [.option, .capsLock])) == .deleteSelected)
        #expect(try command(press(kVK_ANSI_K, "K", [.command, .capsLock]), matcher: withPins) == .pin(pin("K")))
        #expect(command(press(kVK_ANSI_N, "N", [.control, .capsLock])) == .moveDown)
        #expect(command(press(kVK_Return, "\r", [.option, .capsLock])) == .select(.alternate))
        #expect(command(press(kVK_ANSI_2, "2", [.command, .capsLock])) == .quickSelect(2, .primary))
    }

    /// EC-21: while composing, ↩ confirms the conversion and the arrows move in the
    /// candidate list. The IME gets every key.
    @Test func testMarkedTextBypassesReturnAndArrows() {
        let keys = [
            press(kVK_Return, "\r"), press(kVK_DownArrow, "", .function), press(kVK_UpArrow, "", .function),
            press(kVK_Escape, "\u{1B}"), press(kVK_ANSI_1, "1", .command), press(kVK_ANSI_N, "n", .control),
        ]
        for key in keys {
            #expect(command(key, markedText: true) == nil)
            #expect(command(key, markedText: false) != nil)
        }
    }

    // MARK: F-28 pin keys (matcher side; the pin key UI is T-057)

    @Test func testCommandKTriggersPinK() throws {
        let matcher = try LocalShortcutMatcher(bindings: LocalBindings(
            delete: nil,
            togglePin: nil,
            togglePreview: nil,
            pinKeys: [pin("K")]
        ))
        #expect(try command(press(kVK_ANSI_K, "k", .command), matcher: matcher) == .pin(pin("K")))
        // Only exactly ⌘: ⇧⌘K and ⌥⌘K are not pin chords (F-09 AC3).
        #expect(command(press(kVK_ANSI_K, "K", [.command, .shift]), matcher: matcher) == nil)
        #expect(command(press(kVK_ANSI_K, "k", [.command, .option]), matcher: matcher) == nil)
    }

    /// F-28 AC5: a bare "k" is typed into the query, never a pin.
    @Test func testPlainKGoesToQuery() throws {
        let matcher = try LocalShortcutMatcher(bindings: LocalBindings(
            delete: nil,
            togglePin: nil,
            togglePreview: nil,
            pinKeys: [pin("K")]
        ))
        #expect(command(press(kVK_ANSI_K, "k"), matcher: matcher) == nil)
        #expect(command(press(kVK_ANSI_K, "K", .shift), matcher: matcher) == nil)
    }

    /// F-28 AC3.
    @Test func testCommandPeriodTriggersPin() throws {
        let matcher = try LocalShortcutMatcher(bindings: LocalBindings(
            delete: nil,
            togglePin: nil,
            togglePreview: nil,
            pinKeys: [pin(".")]
        ))
        #expect(try command(press(kVK_ANSI_Period, ".", .command), matcher: matcher) == .pin(pin(".")))
    }

    /// F-28 AC4: no pin has K, so ⌘K does nothing.
    @Test func testNoneKeyNotTriggered() {
        #expect(command(press(kVK_ANSI_K, "k", .command)) == nil)
    }

    /// Non-Latin layouts: the key's ANSI letter is used (⌃N on a Cyrillic layout types "т").
    @Test func testNonLatinLayoutUsesANSILetter() throws {
        #expect(command(press(kVK_ANSI_N, "т", .control)) == .moveDown)
        let matcher = try LocalShortcutMatcher(bindings: LocalBindings(
            delete: nil,
            togglePin: nil,
            togglePreview: nil,
            pinKeys: [pin("K")]
        ))
        #expect(try command(press(kVK_ANSI_K, "л", .command), matcher: matcher) == .pin(pin("K")))
    }

    /// The recorded shortcuts come from the registry, each falling back to its default.
    @Test func testBindingsFromRegistryFallBackToDefaults() {
        let registry = FakeHotkeyRegistry()
        registry.setShortcut(KeyboardShortcuts.Shortcut(.delete, modifiers: [.command]), for: .deleteItem)

        let bindings = LocalBindings.current(registry: registry, pinKeys: [])

        #expect(bindings.delete == LocalShortcut(keyCode: UInt16(kVK_Delete), modifiers: .command))
        #expect(bindings.togglePin == LocalBindings.defaults.togglePin)
        #expect(bindings.togglePreview == LocalShortcut(keyCode: UInt16(kVK_Space), modifiers: .control))
    }

    @Test func testModifiersFromEventFlags() {
        let flags: NSEvent.ModifierFlags = [.command, .option, .shift, .control, .capsLock, .function, .numericPad]
        #expect(KeyModifiers(flags) == [.command, .option, .shift, .control, .capsLock, .function])
        #expect(KeyModifiers(flags).significant == [.command, .option, .shift, .control])
    }
}
