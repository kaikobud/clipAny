import AppKit
import KeyboardShortcuts

/// clipAny's recordable shortcuts (ADR-0007, requirements §5).
///
/// Only the **global** ones (`togglePopup`, `pastePrevious`) ever get a handler and
/// a Carbon hotkey. The local ones (delete, pin, protect, preview) are matched inside the
/// popup by `LocalShortcutMatcher`; KeyboardShortcuts only stores them for the
/// recorder.
public enum HotkeyName: String, CaseIterable, Sendable {
    case togglePopup, pastePrevious, deleteItem, pinItem, protectItem, togglePreview

    /// The global names, which get handlers.
    public static let global: [HotkeyName] = allCases.filter(\.isGlobal)
    /// The in-popup names, which must never be registered globally.
    public static let local: [HotkeyName] = allCases.filter { !$0.isGlobal }

    public var isGlobal: Bool {
        self == .togglePopup || self == .pastePrevious
    }

    /// The documented default: ⇧⌘C (F-08), none for paste-previous (F-10 AC2),
    /// ⌥⌫ delete (F-25), ⌥P pin (F-26), ⌥L protect (F-67), ⌃Space preview (F-31).
    public var defaultShortcut: KeyboardShortcuts.Shortcut? {
        switch self {
        case .togglePopup: KeyboardShortcuts.Shortcut(.c, modifiers: [.command, .shift])
        case .pastePrevious: nil
        case .deleteItem: KeyboardShortcuts.Shortcut(.delete, modifiers: [.option])
        case .pinItem: KeyboardShortcuts.Shortcut(.p, modifiers: [.option])
        case .protectItem: KeyboardShortcuts.Shortcut(.l, modifiers: [.option])
        case .togglePreview: KeyboardShortcuts.Shortcut(.space, modifiers: [.control])
        }
    }

    /// The default handed to KeyboardShortcuts. Only global names have one: the
    /// library stores and **registers** a default as soon as the name is created,
    /// which for ⌥⌫ would swallow that key in every app. Local defaults are applied
    /// by `LocalBindings` instead.
    public var libraryDefault: KeyboardShortcuts.Shortcut? {
        isGlobal ? defaultShortcut : nil
    }

    /// The KeyboardShortcuts name (its `UserDefaults` key is `KeyboardShortcuts_<rawValue>`).
    public var keyboardShortcutsName: KeyboardShortcuts.Name {
        switch self {
        case .togglePopup: .togglePopup
        case .pastePrevious: .pastePrevious
        case .deleteItem: .deleteItem
        case .pinItem: .pinItem
        case .protectItem: .protectItem
        case .togglePreview: .togglePreview
        }
    }
}

public extension KeyboardShortcuts.Name {
    static let togglePopup = Self(HotkeyName.togglePopup.rawValue, default: HotkeyName.togglePopup.libraryDefault)
    static let pastePrevious = Self(HotkeyName.pastePrevious.rawValue)
    static let deleteItem = Self(HotkeyName.deleteItem.rawValue)
    static let pinItem = Self(HotkeyName.pinItem.rawValue)
    static let protectItem = Self(HotkeyName.protectItem.rawValue)
    static let togglePreview = Self(HotkeyName.togglePreview.rawValue)
}
