import AppKit
import ClipHotkeys
import ClipSettings
import ClipShared
import os
import SwiftUI

/// What opened the popup (architecture §3.9).
public enum PopupOpenSource: Sendable, Equatable {
    /// The global hotkey: placed per the "Popup at" setting (F-11).
    case hotkey
    /// A status item click: anchored below the icon (F-13).
    case statusItem(anchor: CGRect?)

    /// How a toggle from this source closes the popup.
    var closeReason: PopupCloseReason {
        switch self {
        case .hotkey: .hotkey
        case .statusItem: .statusItem
        }
    }
}

/// Why the popup closed.
public enum PopupCloseReason: Sendable, Equatable {
    /// Esc (F-34), the hotkey again (F-08 AC2), an action that copies or pastes,
    /// key focus moving to another app (ADR-0006), or anything else.
    case escape, hotkey, action, resignedKey, other
    /// A click on the menu bar icon while the popup is open (F-13).
    case statusItem
    /// clipAny shows one of its own windows (Settings, About): the previous app is
    /// not re-activated, or it would take activation from that window (F-33).
    case openingOwnWindow
}

/// Owns the popup panel and its SwiftUI content (ADR-0006, architecture §3.9, §8).
///
/// The panel is created once and reused. Opening records the previous app,
/// computes the frame with `PopupPlacement`, resets the view model, shows the panel
/// without activating clipAny and focuses the search field. Key-downs go through
/// `LocalShortcutMatcher` to the view model; unmatched keys reach the search field.
@MainActor
public final class PopupController {
    public let panel: PopupPanel
    public let viewModel: PopupViewModel
    public let searchField = SearchFieldController()
    /// The preview beside the popup (F-31).
    public let preview: PreviewPanelController
    /// Called after the panel opened or closed.
    public var onVisibilityChange: ((Bool) -> Void)?
    /// The modifier keys held changed while the panel is key (history cycling, F-09).
    public var onModifiersChanged: ((KeyModifiers) -> Void)?
    /// Sees every key-down first; `true` takes it (history cycling's hotkey key
    /// during a hold, F-09 AC3), so the matcher and the field never see it.
    public var keyInterceptor: ((ClipHotkeys.KeyPress) -> Bool)?
    /// Whether key focus moving to another app closes the popup (ADR-0006). Always
    /// on in the product; DEBUG UI-test mode turns it off so a person using the Mac
    /// while UI tests run can't close the popup under a test.
    public var closesOnResignKey = true
    /// Called once per opening, right after the first Core Animation commit that
    /// shows the panel (the `popupOpen` signpost's end; NFR-01, NFR-19).
    public var onOpenCommitted: (() -> Void)?
    /// `false` while the app shows the store-open-failure alert (architecture §6):
    /// there is no history to show or load, so the popup doesn't open over the alert.
    public var canOpen = true
    /// Why the popup last closed (`nil` until it has closed once).
    public private(set) var lastCloseReason: PopupCloseReason?
    /// Has VoiceOver speak a message (tests replace it). The popup opening while the
    /// history loads says so; key focus stays in the search field (NFR-19).
    public var announce: @MainActor (String) -> Void = { message in
        NSAccessibility.post(
            element: NSApp as Any,
            notification: .announcementRequested,
            userInfo: [.announcement: message, .priority: NSAccessibilityPriorityLevel.medium.rawValue]
        )
    }

    private let settings: SettingsStore
    private let screens: any ScreenProviding
    private let windows: any FrontWindowProviding
    private let tracker: PreviousAppTracker
    private let statusItemFrame: @MainActor () -> CGRect?
    private let keys: PopupKeyHandler
    /// Decoded row thumbnails, within their cost limit, purged on close (NFR-04).
    public let thumbnails: ThumbnailCache
    /// The `popupOpen` interval (architecture §6, §8).
    private let signposts: PerfSignposter
    /// Source-app icons for the rows and the preview (F-32 AC2).
    private let appIcons = AppIconCache()
    private let logger = Log.logger(.popup)
    private var resizeObserver: (any NSObjectProtocol)?
    private var moveObserver: (any NSObjectProtocol)?

