import AppKit
import ClipHotkeys
import ClipSettings
import ClipShared
import KeyboardShortcuts
import os
import SwiftUI

/// The Settings window (ADR-0009): an `NSWindow` hosting `SettingsRootView`.
/// ``show(tab:)`` activates clipAny and makes the window key (F-33). The window is
/// created once and reused.
@MainActor
public final class SettingsWindowController {
    public let window: NSWindow
    public let general: GeneralSettingsModel
    public let storage: StorageSettingsModel
    public let appearance: AppearanceSettingsModel
    public let pins: PinsSettingsModel
    public let ignore: IgnoreSettingsModel
    public let advanced: AdvancedSettingsModel
    /// Settings › General › Updates (F-55); `nil` without an updater.
    public let updates: UpdateSettingsModel?
    let navigation = SettingsNavigation()
    private var keyObserver: (any NSObjectProtocol)?
    private var hasBeenShown = false
    private let activate: @MainActor () -> Void
    private let logger = Log.logger(.settings)

    /// - Parameters:
    ///   - history: the pins' reads and edits for Settings › Pins (F-28, F-29).
    ///   - currentShortcut: a name's stored shortcut (KeyboardShortcuts by default).
    ///   - updater: the app's updater (F-55); without one, General shows no Updates section.
    ///   - activate: activates clipAny (`NSApp.activate()`, the macOS 14 API). macOS
    ///     grants it when clipAny received the user's last input (a menu click, ⌘,).
    public init(
        settings: SettingsStore,
        accessibility: any AccessibilityPermissionProviding,
        conflicts: any ShortcutConflictChecking,
        loginItem: any LoginItemControlling,
        maintenance: any SettingsMaintenanceActions,
        history: any HistoryReading & HistoryEditing,
        productName: String,
        currentShortcut: @escaping @MainActor (HotkeyName) -> KeyboardShortcuts.Shortcut? = { name in
            KeyboardShortcuts.getShortcut(for: name.keyboardShortcutsName)
        },
        updater: (any UpdateControlling)? = nil,
        activate: @escaping @MainActor () -> Void = { NSApp.activate() }
    ) {
        self.activate = activate
        general = GeneralSettingsModel(
            settings: settings,
            accessibility: accessibility,
            conflicts: conflicts,
            loginItem: loginItem,
            currentShortcut: currentShortcut
        )
        updates = updater.map { UpdateSettingsModel(updater: $0) }
        storage = StorageSettingsModel(settings: settings, maintenance: maintenance)
        appearance = AppearanceSettingsModel(settings: settings)
        pins = PinsSettingsModel(reader: history, editor: history)
        ignore = IgnoreSettingsModel(settings: settings)
        advanced = AdvancedSettingsModel(settings: settings, maintenance: maintenance)
        let hosting = NSHostingController(rootView: SettingsRootView(
            navigation: navigation,
            general: general,
            updates: updates,
            storage: storage,
            appearance: appearance,
            pins: pins,
            ignore: ignore,
            advanced: advanced
        ))
        window = SettingsWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.title = String(localized: "\(productName) Settings", comment: "Settings window title. The argument is the app name.")
        // The window's content is a group in the accessibility tree: named like the window (NFR-14).
        hosting.view.setAccessibilityLabel(window.title)
        window.isReleasedWhenClosed = false
        window.setAccessibilityIdentifier("settingsWindow")
        keyObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.windowDidBecomeKey() }
        }
    }

    public var isVisible: Bool {
        window.isVisible
    }

    /// The tab shown now.
    public var selectedTab: SettingsTab {
        navigation.selectedTab
    }

    /// Opens Settings (on `tab` if given), activates clipAny and focuses the window (F-33 AC1).
    public func show(tab: SettingsTab? = nil) {
        if let tab {
            navigation.selectedTab = tab
        }
        if !hasBeenShown {
            hasBeenShown = true
            window.center()
        }
        activate()
        window.makeKeyAndOrderFront(nil)
        // Visible above other apps' windows even if macOS declines the activation.
        window.orderFrontRegardless()
        logger.debug("Settings shown")
    }

    public func close() {
        window.orderOut(nil)
    }

    /// Re-reads state that can change outside clipAny (shortcut conflicts, the login
    /// item, the database size).
    private func windowDidBecomeKey() {
        general.refresh()
        updates?.refresh()
        Task { await storage.refreshDatabaseSize() }
    }
}

/// Closes with ⌘W (NFR-14): an accessory app has no File menu to do it, so without this
/// Settings could be closed only with the mouse.
final class SettingsWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.type == .keyDown, modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
