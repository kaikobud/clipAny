import Carbon.HIToolbox
import ClipShared

/// What the matcher needs to know about the popup's state.
public struct MatchContext: Sendable, Equatable {
    /// The search field's editor has uncommitted IME text (EC-21).
    public var hasMarkedText: Bool
    public var isPreviewOpen: Bool

    public init(hasMarkedText: Bool = false, isPreviewOpen: Bool = false) {
        self.hasMarkedText = hasMarkedText
        self.isPreviewOpen = isPreviewOpen
    }
}

/// Maps a key press in the popup to a `PopupCommand` (ADR-0007 §2). Pure.
///
/// - While the field has marked text the IME owns every key, so ↩ confirms the
///   conversion instead of selecting (EC-21).
/// - Caps Lock and Fn never matter (EC-23).
/// - Order: the customisable bindings (delete, pin, preview, protect), then the fixed keys,
///   then ⌘ + pin key, then ⌘S "save image" (F-68). So a delete rebound to ⌘⌫ wins over
///   "clear query", and a pin on S keeps ⌘S.
/// - Special keys match by key code; letters by the character the layout types
///   (the ANSI letter of the key when that character isn't Latin).
/// - Anything else returns `nil` and goes to the search field: a bare letter is
///   always typed into the query, never a pin (F-28 AC5).
public struct LocalShortcutMatcher: Sendable {
    public let bindings: LocalBindings

    public init(bindings: LocalBindings) {
        self.bindings = bindings
    }

    public func command(for press: KeyPress, context: MatchContext) -> PopupCommand? {
        guard !context.hasMarkedText else { return nil }
        return customCommand(for: press) ?? fixedCommand(for: press) ?? pinCommand(for: press) ?? saveImageCommand(for: press)
    }

    private func customCommand(for press: KeyPress) -> PopupCommand? {
        if bindings.delete?.matches(press) == true {
            return .deleteSelected
        }
        if bindings.togglePin?.matches(press) == true {
            return .togglePinSelected
        }
        if bindings.togglePreview?.matches(press) == true {
            return .togglePreview
        }
        if bindings.toggleProtect?.matches(press) == true, !(bindings.protectYieldsToText && press.typesText) {
            return .toggleProtectSelected
        }
        return nil
    }

    private func fixedCommand(for press: KeyPress) -> PopupCommand? {
        let modifiers = press.modifiers.significant
        if let command = specialKeyCommand(keyCode: Int(press.keyCode), modifiers: modifiers) {
            return command
        }
        if modifiers == .command, Self.zeroKeys.contains(Int(press.keyCode)) {
            return .toggleSnippets
        }
        if let digit = Self.digits[Int(press.keyCode)], let gesture = Self.quickSelectGesture(modifiers) {
            return .quickSelect(digit, gesture)
        }
        let letter = Self.latinCharacter(of: press)
        switch modifiers {
        case .control:
            return Self.controlChords[letter]
        case .command where letter == ",":
            return .openSettings
        case .command where letter == "v":
            return .pasteIntoField
        default:
            return nil
        }
    }

    private func specialKeyCommand(keyCode: Int, modifiers: KeyModifiers) -> PopupCommand? {
        Self.specialKeys[LocalShortcut(keyCode: UInt16(clamping: keyCode), modifiers: modifiers)]
    }

    /// ⌘ + key, with exactly ⌘ held (so ⇧⌘C never triggers pin "C", F-09 AC3).
    private func pinCommand(for press: KeyPress) -> PopupCommand? {
        guard press.modifiers.significant == .command,
              let key = PinKey(rawValue: Self.latinCharacter(of: press)),
              bindings.pinKeys.contains(key)
        else { return nil }
        return .pin(key)
    }

    /// ⌘S with exactly ⌘ held: save the image the preview shows (F-68). The popup
    /// ignores it unless the preview is open on an image item.
    private func saveImageCommand(for press: KeyPress) -> PopupCommand? {
        press.modifiers.significant == .command && Self.latinCharacter(of: press) == "s" ? .saveImage : nil
    }

    // MARK: Tables

    private static func quickSelectGesture(_ modifiers: KeyModifiers) -> SelectGesture? {
        switch modifiers {
        case .command: .primary
        case .option: .alternate
        case [.option, .shift]: .plain
        default: nil
        }
    }

