import Carbon.HIToolbox
import Foundation

/// One system ("symbolic") hotkey from System Settings › Keyboard Shortcuts.
public struct SymbolicHotkey: Sendable, Equatable {
    /// The symbolic hotkey ID, when known (e.g. 64 = Show Spotlight search).
    public let id: Int?
    public let keyCode: Int
    /// Carbon modifier mask (`cmdKey`, `shiftKey`, `optionKey`, `controlKey`).
    public let carbonModifiers: Int
    public let isEnabled: Bool

    public init(id: Int?, keyCode: Int, carbonModifiers: Int, isEnabled: Bool = true) {
        self.id = id
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers & SymbolicHotkey.modifierMask
        self.isEnabled = isEnabled
    }

    /// The four modifiers that make a hotkey distinct.
    static let modifierMask = cmdKey | shiftKey | optionKey | controlKey
}

/// Localized names of well-known symbolic hotkey IDs (ADR-0007 §5a). Unknown IDs
/// get a generic name.
public enum SymbolicHotkeyNames {
    public static var generic: String {
        String(localized: "a macOS system shortcut", comment: "Shortcut conflict: a system shortcut whose name is unknown.")
    }

    public static func name(for id: Int?) -> String {
        guard let id, let name = known[id] else { return generic }
        return name()
    }

    /// IDs from the `com.apple.symbolichotkeys` preferences, by feature.
    private static let known: [Int: @Sendable () -> String] = [
        7: { String(localized: "Keyboard: Move focus to the menu bar", comment: "macOS shortcut name") },
        8: { String(localized: "Keyboard: Move focus to the Dock", comment: "macOS shortcut name") },
        9: { String(localized: "Keyboard: Move focus to active or next window", comment: "macOS shortcut name") },
        27: { String(localized: "Keyboard: Move focus to next window", comment: "macOS shortcut name") },
        28: { String(localized: "Screenshots: Save picture of screen as a file", comment: "macOS shortcut name") },
        29: { String(localized: "Screenshots: Copy picture of screen to the clipboard", comment: "macOS shortcut name") },
        30: { String(localized: "Screenshots: Save picture of selected area as a file", comment: "macOS shortcut name") },
        31: { String(localized: "Screenshots: Copy picture of selected area to the clipboard", comment: "macOS shortcut name") },
        32: { String(localized: "Mission Control", comment: "macOS shortcut name") },
        33: { String(localized: "Mission Control: Application windows", comment: "macOS shortcut name") },
        36: { String(localized: "Mission Control: Show Desktop", comment: "macOS shortcut name") },
        52: { String(localized: "Dock: Turn Dock hiding on/off", comment: "macOS shortcut name") },
        57: { String(localized: "Keyboard: Move focus to status menus", comment: "macOS shortcut name") },
        60: { String(localized: "Input Sources: Select the previous input source", comment: "macOS shortcut name") },
        61: { String(localized: "Input Sources: Select next source in Input menu", comment: "macOS shortcut name") },
        64: { String(localized: "Spotlight: Show Spotlight search", comment: "macOS shortcut name") },
        65: { String(localized: "Spotlight: Show Finder search window", comment: "macOS shortcut name") },
        79: { String(localized: "Mission Control: Move left a space", comment: "macOS shortcut name") },
        81: { String(localized: "Mission Control: Move right a space", comment: "macOS shortcut name") },
        184: { String(localized: "Screenshots: Screenshot and recording options", comment: "macOS shortcut name") },
    ]
}

