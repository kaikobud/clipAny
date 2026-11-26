import AppKit
import Carbon.HIToolbox
import ClipShared
import KeyboardShortcuts

/// Why a recorded shortcut may not work as expected (F-08 AC4, EC-16, EC-26).
public struct ShortcutConflict: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// An enabled macOS shortcut (System Settings › Keyboard Shortcuts).
        case system
        /// One of clipAny's own menu commands.
        case app
        /// Carbon refused the registration: another app holds it.
        case registrationFailed
        /// ⌥ is the only modifier, so the key types a character (⌥C = "ç") and may
        /// be typed into a password field under Secure Input.
        case optionOnlyCharacter
    }

    public let kind: Kind
    /// The conflict's name: the system or menu command, "another app", or the
    /// character typed.
    public let localizedName: String

    public init(kind: Kind, localizedName: String) {
        self.kind = kind
        self.localizedName = localizedName
    }

    /// The warning the recorder shows.
    public var message: String {
        switch kind {
        case .system:
            String(
                localized: "Also used by macOS: \(localizedName).",
                comment: "Shortcut conflict. The argument is a macOS shortcut name."
            )
        case .app:
            String(localized: "Also used by the “\(localizedName)” command.", comment: "Shortcut conflict with a menu command of this app.")
        case .registrationFailed:
            String(
                localized: """
                Already used by \(localizedName). Choose another shortcut or change it in \
                System Settings › Keyboard › Keyboard Shortcuts.
                """,
                comment: "Shortcut registration failed. The argument is “another app”."
            )
        case .optionOnlyCharacter:
            String(
                localized: "This shortcut types “\(localizedName)”, so it may be typed into password fields. Adding ⌘ or ⌃ avoids that.",
                comment: "Warning for an Option-only shortcut. The argument is the character it types."
            )
        }
    }
}

/// The outcome of trying to register a shortcut with Carbon.
public enum HotkeyProbeResult: Sendable, Equatable {
    case available, taken, failed(OSStatus)
}

@MainActor
public protocol ShortcutConflictChecking: AnyObject {
    func conflicts(for shortcut: KeyboardShortcuts.Shortcut) -> [ShortcutConflict]
}

/// Finds conflicts for a recorded shortcut (ADR-0007 §5): (a) enabled system
/// symbolic hotkeys, (b) the app's main menu, (c) a failed Carbon registration,
/// (d) the ⌥-only character warning. Every source is injected.
@MainActor
public final class ShortcutConflictDetector: ShortcutConflictChecking {
    private let symbolicHotkeys: @MainActor () -> [SymbolicHotkey]
    private let mainMenu: @MainActor () -> NSMenu?
    private let probe: @MainActor (KeyboardShortcuts.Shortcut) -> HotkeyProbeResult
    private let ownShortcuts: @MainActor () -> Set<KeyboardShortcuts.Shortcut>
    private let layout: @MainActor () -> KeyboardLayout?

    /// - Parameter ownShortcuts: shortcuts clipAny itself has registered; they are
    ///   not probed (Carbon would report clipAny's own registration as taken).
    public init(
        symbolicHotkeys: @escaping @MainActor () -> [SymbolicHotkey] = { SystemSymbolicHotkeys.enabled() },
        mainMenu: @escaping @MainActor () -> NSMenu? = { NSApp?.mainMenu },
        probe: @escaping @MainActor (KeyboardShortcuts.Shortcut) -> HotkeyProbeResult = { CarbonHotkeyProbe.probe($0) },
        ownShortcuts: @escaping @MainActor () -> Set<KeyboardShortcuts.Shortcut> = { [] },
        layout: @escaping @MainActor () -> KeyboardLayout? = { KeyboardLayout.current() }
    ) {
        self.symbolicHotkeys = symbolicHotkeys
        self.mainMenu = mainMenu
        self.probe = probe
        self.ownShortcuts = ownShortcuts
        self.layout = layout
    }

