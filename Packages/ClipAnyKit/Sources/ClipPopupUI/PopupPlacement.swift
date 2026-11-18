import ClipSettings
import CoreGraphics

/// One display, in Cocoa global coordinates (bottom-left origin of the primary display).
public struct ScreenInfo: Sendable, Equatable {
    /// `CGDirectDisplayID`.
    public let id: UInt32
    public let frame: CGRect
    /// The frame minus the menu bar and Dock.
    public let visibleFrame: CGRect

    public init(id: UInt32, frame: CGRect, visibleFrame: CGRect) {
        self.id = id
        self.frame = frame
        self.visibleFrame = visibleFrame
    }
}

/// Everything placement depends on, captured when the popup opens.
public struct PlacementContext: Sendable, Equatable {
    public let mouse: CGPoint
    public let screens: [ScreenInfo]
    /// `nil` when the status item is hidden (F-46) or unavailable.
    public let statusItemFrame: CGRect?
    /// The previous app's front window, converted to Cocoa coordinates.
    public let frontWindowFrame: CGRect?
    public let lastOrigin: CGPoint?
    public let screenChoice: ScreenChoice

    public init(
        mouse: CGPoint,
        screens: [ScreenInfo],
        statusItemFrame: CGRect? = nil,
        frontWindowFrame: CGRect? = nil,
        lastOrigin: CGPoint? = nil,
        screenChoice: ScreenChoice = .active
    ) {
        self.mouse = mouse
        self.screens = screens
        self.statusItemFrame = statusItemFrame
        self.frontWindowFrame = frontWindowFrame
        self.lastOrigin = lastOrigin
        self.screenChoice = screenChoice
    }
}

/// Where the popup goes (F-11, F-12, F-13, EC-14, EC-15; architecture §8). Pure.
///
/// Each position yields a frame and an anchor point. The frame is then clamped to
/// the visible frame of the screen that holds the anchor (the nearest screen if
/// none does): shrunk to fit, then shifted inside. It never spans displays.
public enum PopupPlacement {
    public static func frame(position: PopupPositionSetting, size: CGSize, context: PlacementContext) -> CGRect {
        guard !context.screens.isEmpty else {
            return CGRect(origin: CGPoint(x: context.mouse.x, y: context.mouse.y - size.height), size: size)
        }
        switch position {
        case .cursor:
            return cursorFrame(size: size, context: context)
        case .menuBarIcon:
            return menuBarFrame(size: size, context: context) ?? cursorFrame(size: size, context: context)
        case .windowCenter:
            return windowCentreFrame(size: size, context: context) ?? screenCentreFrame(size: size, context: context)
        case .screenCenter:
            return screenCentreFrame(size: size, context: context)
        case .lastPosition:
            return lastPositionFrame(size: size, context: context) ?? screenCentreFrame(size: size, context: context)
        }
    }

    /// F-11 AC1: top-left at the mouse.
    private static func cursorFrame(size: CGSize, context: PlacementContext) -> CGRect {
        let frame = CGRect(origin: CGPoint(x: context.mouse.x, y: context.mouse.y - size.height), size: size)
        return clamp(frame, anchor: context.mouse, screens: context.screens)
    }

    /// F-11 AC2, F-13: directly below the status item, centred on it. `nil` when the
    /// item is hidden or not on any screen (an auto-hidden menu bar), EC-15.
    private static func menuBarFrame(size: CGSize, context: PlacementContext) -> CGRect? {
        guard let item = context.statusItemFrame, context.screens.contains(where: { $0.frame.intersects(item) }) else {
            return nil
        }
        let frame = CGRect(x: item.midX - size.width / 2, y: item.minY - size.height, width: size.width, height: size.height)
        return clamp(frame, anchor: CGPoint(x: item.midX, y: item.midY), screens: context.screens)
    }

    /// F-11 AC3: centred on the previous app's front window.
    private static func windowCentreFrame(size: CGSize, context: PlacementContext) -> CGRect? {
        guard let window = context.frontWindowFrame, !window.isEmpty else { return nil }
        let centre = CGPoint(x: window.midX, y: window.midY)
        return clamp(centred(size, at: centre), anchor: centre, screens: context.screens)
    }