    /// - Parameters:
    ///   - statusItemFrame: the status item's screen frame, `nil` when hidden (EC-15).
    ///   - bindings: the in-popup shortcuts for the current pin keys (F-25, F-26, F-28).
    ///   - pasteboardText: the pasteboard's plain text, read for ⌘V in the search field (F-17).
    public init(
        viewModel: PopupViewModel,
        settings: SettingsStore,
        screens: any ScreenProviding,
        windows: any FrontWindowProviding,
        tracker: PreviousAppTracker,
        productName: String,
        statusItemFrame: @escaping @MainActor () -> CGRect? = { nil },
        bindings: @escaping @MainActor (Set<PinKey>) -> LocalBindings = { keys in
            var bindings = LocalBindings.defaults
            bindings.pinKeys = keys
            return bindings
        },
        pasteboardText: @escaping @MainActor () -> String? = { nil },
        panel: PopupPanel = PopupPanel(),
        previewPanel: PreviewPanel = PreviewPanel(),
        thumbnails: ThumbnailCache = ThumbnailCache(),
        contrast: DisplayContrast = DisplayContrast(),
        signposts: PerfSignposter = PerfSignposter()
    ) {
        self.thumbnails = thumbnails
        self.signposts = signposts
        self.viewModel = viewModel
        self.settings = settings
        self.screens = screens
        self.windows = windows
        self.tracker = tracker
        self.statusItemFrame = statusItemFrame
        keys = PopupKeyHandler(viewModel: viewModel, searchField: searchField, bindings: bindings, pasteboardText: pasteboardText)
        self.panel = panel
        preview = PreviewPanelController(model: viewModel.preview, panel: previewPanel, appIcons: appIcons)
        let content = NSHostingView(rootView: PopupRootView(
            viewModel: viewModel,
            settings: settings,
            searchField: searchField,
            thumbnails: thumbnails,
            appIcons: appIcons,
            productName: productName,
            contrast: contrast
        ))
        // The window's content is a group in the accessibility tree: named like the window (NFR-14).
        content.setAccessibilityLabel(panel.title)
        panel.contentView = content
        connectPreview()
        panel.keyDownHandler = { [weak self] event in
            self?.handleKeyDown(event) ?? false
        }
        panel.flagsChangedHandler = { [weak self] event in
            self?.onModifiersChanged?(KeyModifiers(event.modifierFlags))
        }
        panel.keyDownDispatchedHandler = { [weak self] in
            self?.keys.keyDidReachField()
        }
        panel.resignKeyHandler = { [weak self] in
            guard let self, closesOnResignKey else { return }
            close(reason: .resignedKey)
        }
        resizeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didEndLiveResizeNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.panelDidEndResize() }
        }
        moveObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.panelDidMove() }
        }
    }

    public var isOpen: Bool {
        panel.isVisible
    }

    public func toggle(from source: PopupOpenSource) {
        if isOpen {
            close(reason: source.closeReason)
        } else {
            open(from: source)
        }
    }

    public func open(from source: PopupOpenSource) {
        guard canOpen else { return }
        let interval = signposts.begin(.popupOpen)
        tracker.recordFrontmost()
        let frame = PopupPlacement.frame(position: position(for: source), size: popupSize(), context: placementContext(for: source))
        viewModel.willOpen()
        panel.minSize = PopupSizing.minimumSize(chrome: PopupSizing.Chrome(settings: settings))
        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        panel.makeKey()
        if !searchField.isAttached {
            // Opened right at launch, before SwiftUI created the field (NFR-19).
            panel.contentView?.layoutSubtreeIfNeeded()
        }
        searchField.focus()
        searchField.announceFocus()
        logger.debug("popup opened")
        onVisibilityChange?(true)
        // §8 step 6: the interval ends once the first frame is committed.
        CommitObserver.afterNextCommit { [weak self, signposts] in
            signposts.end(interval)
            guard let self else { return }
            onOpenCommitted?()
            let state = viewModel.listState
            if state == .loading || state == .unavailable, let message = state.message {
                announce(message)
            } else if let notice = viewModel.notice {
                announce(notice.message)
            }
        }
    }

    /// Runs `body` after the next Core Animation commit (NFR-19 measurements).
    public func afterNextCommit(_ body: @escaping @MainActor () -> Void) {
        CommitObserver.afterNextCommit(body)
    }

    public func close(reason: PopupCloseReason) {
        guard isOpen else { return }
        settings.lastPopupOrigin = panel.frame.origin
        panel.orderOut(nil)
        searchField.discardMarkedText()
        viewModel.didClose()
        thumbnails.purge()
        if reason != .openingOwnWindow {
            tracker.restoreIfNeeded()
        }
        lastCloseReason = reason
        logger.debug("popup closed (\(String(describing: reason), privacy: .public))")
        onVisibilityChange?(false)
    }

    // MARK: Keys

    /// `true` when the key was a popup command; otherwise the search field gets it.
    func handleKeyDown(_ event: NSEvent) -> Bool {
        guard let press = KeyPress(event: event) else { return false }
        if keyInterceptor?(press) == true {
            return true
        }
        return keys.handle(press)
    }

    // MARK: Geometry

    private func position(for source: PopupOpenSource) -> PopupPositionSetting {
        if case .statusItem = source {
            return .menuBarIcon
        }
        return settings.popupPosition
    }

    private func placementContext(for source: PopupOpenSource) -> PlacementContext {
        let anchor: CGRect? = if case let .statusItem(anchor) = source {
            anchor ?? statusItemFrame()
        } else {
            statusItemFrame()
        }
        return PlacementContext(
            mouse: screens.mouseLocation(),
            screens: screens.snapshot(),
            statusItemFrame: anchor,
            frontWindowFrame: tracker.previousProcessID.flatMap { windows.frontWindowFrame(processID: $0) },
            lastOrigin: settings.lastPopupOrigin,
            screenChoice: settings.popupScreen
        )
    }

    /// The saved size (F-49), or N rows tall with "Maximum visible rows" (F-50 AC3).
    func popupSize() -> CGSize {
        PopupSizing.openingSize(
            saved: settings.popupFrame?.size,
            maxVisibleRows: settings.maxVisibleRows,
            chrome: PopupSizing.Chrome(settings: settings)
        )
    }

    /// F-49 AC1: the size the user resized the popup to is the size it opens at.
    private func panelDidEndResize() {
        settings.popupFrame = panel.frame
        if preview.isShown {
            preview.show(beside: panel)
        }
    }

    // MARK: Preview (F-31)

    private func connectPreview() {
        viewModel.onNotice = { [weak self] notice in self?.announce(notice.message) }
        viewModel.preview.onOpenChange = { [weak self] isOpen in
            self?.previewOpenDidChange(isOpen)
        }
        viewModel.preview.onEditingChange = { [weak self] editing in
            self?.previewEditingDidChange(editing)
        }
        // While a pin is edited the preview holds the keyboard (F-29 AC2): focus
        // leaving it for another app closes the popup like the popup's own resign.
        preview.panel.resignKeyHandler = { [weak self] in
            guard let self, closesOnResignKey, panel.shouldCloseOnResignKey(newKeyWindow: panel.currentKeyWindow()) else { return }
            close(reason: .resignedKey)
        }
    }

    /// Shows the preview beside the open popup, or hides it.
    private func previewOpenDidChange(_ isOpen: Bool) {
        if isOpen, self.isOpen {
            preview.show(beside: panel)
        } else {
            preview.hide()
        }
    }

    /// F-29 AC2: the preview's editor takes the keyboard while a pin is edited; the
    /// search field gets it back afterwards.
    private func previewEditingDidChange(_ editing: Bool) {
        guard isOpen else {
            preview.panel.allowsKeyFocus = false
            return
        }
        preview.setEditing(editing, returningFocusTo: panel)
        if !editing {
            searchField.focus()
        }
    }

    /// F-11 AC5: wherever the open popup is moved to is where "Last position" opens
    /// it next time (closing saves the origin too).
    func panelDidMove() {
        guard isOpen else { return }
        settings.lastPopupOrigin = panel.frame.origin
    }
}
