import AppKit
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
    /// Launch at login (F-54), as last read from the login item.
    public private(set) var loginItemStatus: LoginItemStatus
    /// Why the last launch-at-login change failed, if it did.
    public private(set) var loginItemError: String?
    /// "Paste automatically" was turned on without Accessibility access: Settings
    /// explains why the permission is needed (F-24 AC3, ADR-0014 §5).
    public private(set) var showsAutoPasteExplanation = false

    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored let accessibility: any AccessibilityPermissionProviding
    @ObservationIgnored private let conflicts: any ShortcutConflictChecking
    @ObservationIgnored private let loginItem: any LoginItemControlling
    @ObservationIgnored private let currentShortcut: @MainActor (HotkeyName) -> KeyboardShortcuts.Shortcut?
    @ObservationIgnored private let openNotificationSettingsAction: @MainActor () -> Void

    /// - Parameters:
    ///   - currentShortcut: the stored shortcut of a name (KeyboardShortcuts by default).
    ///   - openNotificationSettings: opens System Settings › Notifications (F-59).
    public init(
        settings: SettingsStore,
        accessibility: any AccessibilityPermissionProviding,
        conflicts: any ShortcutConflictChecking,
        loginItem: any LoginItemControlling,
        currentShortcut: @escaping @MainActor (HotkeyName) -> KeyboardShortcuts.Shortcut? = { name in
            KeyboardShortcuts.getShortcut(for: name.keyboardShortcutsName)
        },
        openNotificationSettings: @escaping @MainActor () -> Void = GeneralSettingsModel.openSystemNotificationSettings
    ) {
        self.settings = settings
        self.accessibility = accessibility
        self.conflicts = conflicts
        self.loginItem = loginItem
        self.currentShortcut = currentShortcut
        openNotificationSettingsAction = openNotificationSettings
        loginItemStatus = loginItem.status
    }

    // MARK: Launch at login (F-54, ADR-0008)

    /// On only when registered and approved. Off by default; never set automatically.
    public var launchAtLogin: Bool {
        get { loginItemStatus == .enabled }
        set { setLaunchAtLogin(newValue) }
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try loginItem.setEnabled(enabled)
            loginItemError = nil
        } catch {
            loginItemError = String(
                localized: "Launch at login couldn’t be changed. Try again, or check System Settings › General › Login Items.",
                comment: "Settings: error under Launch at login."
            )
        }
        loginItemStatus = loginItem.status
    }

    /// The registration waits for the user's approval in System Settings.
    public var loginItemNeedsApproval: Bool {
        loginItemStatus == .requiresApproval
    }

    public func openLoginItems() {
        loginItem.openSystemSettings()
    }

    // MARK: Notifications (F-59)

    /// "Notify on copy and select": off by default. Turning it on is the only time
    /// the app asks for notification permission (the app's `NotificationService`
    /// follows this setting).
    public var notificationsEnabled: Bool {
        get { settings.notificationsEnabled }
        set { settings.notificationsEnabled = newValue }
    }

    public func openNotificationSettings() {
        openNotificationSettingsAction()
    }

    /// System Settings › Notifications.
    public static func openSystemNotificationSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: Paste

    /// "Paste automatically" (F-24): ↩ pastes and ⌥↩ copies.
    public var autoPaste: Bool {
        get { settings.autoPaste }
        set { setAutoPaste(newValue) }
    }

    /// Turning it on without Accessibility access explains why the permission is
    /// needed and shows the system prompt: one of the two prompt sites (ADR-0014 (a),
    /// NFR-12). The setting stays on; a later paste that is refused shows the
    /// explanation sheet instead (EC-29).
    public func setAutoPaste(_ enabled: Bool) {
        let wasEnabled = settings.autoPaste
        settings.autoPaste = enabled
        guard enabled else {
            showsAutoPasteExplanation = false
            return
        }
        guard !wasEnabled, !accessibility.isTrusted else { return }
        showsAutoPasteExplanation = true
        accessibility.requestSystemPrompt(reason: .userEnabledAutoPaste)
    }

    /// "Always paste without formatting" (F-23 AC3).
    public var alwaysPastePlain: Bool {
        get { settings.alwaysPastePlain }
        set { settings.alwaysPastePlain = newValue }
    }

    // MARK: History cycling (F-09)

    /// "Cycle through history": on by default. Holding the popup shortcut's modifiers
    /// and pressing its key again moves down the list; releasing them picks the item.
    public var historyCycling: Bool {
        get { settings.historyCycling }
        set { settings.historyCycling = newValue }
    }

    // MARK: Search (F-15)

    /// "Search mode": Exact by default.
    public var searchMode: SearchModeSetting {
        get { settings.searchMode }
        set { settings.searchMode = newValue }
    }

    /// The menu's title for each mode.
    public static func title(of mode: SearchModeSetting) -> String {
        switch mode {
        case .exact: String(localized: "Exact", comment: "Search mode (F-15): case-insensitive substring.")
        case .fuzzy: String(localized: "Fuzzy", comment: "Search mode (F-15): the typed characters in order.")
        case .regex: String(
                localized: "Regular expression",
                comment: "A regular expression: the Ignore tab’s field for a new pattern (F-40) and a search mode (F-15)."
            )
        case .mixed: String(localized: "Mixed", comment: "Search mode (F-15): exact, then fuzzy, then regular expression.")
        }
    }

    // MARK: Shortcuts

    /// The recorder changed a shortcut (or the window opened, `shortcut` = the stored one).
    public func shortcutDidChange(_ name: HotkeyName, to shortcut: KeyboardShortcuts.Shortcut?) {
        guard name == .togglePopup else { return }
        popupShortcutWarnings = shortcut.map { conflicts.conflicts(for: $0).map(\.message) } ?? []
    }

    /// Re-reads state that can change outside clipAny: the stored popup shortcut and
    /// its conflicts, and the login item (ADR-0008: when the window becomes key).
    public func refresh() {
        shortcutDidChange(.togglePopup, to: currentShortcut(.togglePopup))
        loginItem.refresh()
        loginItemStatus = loginItem.status
    }

    /// The binding suggested for the unassigned "Paste previous item" hotkey (F-10).
    static let pastePreviousSuggestion = KeyboardShortcuts.Shortcut(.v, modifiers: [.option, .shift, .command])

    /// The shortcut a local name uses when its recorder is empty: the matcher falls
    /// back to the default (`LocalBindings.current`), so the row says so. The empty
    /// "Paste previous item" recorder suggests ⌥⇧⌘V instead; nothing is assigned (F-10 AC2).
    public func defaultHint(for name: HotkeyName) -> String? {
        if name == .pastePrevious {
            guard currentShortcut(name) == nil else { return nil }
            return String(
                localized: "Suggested: \(Self.pastePreviousSuggestion.description)",
                comment: "Shortcut recorder hint when the paste-previous shortcut is empty (F-10). The argument is a shortcut like ⌥⇧⌘V."
            )
        }
        guard !name.isGlobal, currentShortcut(name) == nil, let shortcut = name.defaultShortcut else { return nil }
        return String(
            localized: "Default: \(shortcut.description)",
            comment: "Shortcut recorder hint when empty. The argument is a shortcut like ⌥⌫."
        )
    }
}