    public func conflicts(for shortcut: KeyboardShortcuts.Shortcut) -> [ShortcutConflict] {
        var conflicts = systemConflicts(for: shortcut)
        conflicts += menuConflicts(for: shortcut)
        if !ownShortcuts().contains(shortcut), probe(shortcut) == .taken {
            conflicts.append(ShortcutConflict(
                kind: .registrationFailed,
                localizedName: String(localized: "another app", comment: "Shortcut conflict: the owner of a taken hotkey is unknown.")
            ))
        }
        if let character = optionOnlyCharacter(for: shortcut) {
            conflicts.append(ShortcutConflict(kind: .optionOnlyCharacter, localizedName: character))
        }
        return conflicts
    }

    private func systemConflicts(for shortcut: KeyboardShortcuts.Shortcut) -> [ShortcutConflict] {
        let modifiers = shortcut.carbonModifiers & SymbolicHotkey.modifierMask
        var seen: Set<String> = []
        return symbolicHotkeys()
            .filter { $0.isEnabled && $0.keyCode == shortcut.carbonKeyCode && $0.carbonModifiers == modifiers }
            .map { SymbolicHotkeyNames.name(for: $0.id) }
            .filter { seen.insert($0).inserted }
            .map { ShortcutConflict(kind: .system, localizedName: $0) }
    }

    private func menuConflicts(for shortcut: KeyboardShortcuts.Shortcut) -> [ShortcutConflict] {
        guard let menu = mainMenu(),
              let character = layout()?.characters(forKeyCode: UInt16(shortcut.carbonKeyCode), carbonModifiers: 0)?.lowercased(),
              !character.isEmpty
        else { return [] }
        let wanted = shortcut.modifiers.intersection(.deviceIndependentFlagsMask)
            .intersection([.command, .option, .control, .shift])
        return items(in: menu)
            .filter { item in
                guard !item.keyEquivalent.isEmpty, item.keyEquivalent.lowercased() == character else { return false }
                var mask = item.keyEquivalentModifierMask.intersection([.command, .option, .control, .shift])
                if item.keyEquivalent != item.keyEquivalent.lowercased() {
                    mask.insert(.shift)
                }
                return mask == wanted
            }
            .map { ShortcutConflict(kind: .app, localizedName: $0.title) }
    }

    private func items(in menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { item in [item] + (item.submenu.map { items(in: $0) } ?? []) }
    }

    /// The character an ⌥-only (or ⌥⇧) shortcut types, if it types a visible one.
    private func optionOnlyCharacter(for shortcut: KeyboardShortcuts.Shortcut) -> String? {
        let modifiers = shortcut.carbonModifiers
        guard modifiers & optionKey != 0, modifiers & (cmdKey | controlKey) == 0 else { return nil }
        let translate = UInt32(modifiers & (optionKey | shiftKey))
        guard let characters = layout()?.characters(forKeyCode: UInt16(shortcut.carbonKeyCode), carbonModifiers: translate),
              !characters.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !characters.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
        else { return nil }
        return characters
    }
}

/// Tries `RegisterEventHotKey` and releases the registration at once (EC-26).
public enum CarbonHotkeyProbe {
    /// 'cAPr': a signature distinct from KeyboardShortcuts' own.
    static let signature: OSType = 0x6341_5072

    @MainActor
    public static func probe(_ shortcut: KeyboardShortcuts.Shortcut) -> HotkeyProbeResult {
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(shortcut.carbonKeyCode),
            UInt32(shortcut.carbonModifiers),
            EventHotKeyID(signature: signature, id: 1),
            GetEventDispatcherTarget(),
            0,
            &reference
        )
        if let reference {
            UnregisterEventHotKey(reference)
        }
        switch status {
        case noErr: return .available
        case OSStatus(eventHotKeyExistsErr): return .taken
        default: return .failed(status)
        }
    }
}
