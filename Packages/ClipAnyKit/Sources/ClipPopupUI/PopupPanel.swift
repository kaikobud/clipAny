import AppKit
import ClipShared

/// The popup window (ADR-0006): a non-activating panel that takes key focus
/// without activating clipAny, so the previous app stays active and receives the
/// synthetic ⌘V (F-22, F-34). Created once and reused (NFR-01).
@MainActor
public final class PopupPanel: NSPanel {
    public static let panelStyleMask: NSWindow.StyleMask = [.nonactivatingPanel, .titled, .resizable, .fullSizeContentView]
    /// Every Space and full-screen apps (EC-15); not in the window cycle.
    public static let panelCollectionBehavior: NSWindow.CollectionBehavior = [
        .canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle,
    ]
    /// Above `.floating` and `.statusBar`, so autofill and other floating panels
    /// don't cover it (EC-27).
    public static let panelLevel: NSWindow.Level = .popUpMenu

    /// Receives every key-down first; returns `true` when it handled the event
    /// (`LocalShortcutMatcher` → view model). Unhandled keys go to the search field.
    public var keyDownHandler: ((NSEvent) -> Bool)?
    /// Receives modifier changes (history cycling, F-09).
    public var flagsChangedHandler: ((NSEvent) -> Void)?
    /// Called after a key-down that no handler took has reached the window's
    /// responders (the search field and its IME, EC-21).
    public var keyDownDispatchedHandler: (() -> Void)?
    /// Asked to close the popup after key focus moved to another app.
    public var resignKeyHandler: (() -> Void)?
    /// Whether a window counts as clipAny's own (preview, Settings, alerts). Key
    /// focus moving to one of them never closes the popup (EC-16).
    public var isOwnWindow: (NSWindow) -> Bool = { window in NSApp.windows.contains { $0 === window } }
    /// The app's key window after a resign (injectable: the window server decides
    /// key status asynchronously, and grants it to no window while the screen is locked).
    public var currentKeyWindow: () -> NSWindow? = { NSApp.keyWindow }

    public init(contentRect: NSRect = NSRect(x: 0, y: 0, width: 450, height: 500)) {
        super.init(contentRect: contentRect, styleMask: Self.panelStyleMask, backing: .buffered, defer: true)
        isFloatingPanel = true
        level = Self.panelLevel
        collectionBehavior = Self.panelCollectionBehavior
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isReleasedWhenClosed = false
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        animationBehavior = .utilityWindow
        title = String(localized: "Clipboard History", comment: "Title of the popup window (read by VoiceOver).")
        setAccessibilityLabel(title)
        setAccessibilityIdentifier("popupPanel")
        // ADR-0006: a hidden title bar, so no close, minimise or zoom buttons. The
        // panel stays resizable by its edges (F-49).
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(button)?.isHidden = true
        }
    }

    /// Never zoomed (no zoom button, and a title-bar double-click does nothing).
    override public var isZoomable: Bool {
        false
    }

    override public func zoom(_: Any?) {}

    override public var canBecomeKey: Bool {
        true
    }

    override public var canBecomeMain: Bool {
        false
    }

    // MARK: Key funnel

    override public func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .keyDown where keyDownHandler?(event) == true:
            return
        case .flagsChanged:
            flagsChangedHandler?(event)
        default:
            break
        }
        super.sendEvent(event)
        if event.type == .keyDown {
            keyDownDispatchedHandler?()
        }
    }

    /// ⌘ chords can arrive here before `sendEvent`.
    override public func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.type == .keyDown, keyDownHandler?(event) == true {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    // MARK: Resign key (EC-16)

    override public func resignKey() {
        super.resignKey()
        // Decide on the next turn, once the new key window is known; a transient
        // resign (focus bouncing back) then doesn't close the popup.
        Task { @MainActor [weak self] in
            guard let self else { return }
            if shouldCloseOnResignKey(newKeyWindow: currentKeyWindow()) {
                resignKeyHandler?()
            }
        }
    }

    /// Closes only when the panel is still shown, is no longer key, and the key
    /// window isn't one of clipAny's own (its children, Settings, an alert).
    public func shouldCloseOnResignKey(newKeyWindow: NSWindow?) -> Bool {
        guard isVisible, !isKeyWindow else { return false }
        guard let newKeyWindow else { return true }
        if newKeyWindow === self || isChild(newKeyWindow) {
            return false
        }
        return !isOwnWindow(newKeyWindow)
    }

    private func isChild(_ window: NSWindow) -> Bool {
        var parent = window.parent
        while let current = parent {
            if current === self {
                return true
            }
            parent = current.parent
        }
        return false
    }
}
