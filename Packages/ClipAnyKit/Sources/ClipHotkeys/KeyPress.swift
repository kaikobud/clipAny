import AppKit
import Carbon.HIToolbox
import KeyboardShortcuts

/// Modifier keys, independent of AppKit so the matcher stays a pure value type.
public struct KeyModifiers: OptionSet, Sendable, Hashable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    public static let command = KeyModifiers(rawValue: 1 << 0)
    public static let option = KeyModifiers(rawValue: 1 << 1)
    public static let shift = KeyModifiers(rawValue: 1 << 2)
    public static let control = KeyModifiers(rawValue: 1 << 3)
    public static let capsLock = KeyModifiers(rawValue: 1 << 4)
    public static let function = KeyModifiers(rawValue: 1 << 5)

    /// The modifiers that make a chord distinct: Caps Lock (EC-23) and Fn (set by
    /// AppKit on arrow and page keys) are dropped.
    public var significant: KeyModifiers {
        intersection([.command, .option, .shift, .control])
    }

    public init(_ flags: NSEvent.ModifierFlags) {
        var modifiers: KeyModifiers = []
        if flags.contains(.command) {
            modifiers.insert(.command)
        }
        if flags.contains(.option) {
            modifiers.insert(.option)
        }
        if flags.contains(.shift) {
            modifiers.insert(.shift)
        }
        if flags.contains(.control) {
            modifiers.insert(.control)
        }
        if flags.contains(.capsLock) {
            modifiers.insert(.capsLock)
        }
        if flags.contains(.function) {
            modifiers.insert(.function)
        }
        self = modifiers
    }

    /// From a Carbon modifier mask (as KeyboardShortcuts stores it).
    public init(carbon: Int) {
        var modifiers: KeyModifiers = []
        if carbon & cmdKey != 0 {
            modifiers.insert(.command)
        }
        if carbon & optionKey != 0 {
            modifiers.insert(.option)
        }
        if carbon & shiftKey != 0 {
            modifiers.insert(.shift)
        }
        if carbon & controlKey != 0 {
            modifiers.insert(.control)
        }
        self = modifiers
    }
}

/// One key-down in the popup, as the matcher sees it (built from an `NSEvent`).
public struct KeyPress: Sendable, Equatable {
    public let keyCode: UInt16
    /// `NSEvent.charactersIgnoringModifiers`: what the key types in the current layout.
    public let charactersIgnoringModifiers: String
    public let modifiers: KeyModifiers
    /// What the press types with its modifiers ("@" for ⌥L on a German keyboard, "¬" on a
    /// US one), as if Caps Lock were off.
    public let characters: String

    public init(keyCode: UInt16, charactersIgnoringModifiers: String, modifiers: KeyModifiers, characters: String = "") {
        self.keyCode = keyCode
        self.characters = characters
        self.charactersIgnoringModifiers = charactersIgnoringModifiers
        self.modifiers = modifiers
    }

    /// The press types an ASCII character or a Latin letter ("@", "ł"), which the search
    /// field may need; not a symbol such as "¬".
    var typesText: Bool {
        let scalars = characters.unicodeScalars
        guard scalars.count == 1, let value = scalars.first?.value else { return false }
        return (0x21 ... 0x7E).contains(value) || ((0xC0 ... 0x24F).contains(value) && value != 0xD7 && value != 0xF7)
    }

    /// `nil` for events that aren't key-downs.
    @MainActor
    public init?(event: NSEvent) {
        guard event.type == .keyDown else { return nil }
        self.init(
            keyCode: event.keyCode,
            charactersIgnoringModifiers: event.charactersIgnoringModifiers ?? "",
            modifiers: KeyModifiers(event.modifierFlags),
            characters: Self.characters(of: event)
        )
    }

    /// What the press types without Caps Lock, which must not matter (EC-23): with it, ⌥L
    /// on a US keyboard types "Ò" instead of "¬".
    @MainActor
    private static func characters(of event: NSEvent) -> String {
        let typed = event.modifierFlags.contains(.capsLock)
            ? event.characters(byApplyingModifiers: event.modifierFlags.subtracting(.capsLock))
            : event.characters
        return typed ?? ""
    }
}

/// A recorded in-popup shortcut: a key code and its exact modifiers.
public struct LocalShortcut: Sendable, Hashable {
    public let keyCode: UInt16
    public let modifiers: KeyModifiers

    public init(keyCode: UInt16, modifiers: KeyModifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers.significant
    }

    public init(_ shortcut: KeyboardShortcuts.Shortcut) {
        self.init(keyCode: UInt16(clamping: shortcut.carbonKeyCode), modifiers: KeyModifiers(carbon: shortcut.carbonModifiers))
    }

    func matches(_ press: KeyPress) -> Bool {
        press.keyCode == keyCode && press.modifiers.significant == modifiers
    }
}
