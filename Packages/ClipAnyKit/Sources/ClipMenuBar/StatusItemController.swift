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
/// - "Show menu bar icon" hides and shows the item (F-46); the global hotkey is
///   separate and keeps working. "Menu bar icon" swaps the glyph at once (F-47).
/// - With "Show recent copy in menu bar" on, the current copy's text follows the
///   icon, cut to the configured length plus "…" (F-48).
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
    /// The glyph shown now (F-47).
    public private(set) var shownIconStyle: MenuBarIconStyle?
    /// The current copy's full text, as last set (F-48); shown per the settings.
    private var recentCopy: String?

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
        observeVisibility()
        observeIconStyle()
        observeRecentCopySettings()
    }

    /// Whether the item is in the menu bar (F-46).
    public var isShown: Bool {
        statusItem?.isVisible ?? false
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

    /// F-48: the text of the copy now on the pasteboard (`nil`: none, or not text).
    /// Shown cut to `recentCopyLength` characters plus "…" while "Show recent copy
    /// in menu bar" is on.
    public func setRecentCopy(_ text: String?) {
        recentCopy = text
        applyRecentCopy()
    }

    /// The text shown next to the icon; `nil` when only the icon shows.
    public var shownRecentCopy: String? {
        guard let title = statusItem?.button?.title, !title.isEmpty else { return nil }
        return title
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
            button.identifier = Identifier.button
            button.setAccessibilityLabel(productName)
            button.toolTip = productName
            button.target = self
            button.action = #selector(buttonClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        statusItem = item
        applyIconStyle(settings.menuBarIconStyle)
        setPaused(settings.paused || settings.pasteboardAccess.blocksRecording)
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

    /// Mirrors `settings.paused` (the ⌥-click and the Advanced tab change the same setting),
    /// and a clipboard access block, which pauses recording too (T-111).
    private func observePaused() {
        let paused = withObservationTracking {
            settings.paused || settings.pasteboardAccess.blocksRecording
        } onChange: { [weak self] in
            Task { @MainActor in self?.observePaused() }
        }
        setPaused(paused)
    }

    /// F-46: "Show menu bar icon" shows or hides the item. Hidden, it has no frame, so
    /// "Menu bar icon" placement falls back to the cursor (EC-15).
    private func observeVisibility() {
        let shown = withObservationTracking {
            settings.showMenuBarIcon
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeVisibility() }
        }
        guard let statusItem, statusItem.isVisible != shown else { return }
        statusItem.isVisible = shown
        logger.info("status item \(shown ? "shown" : "hidden", privacy: .public)")
    }

    /// F-47 AC1: a new style swaps the glyph without a relaunch.
    private func observeIconStyle() {
        let style = withObservationTracking {
            settings.menuBarIconStyle
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeIconStyle() }
        }
        applyIconStyle(style)
    }

    private func applyIconStyle(_ style: MenuBarIconStyle) {
        guard let button = statusItem?.button, shownIconStyle != style else { return }
        button.image = style.templateImage(accessibilityDescription: productName)
        shownIconStyle = style
    }

    /// The option or the length changed: the title follows at once.
    private func observeRecentCopySettings() {
        withObservationTracking {
            _ = settings.showRecentCopy
            _ = settings.recentCopyLength
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeRecentCopySettings() }
        }
        applyRecentCopy()
    }

    private func applyRecentCopy() {
        guard let statusItem, let button = statusItem.button else { return }
        let title = RecentCopyTitle.display(recentCopy, enabled: settings.showRecentCopy, length: settings.recentCopyLength)
        button.title = title ?? ""
        button.imagePosition = title == nil ? .imageOnly : .imageLeading
        statusItem.length = title == nil ? NSStatusItem.squareLength : NSStatusItem.variableLength
    }

    private static let pausedDescription = String(
        localized: "Recording paused",
        comment: "VoiceOver value of the menu bar icon while recording is paused."
    )
}
