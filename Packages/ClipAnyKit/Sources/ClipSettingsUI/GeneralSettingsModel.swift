import ClipHotkeys
import ClipSettings
import ClipShared
import KeyboardShortcuts
import Observation

/// The General tab's state and actions (requirements §5 General, ADR-0009).
@MainActor
@Observable
public final class GeneralSettingsModel {
    /// Warnings for the recorded popup shortcut (F-08 AC4, EC-16, EC-26); empty when none.
    public private(set) var popupShortcutWarnings: [String] = []

    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored let accessibility: any AccessibilityPermissionProviding
    @ObservationIgnored private let conflicts: any ShortcutConflictChecking
    @ObservationIgnored private let currentShortcut: @MainActor (HotkeyName) -> KeyboardShortcuts.Shortcut?

    /// - Parameter currentShortcut: the stored shortcut of a name (KeyboardShortcuts by default).
    public init(
        settings: SettingsStore,
        accessibility: any AccessibilityPermissionProviding,
        conflicts: any ShortcutConflictChecking,
        currentShortcut: @escaping @MainActor (HotkeyName) -> KeyboardShortcuts.Shortcut? = { name in
            KeyboardShortcuts.getShortcut(for: name.keyboardShortcutsName)
        }
    ) {
        self.settings = settings
        self.accessibility = accessibility
        self.conflicts = conflicts
        self.currentShortcut = currentShortcut
    }

    // MARK: Paste

    /// "Paste automatically" (F-24): ↩ pastes and ⌥↩ copies.
    public var autoPaste: Bool {
        get { settings.autoPaste }
        set { setAutoPaste(newValue) }
    }

    public func setAutoPaste(_ enabled: Bool) {
        settings.autoPaste = enabled
    }

    /// "Always paste without formatting" (F-23 AC3).
    public var alwaysPastePlain: Bool {
        get { settings.alwaysPastePlain }
        set { settings.alwaysPastePlain = newValue }
    }

    // MARK: Shortcuts

    /// The recorder changed a shortcut (or the window opened, `shortcut` = the stored one).
    public func shortcutDidChange(_ name: HotkeyName, to shortcut: KeyboardShortcuts.Shortcut?) {
        guard name == .togglePopup else { return }
        popupShortcutWarnings = shortcut.map { conflicts.conflicts(for: $0).map(\.message) } ?? []
    }

    /// Re-reads the stored popup shortcut and its conflicts.
    public func refresh() {
        shortcutDidChange(.togglePopup, to: currentShortcut(.togglePopup))
    }

    /// The shortcut a local name uses when its recorder is empty: the matcher falls
    /// back to the default (`LocalBindings.current`), so the row says so.
    public func defaultHint(for name: HotkeyName) -> String? {
        guard !name.isGlobal, currentShortcut(name) == nil, let shortcut = name.defaultShortcut else { return nil }
        return String(
            localized: "Default: \(shortcut.description)",
            comment: "Shortcut recorder hint when empty. The argument is a shortcut like ⌥⌫."
        )
    }
}