    /// Navigation, ↩ variants (also keypad Enter), Esc and the ⌫ chords (F-19, F-21–F-23, F-34, F-43, F-17).
    private static let specialKeys: [LocalShortcut: PopupCommand] = {
        func key(_ keyCode: Int, _ modifiers: KeyModifiers = []) -> LocalShortcut {
            LocalShortcut(keyCode: UInt16(keyCode), modifiers: modifiers)
        }
        var table: [LocalShortcut: PopupCommand] = [
            key(kVK_DownArrow): .moveDown,
            key(kVK_UpArrow): .moveUp,
            key(kVK_PageDown): .pageDown,
            key(kVK_PageUp): .pageUp,
            key(kVK_Escape): .escape,
            key(kVK_Delete, [.command, .option]): .clear(.unpinned),
            key(kVK_Delete, [.command, .option, .shift]): .clear(.all),
            key(kVK_Delete, .command): .clearQuery,
        ]
        for enter in [kVK_Return, kVK_ANSI_KeypadEnter] {
            table[key(enter)] = .select(.primary)
            table[key(enter, .option)] = .select(.alternate)
            table[key(enter, [.option, .shift])] = .select(.plain)
        }
        return table
    }()

    /// The 0 keys, top row and keypad: ⌘0 shows the snippets (F-64 AC2).
    private static let zeroKeys: Set<Int> = [kVK_ANSI_0, kVK_ANSI_Keypad0]

    /// Digit keys 1…9, top row and keypad.
    private static let digits: [Int: Int] = [
        kVK_ANSI_1: 1, kVK_ANSI_2: 2, kVK_ANSI_3: 3, kVK_ANSI_4: 4, kVK_ANSI_5: 5,
        kVK_ANSI_6: 6, kVK_ANSI_7: 7, kVK_ANSI_8: 8, kVK_ANSI_9: 9,
        kVK_ANSI_Keypad1: 1, kVK_ANSI_Keypad2: 2, kVK_ANSI_Keypad3: 3, kVK_ANSI_Keypad4: 4, kVK_ANSI_Keypad5: 5,
        kVK_ANSI_Keypad6: 6, kVK_ANSI_Keypad7: 7, kVK_ANSI_Keypad8: 8, kVK_ANSI_Keypad9: 9,
    ]

    /// Emacs-style navigation (F-19 AC3) and field editing (F-17).
    private static let controlChords: [String: PopupCommand] = [
        "n": .moveDown, "j": .moveDown,
        "p": .moveUp, "k": .moveUp,
        "w": .deleteWordBackward, "h": .deleteCharBackward, "u": .clearQuery,
    ]

    /// The ANSI letter of each letter key, for layouts whose characters aren't Latin.
    private static let ansiLetters: [Int: String] = [
        kVK_ANSI_A: "a", kVK_ANSI_B: "b", kVK_ANSI_C: "c", kVK_ANSI_D: "d", kVK_ANSI_E: "e", kVK_ANSI_F: "f",
        kVK_ANSI_G: "g", kVK_ANSI_H: "h", kVK_ANSI_I: "i", kVK_ANSI_J: "j", kVK_ANSI_K: "k", kVK_ANSI_L: "l",
        kVK_ANSI_M: "m", kVK_ANSI_N: "n", kVK_ANSI_O: "o", kVK_ANSI_P: "p", kVK_ANSI_Q: "q", kVK_ANSI_R: "r",
        kVK_ANSI_S: "s", kVK_ANSI_T: "t", kVK_ANSI_U: "u", kVK_ANSI_V: "v", kVK_ANSI_W: "w", kVK_ANSI_X: "x",
        kVK_ANSI_Y: "y", kVK_ANSI_Z: "z",
    ]

    /// The lowercased character the key types, or its ANSI letter when that
    /// character isn't ASCII (e.g. a Cyrillic layout).
    static func latinCharacter(of press: KeyPress) -> String {
        let characters = press.charactersIgnoringModifiers.lowercased()
        if characters.count == 1, characters.allSatisfy(\.isASCII) {
            return characters
        }
        return ansiLetters[Int(press.keyCode)] ?? characters
    }
}