/// The enabled system hotkeys, with IDs where they can be found.
public enum SystemSymbolicHotkeys {
    /// The macOS defaults of a few IDs, for entries that `CopySymbolicHotKeys`
    /// reports but the preferences file doesn't list (never changed by the user).
    static let knownDefaults: [SymbolicHotkey] = [
        SymbolicHotkey(id: 64, keyCode: kVK_Space, carbonModifiers: cmdKey),
        SymbolicHotkey(id: 65, keyCode: kVK_Space, carbonModifiers: cmdKey | optionKey),
        SymbolicHotkey(id: 60, keyCode: kVK_Space, carbonModifiers: controlKey),
        SymbolicHotkey(id: 61, keyCode: kVK_Space, carbonModifiers: controlKey | optionKey),
        SymbolicHotkey(id: 28, keyCode: kVK_ANSI_3, carbonModifiers: cmdKey | shiftKey),
        SymbolicHotkey(id: 29, keyCode: kVK_ANSI_3, carbonModifiers: cmdKey | shiftKey | controlKey),
        SymbolicHotkey(id: 30, keyCode: kVK_ANSI_4, carbonModifiers: cmdKey | shiftKey),
        SymbolicHotkey(id: 31, keyCode: kVK_ANSI_4, carbonModifiers: cmdKey | shiftKey | controlKey),
        SymbolicHotkey(id: 184, keyCode: kVK_ANSI_5, carbonModifiers: cmdKey | shiftKey),
    ]

    /// The live list: `CopySymbolicHotKeys` (effective and enabled state, no IDs)
    /// named through the `com.apple.symbolichotkeys` preferences.
    @MainActor
    public static func enabled() -> [SymbolicHotkey] {
        var unmanaged: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&unmanaged) == noErr, let array = unmanaged?.takeRetainedValue() as? [[String: Any]] else {
            return []
        }
        let preferences = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys") ?? [:]
        return merge(copied: array, preferences: preferences)
    }

    /// Names each `CopySymbolicHotKeys` entry by the preferences entry (or known
    /// default) with the same key and modifiers. Disabled entries are dropped.
    ///
    /// The entry keys are the string values of `kHISymbolicHotKeyCode`,
    /// `kHISymbolicHotKeyModifiers` and `kHISymbolicHotKeyEnabled`; the imported
    /// constants are mutable C globals that Swift 6 strict concurrency rejects.
    static func merge(copied: [[String: Any]], preferences: [String: Any]) -> [SymbolicHotkey] {
        let named = parsePreferences(preferences) + knownDefaults
        return copied.compactMap { entry in
            guard let keyCode = (entry["kHISymbolicHotKeyCode"] as? NSNumber)?.intValue,
                  let modifiers = (entry["kHISymbolicHotKeyModifiers"] as? NSNumber)?.intValue,
                  (entry["kHISymbolicHotKeyEnabled"] as? NSNumber)?.boolValue ?? true
            else { return nil }
            let hotkey = SymbolicHotkey(id: nil, keyCode: keyCode, carbonModifiers: modifiers)
            let id = named.first { $0.keyCode == hotkey.keyCode && $0.carbonModifiers == hotkey.carbonModifiers }?.id
            return SymbolicHotkey(id: id, keyCode: keyCode, carbonModifiers: modifiers)
        }
    }

    /// `AppleSymbolicHotKeys`: `"<id>": {enabled, value: {parameters: (char, keyCode, NSEvent flags)}}`.
    static func parsePreferences(_ preferences: [String: Any]) -> [SymbolicHotkey] {
        preferences.compactMap { key, value in
            guard let id = Int(key),
                  let entry = value as? [String: Any],
                  (entry["enabled"] as? NSNumber)?.boolValue ?? false,
                  let parameters = (entry["value"] as? [String: Any])?["parameters"] as? [NSNumber],
                  parameters.count == 3
            else { return nil }
            let modifiers = carbonModifiers(eventFlags: parameters[2].intValue)
            return SymbolicHotkey(id: id, keyCode: parameters[1].intValue, carbonModifiers: modifiers)
        }
        .sorted { ($0.id ?? 0) < ($1.id ?? 0) }
    }

    /// `NSEvent.ModifierFlags` raw bits → Carbon modifier mask.
    static func carbonModifiers(eventFlags: Int) -> Int {
        var carbon = 0
        if eventFlags & (1 << 20) != 0 {
            carbon |= cmdKey
        }
        if eventFlags & (1 << 17) != 0 {
            carbon |= shiftKey
        }
        if eventFlags & (1 << 19) != 0 {
            carbon |= optionKey
        }
        if eventFlags & (1 << 18) != 0 {
            carbon |= controlKey
        }
        return carbon
    }
}