    /// F-11 AC4, F-12 AC1: centred on the chosen screen's visible frame.
    private static func screenCentreFrame(size: CGSize, context: PlacementContext) -> CGRect {
        guard let screen = chosenScreen(context) else { return cursorFrame(size: size, context: context) }
        let centre = CGPoint(x: screen.visibleFrame.midX, y: screen.visibleFrame.midY)
        return clamp(centred(size, at: centre), on: screen)
    }

    /// F-11 AC5, F-12: the saved origin.
    ///
    /// - "Active screen": exactly where the popup was left, if that spot is still on
    ///   a display (F-11 AC5).
    /// - A specific display: on that display. A position saved on another display
    ///   moves to the same place relative to the chosen display's visible frame.
    /// - `nil` (screen centre on the chosen screen) when nothing was saved or the
    ///   saved spot is on no connected display (EC-14).
    private static func lastPositionFrame(size: CGSize, context: PlacementContext) -> CGRect? {
        guard let origin = context.lastOrigin else { return nil }
        let frame = CGRect(origin: origin, size: size)
        let topLeft = CGPoint(x: frame.minX, y: frame.maxY)
        guard let saved = screen(containing: topLeft, in: context.screens) ?? screen(containing: origin, in: context.screens) else {
            return nil
        }
        if case let .display(id) = context.screenChoice, let chosen = context.screens.first(where: { $0.id == id }), chosen != saved {
            return clamp(moved(frame, from: saved, to: chosen), on: chosen)
        }
        return clamp(frame, on: saved)
    }

    /// `frame` at the same offset from `target`'s visible top-left corner as from `source`'s.
    private static func moved(_ frame: CGRect, from source: ScreenInfo, to target: ScreenInfo) -> CGRect {
        let left = frame.minX - source.visibleFrame.minX
        let top = source.visibleFrame.maxY - frame.maxY
        return CGRect(
            x: target.visibleFrame.minX + left,
            y: target.visibleFrame.maxY - top - frame.height,
            width: frame.width,
            height: frame.height
        )
    }

    // MARK: Screens

    /// `.display(id)`, else (also when that display is gone) the screen with the mouse.
    static func chosenScreen(_ context: PlacementContext) -> ScreenInfo? {
        if case let .display(id) = context.screenChoice, let screen = context.screens.first(where: { $0.id == id }) {
            return screen
        }
        return screen(containing: context.mouse, in: context.screens) ?? nearestScreen(to: context.mouse, in: context.screens)
    }

    /// The first screen whose frame contains `point`, edges included.
    static func screen(containing point: CGPoint, in screens: [ScreenInfo]) -> ScreenInfo? {
        screens.first { $0.frame.minX <= point.x && point.x <= $0.frame.maxX && $0.frame.minY <= point.y && point.y <= $0.frame.maxY }
    }

    static func nearestScreen(to point: CGPoint, in screens: [ScreenInfo]) -> ScreenInfo? {
        screens.min { distance(from: point, to: $0.frame) < distance(from: point, to: $1.frame) }
    }

    private static func distance(from point: CGPoint, to rect: CGRect) -> CGFloat {
        let horizontal = max(rect.minX - point.x, 0, point.x - rect.maxX)
        let vertical = max(rect.minY - point.y, 0, point.y - rect.maxY)
        return horizontal * horizontal + vertical * vertical
    }

    // MARK: Clamping (F-12 AC2, EC-14)

    private static func clamp(_ frame: CGRect, anchor: CGPoint, screens: [ScreenInfo]) -> CGRect {
        guard let screen = screen(containing: anchor, in: screens) ?? nearestScreen(to: anchor, in: screens) else { return frame }
        return clamp(frame, on: screen)
    }

    /// Shrinks `frame` to the screen's visible frame, then shifts it fully inside.
    static func clamp(_ frame: CGRect, on screen: ScreenInfo) -> CGRect {
        let visible = screen.visibleFrame
        let width = min(frame.width, visible.width)
        let height = min(frame.height, visible.height)
        let originX = min(max(frame.minX, visible.minX), visible.maxX - width)
        let originY = min(max(frame.minY, visible.minY), visible.maxY - height)
        return CGRect(x: originX, y: originY, width: width, height: height)
    }

    private static func centred(_ size: CGSize, at centre: CGPoint) -> CGRect {
        CGRect(x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height)
    }
}
