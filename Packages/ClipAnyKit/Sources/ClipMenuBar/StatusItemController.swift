import AppKit
import ClipSettings
import ClipShared
import Observation
import os

/// clipAny's one menu bar status item (F-01 AC2, F-13, F-41; ADR-0009).
///
/// - A plain click opens the popup anchored below the icon; ⌥-click pauses or
///   resumes recording; ⌥⇧-click ignores the next copy; a right-click (or ⌃-click)
///   shows a menu with Clear History, Clear All History, Settings and Quit (F-43).
/// - While recording is paused the icon is dimmed (`appearsDisabled`). It follows
///   `SettingsStore.paused`, so the Advanced tab's toggle dims it too.
@MainActor
public final class StatusItemController: NSObject {
    /// Accessibility identifiers (UI tests).
    public enum Identifier {
        public static let button = NSUserInterfaceItemIdentifier("statusItemButton")
        public static let clearMenuItem = NSUserInterfaceItemIdentifier("clearMenuItem")
        public static let clearAllMenuItem = NSUserInterfaceItemIdentifier("clearAllMenuItem")
        public static let settingsMenuItem = NSUserInterfaceItemIdentifier("settingsMenuItem")
        public static let quitMenuItem = NSUserInterfaceItemIdentifier("quitMenuItem")
    }

    /// The menu shown on right-click.
    public let menu = NSMenu()
    public private(set) var statusItem: NSStatusItem?

    private let settings: SettingsStore
    private weak var actions: (any StatusItemActions)?
    private let statusBar: NSStatusBar
    private let productName: String
    private let logger = Log.logger(.menuBar)

    public init(settings: SettingsStore, actions: any StatusItemActions, statusBar: NSStatusBar = .system, productName: String) {
        self.settings = settings
        self.actions = actions
        self.statusBar = statusBar
        self.productName = productName
        super.init()
        buildMenu()
        install()
        observePaused()
    }

    /// Removes the status item from the menu bar.
    public func remove() {
        if let statusItem {
            statusBar.removeStatusItem(statusItem)
        }
        statusItem = nil
    }

    /// The button's frame on screen; `nil` when the item isn't shown, so "Menu bar
    /// icon" placement falls back to Cursor (EC-15).
    public var anchorFrame: CGRect? {
        guard let statusItem, statusItem.isVisible, let button = statusItem.button, let window = button.window else { return nil }
        let frame = window.convertToScreen(button.convert(button.bounds, to: nil))
        return frame.isEmpty ? nil : frame
    }

    /// Dims the icon while recording is paused (F-41 AC1).
    public func setPaused(_ paused: Bool) {
        statusItem?.button?.appearsDisabled = paused
        statusItem?.button?.setAccessibilityValue(paused ? Self.pausedDescription : nil)
    }

    public var isShownPaused: Bool {
        statusItem?.button?.appearsDisabled ?? false
    }

    // MARK: Clicks

    @objc private func buttonClicked(_: Any?) {
        let event = NSApp?.currentEvent
        let isRightClick = event?.type == .rightMouseUp || event?.type == .rightMouseDown
        handleClick(modifiers: event?.modifierFlags ?? [], isRightClick: isRightClick)
    }

    /// Routes a click on the icon by its modifiers (F-13, F-41).
    public func handleClick(modifiers: NSEvent.ModifierFlags, isRightClick: Bool) {
        let flags = modifiers.intersection(.deviceIndependentFlagsMask)
        if isRightClick || flags.contains(.control) {
            showMenu()
        } else if flags.contains(.option), flags.contains(.shift) {
            actions?.statusItemOptionShiftClick()
        } else if flags.contains(.option) {
            actions?.statusItemOptionClick()
        } else {
            actions?.statusItemPrimaryClick(anchor: anchorFrame ?? .zero)
        }
    }

    @objc private func clearUnpinned(_: Any?) {
        clear(.unpinned)
    }

    @objc private func clearAll(_: Any?) {
        clear(.all)
    }

    private func clear(_ scope: ClearScope) {
        guard let actions else { return }
        Task { await actions.clearHistory(scope) }
    }

    @objc private func openSettings(_: Any?) {
        actions?.openSettings()
    }

    @objc private func quit(_: Any?) {
        actions?.quit()
    }

    // MARK: Setup

    private func install() {
        let item = statusBar.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = settings.menuBarIconStyle.templateImage(accessibilityDescription: productName)
            button.identifier = Identifier.button
            button.setAccessibilityLabel(productName)
            button.toolTip = productName
            button.target = self
            button.action = #selector(buttonClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item
        setPaused(settings.paused)
        logger.debug("status item installed")
    }

    private func buildMenu() {
        // ⌥⌘⌫ and ⇧⌥⌘⌫, shown as hints: the popup's chords do the same (F-43).
        let backspace = String(UnicodeScalar(UInt8(NSBackspaceCharacter)))
        let clearItem = NSMenuItem(
            title: String(localized: "Clear History", comment: "Menu bar menu item: clears the unpinned history (F-43)."),
            action: #selector(clearUnpinned(_:)),
            keyEquivalent: backspace
        )
        clearItem.keyEquivalentModifierMask = [.command, .option]
        clearItem.identifier = Identifier.clearMenuItem
        clearItem.target = self
        let clearAllItem = NSMenuItem(
            title: String(localized: "Clear All History", comment: "Menu bar menu item: clears the whole history, pins included (F-43)."),
            action: #selector(clearAll(_:)),
            keyEquivalent: backspace
        )
        clearAllItem.keyEquivalentModifierMask = [.command, .option, .shift]
        clearAllItem.identifier = Identifier.clearAllMenuItem
        clearAllItem.target = self
        let settingsItem = NSMenuItem(
            title: String(localized: "Settings…", comment: "Popup footer button: opens Settings."),
            action: #selector(openSettings(_:)),
            keyEquivalent: ","
        )
        settingsItem.identifier = Identifier.settingsMenuItem
        settingsItem.target = self
        let quitItem = NSMenuItem(
            title: String(
                localized: "Quit \(productName)",
                comment: "Menu bar menu item that quits the app. The argument is the app name."
            ),
            action: #selector(quit(_:)),
            keyEquivalent: "q"
        )
        quitItem.identifier = Identifier.quitMenuItem
        quitItem.target = self
        menu.addItem(clearItem)
        menu.addItem(clearAllItem)
        menu.addItem(.separator())
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        menu.addItem(quitItem)
    }

    /// Shows the menu under the icon without making it the left-click action.
    private func showMenu() {
        guard let statusItem else { return }
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    /// Mirrors `settings.paused` (the ⌥-click and the Advanced tab change the same setting).
    private func observePaused() {
        let paused = withObservationTracking {
            settings.paused
        } onChange: { [weak self] in
            Task { @MainActor in self?.observePaused() }
        }
        setPaused(paused)
    }

    private static let pausedDescription = String(
        localized: "Recording paused",
        comment: "VoiceOver value of the menu bar icon while recording is paused."
    )
}
