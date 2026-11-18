import AppKit
import SwiftUI

/// The preview's window (ADR-0006, F-31): a borderless, non-activating panel shown
/// as a child of the popup, beside it. It never becomes key, so the popup keeps the
/// keyboard and its search field (EC-16), and being borderless it has no close,
/// minimise or zoom buttons.
@MainActor
public final class PreviewPanel: NSPanel {
    public static let panelStyleMask: NSWindow.StyleMask = [.borderless, .nonactivatingPanel]

    public init(contentRect: NSRect = NSRect(x: 0, y: 0, width: PreviewPlacement.preferredWidth, height: 500)) {
        super.init(contentRect: contentRect, styleMask: Self.panelStyleMask, backing: .buffered, defer: true)
        isFloatingPanel = true
        level = PopupPanel.panelLevel
        collectionBehavior = PopupPanel.panelCollectionBehavior
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none
        title = String(localized: "Item preview", comment: "Title of the preview panel beside the popup (read by VoiceOver, F-31).")
        setAccessibilityLabel(title)
        setAccessibilityIdentifier("previewPanel")
    }

    /// Never key: the popup keeps the keyboard (EC-16).
    override public var canBecomeKey: Bool {
        false
    }

    override public var canBecomeMain: Bool {
        false
    }
}

/// Where the preview goes beside the popup (F-31, ADR-0006). Pure.
public enum PreviewPlacement {
    public enum Side: Sendable, Equatable {
        case right, left
    }

    public static let preferredWidth: CGFloat = 380
    /// The narrowest preview worth showing beside the popup.
    public static let minimumWidth: CGFloat = 220
    public static let gap: CGFloat = 6

    /// The preview's frame next to `popup`, inside `visible` (the visible frame of
    /// the popup's screen): on the right if it fits, else on the left if it fits,
    /// else on the side with more room. Top-aligned with the popup and as tall as
    /// it, kept inside `visible`. Narrowed to the room on that side, but never below
    /// ``minimumWidth``; then it may overlap the popup rather than leave the screen.
    public static func frame(beside popup: CGRect, in visible: CGRect, width: CGFloat = preferredWidth) -> (frame: CGRect, side: Side) {
        let rightRoom = visible.maxX - popup.maxX - gap
        let leftRoom = popup.minX - visible.minX - gap
        let side: Side = if rightRoom >= width {
            .right
        } else if leftRoom >= width {
            .left
        } else {
            rightRoom >= leftRoom ? .right : .left
        }
        let room = side == .right ? rightRoom : leftRoom
        let fittedWidth = min(max(min(width, room), minimumWidth), visible.width)
        let height = min(popup.height, visible.height)
        let proposedX = side == .right ? popup.maxX + gap : popup.minX - gap - fittedWidth
        let originX = min(max(proposedX, visible.minX), visible.maxX - fittedWidth)
        let originY = min(max(popup.maxY - height, visible.minY), visible.maxY - height)
        return (CGRect(x: originX, y: originY, width: fittedWidth, height: height), side)
    }
}

/// Shows and hides the preview panel beside the popup (F-31).
@MainActor
public final class PreviewPanelController {
    public let panel: PreviewPanel
    /// The side of the popup the preview was last placed on.
    public private(set) var side: PreviewPlacement.Side?
    private let reduceMotion: @MainActor () -> Bool

    /// - Parameter reduceMotion: whether to skip the slide-out (NFR-14); the system
    ///   setting by default.
    public init(
        model: PreviewModel,
        panel: PreviewPanel = PreviewPanel(),
        reduceMotion: @escaping @MainActor () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    ) {
        self.panel = panel
        self.reduceMotion = reduceMotion
        panel.contentView = NSHostingView(rootView: PreviewView(model: model))
    }

    public var isShown: Bool {
        panel.isVisible
    }

    /// How long the slide-out takes; none with Reduce Motion (NFR-14).
    public static func slideDuration(reduceMotion: Bool) -> TimeInterval {
        reduceMotion ? 0 : 0.15
    }

    /// Shows the preview beside `popup` as its child window, on the side that fits.
    public func show(beside popup: NSWindow) {
        let visible = popup.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? popup.frame.insetBy(dx: -2000, dy: -2000)
        let placement = PreviewPlacement.frame(beside: popup.frame, in: visible)
        side = placement.side
        let duration = Self.slideDuration(reduceMotion: reduceMotion())
        let wasShown = panel.isVisible && panel.parent === popup
        if panel.parent !== popup {
            panel.parent?.removeChildWindow(panel)
            popup.addChildWindow(panel, ordered: .above)
        }
        guard !wasShown, duration > 0 else {
            panel.setFrame(placement.frame, display: true)
            panel.orderFront(nil)
            return
        }
        // Slide out from under the popup's edge.
        let edgeX = placement.side == .right ? placement.frame.minX - PreviewPlacement.gap : placement.frame.maxX + PreviewPlacement.gap
        var start = placement.frame
        start.size.width = 1
        start.origin.x = placement.side == .right ? edgeX : edgeX - 1
        panel.setFrame(start, display: false)
        panel.orderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            panel.animator().setFrame(placement.frame, display: true)
        }
    }

    /// Hides the preview and detaches it from the popup.
    public func hide() {
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        side = nil
    }
}
