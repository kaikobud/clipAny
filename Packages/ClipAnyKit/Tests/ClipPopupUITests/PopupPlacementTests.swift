import ClipSettings
import CoreGraphics
import Foundation
import Testing
@testable import ClipPopupUI

/// Synthetic displays in Cocoa global coordinates.
private enum Displays {
    /// 1440×900 primary display; menu bar 25 pt.
    static let main = ScreenInfo(
        id: 1,
        frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
        visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875)
    )
    /// 1920×1080 to the right of the main display; Dock 60 pt at its bottom.
    static let right = ScreenInfo(
        id: 2, frame: CGRect(x: 1440, y: 0, width: 1920, height: 1080), visibleFrame: CGRect(x: 1440, y: 60, width: 1920, height: 1020)
    )
    /// 1920×1080 above the main display (larger y in Cocoa coordinates).
    static let above = ScreenInfo(
        id: 3, frame: CGRect(x: -240, y: 900, width: 1920, height: 1080), visibleFrame: CGRect(x: -240, y: 900, width: 1920, height: 1055)
    )
}

private let size = CGSize(width: 450, height: 500)

private func frame(_ position: PopupPositionSetting, _ context: PlacementContext, size: CGSize = size) -> CGRect {
    PopupPlacement.frame(position: position, size: size, context: context)
}

/// `inner` lies entirely inside `outer`.
private func inside(_ inner: CGRect, _ outer: CGRect) -> Bool {
    outer.contains(inner) || outer.union(inner) == outer
}

struct PopupPlacementTests {
    /// F-11 AC1: top-left at the mouse (500, 500), within 20 pt.
    @Test func testCursorTopLeftWithin20pt() {
        let result = frame(.cursor, PlacementContext(mouse: CGPoint(x: 500, y: 500), screens: [Displays.main]))

        #expect(abs(result.minX - 500) <= 20)
        #expect(abs(result.maxY - 500) <= 20)
        #expect(result.size == size)
        #expect(inside(result, Displays.main.visibleFrame))
    }

    /// F-11 AC2, F-13 AC1: directly below the status item, centred on it.
    @Test func testMenuBarIconBelowStatusItem() {
        let item = CGRect(x: 1200, y: 875, width: 24, height: 25)
        let context = PlacementContext(mouse: CGPoint(x: 10, y: 10), screens: [Displays.main, Displays.right], statusItemFrame: item)

        let result = frame(.menuBarIcon, context)

        #expect(result.maxY == item.minY)
        #expect(result.midX == item.midX)
        #expect(inside(result, Displays.main.visibleFrame))
        // Near the right edge it is shifted left, still below the item, on the same display.
        let edgeItem = CGRect(x: 1400, y: 875, width: 24, height: 25)
        let shifted = frame(.menuBarIcon, PlacementContext(mouse: .zero, screens: [Displays.main], statusItemFrame: edgeItem))
        #expect(shifted.maxX == Displays.main.visibleFrame.maxX)
        #expect(shifted.maxY == edgeItem.minY)
    }

    /// F-11 AC3: centred on the front window's frame.
    @Test func testWindowCentre() {
        let window = CGRect(x: 100, y: 100, width: 800, height: 600)
        let context = PlacementContext(mouse: CGPoint(x: 2000, y: 500), screens: [Displays.main, Displays.right], frontWindowFrame: window)

        let result = frame(.windowCenter, context)

        #expect(result.midX == window.midX)
        #expect(result.midY == window.midY)
        // No front window: falls back to screen centre (of the screen with the mouse).
        let fallback = frame(.windowCenter, PlacementContext(mouse: CGPoint(x: 2000, y: 500), screens: [Displays.main, Displays.right]))
        #expect(fallback.midX == Displays.right.visibleFrame.midX)
        #expect(fallback.midY == Displays.right.visibleFrame.midY)
    }

    /// F-11 AC4: centred on the chosen screen.
    @Test func testScreenCentre() {
        let result = frame(.screenCenter, PlacementContext(mouse: CGPoint(x: 700, y: 400), screens: [Displays.main, Displays.right]))

        #expect(result.midX == Displays.main.visibleFrame.midX)
        #expect(result.midY == Displays.main.visibleFrame.midY)
        #expect(result.size == size)
    }

    /// F-12 AC1: "Active screen" follows the mouse to display 2.
    @Test func testScreenCentreActiveScreenFollowsMouse() {
        let result = frame(.screenCenter, PlacementContext(mouse: CGPoint(x: 2500, y: 300), screens: [Displays.main, Displays.right]))

        #expect(result.midX == Displays.right.visibleFrame.midX)
        #expect(result.midY == Displays.right.visibleFrame.midY)
    }

    /// F-12: a specific display, and a disconnected one falling back to the active screen.
    /// "Last position" with a specific display stays on that display: a position saved
    /// on another display moves to the same spot relative to the chosen one.
    @Test func testSpecificDisplayChoice() {
        let screens = [Displays.main, Displays.right]
        let chosen = frame(.screenCenter, PlacementContext(mouse: CGPoint(x: 100, y: 100), screens: screens, screenChoice: .display(2)))
        #expect(chosen.midX == Displays.right.visibleFrame.midX)
        #expect(chosen.midY == Displays.right.visibleFrame.midY)

        let gone = frame(.screenCenter, PlacementContext(mouse: CGPoint(x: 100, y: 100), screens: screens, screenChoice: .display(99)))
        #expect(gone.midX == Displays.main.visibleFrame.midX)

        // Saved on the main display, 100 pt from its left edge and 75 pt below its top.
        let savedOnMain = CGPoint(x: 100, y: Displays.main.visibleFrame.maxY - 75 - size.height)
        let onRight = frame(
            .lastPosition,
            PlacementContext(mouse: .zero, screens: screens, lastOrigin: savedOnMain, screenChoice: .display(2))
        )
        #expect(onRight.minX == Displays.right.visibleFrame.minX + 100)
        #expect(onRight.maxY == Displays.right.visibleFrame.maxY - 75)
        #expect(inside(onRight, Displays.right.visibleFrame))
        // Saved on the chosen display: exactly there.
        let onChosen = frame(
            .lastPosition,
            PlacementContext(mouse: .zero, screens: screens, lastOrigin: CGPoint(x: 1600, y: 200), screenChoice: .display(2))
        )
        #expect(onChosen.origin == CGPoint(x: 1600, y: 200))
        // A move to a display where the popup doesn't fit is clamped onto it (EC-14).
        let nearEdge = CGPoint(x: 1300, y: 100)
        let clamped = frame(
            .lastPosition,
            PlacementContext(mouse: .zero, screens: [Displays.right, Displays.main], lastOrigin: nearEdge, screenChoice: .display(2))
        )
        #expect(inside(clamped, Displays.right.visibleFrame))
    }

    /// F-12, EC-14: a chosen display that was disconnected falls back to the active
    /// screen (the one with the mouse), for "Screen centre" and "Last position".
    @Test func testDisconnectedDisplayFallsBackToActive() {
        let screens = [Displays.main, Displays.right]
        let mouseOnRight = CGPoint(x: 2500, y: 300)
        let centre = frame(.screenCenter, PlacementContext(mouse: mouseOnRight, screens: screens, screenChoice: .display(3)))
        #expect(centre.midX == Displays.right.visibleFrame.midX)
        #expect(centre.midY == Displays.right.visibleFrame.midY)
        #expect(PopupPlacement.chosenScreen(PlacementContext(mouse: mouseOnRight, screens: screens, screenChoice: .display(3))) == Displays
            .right)

        // Last position: the saved spot, as with "Active screen" …
        let saved = frame(
            .lastPosition,
            PlacementContext(mouse: mouseOnRight, screens: screens, lastOrigin: CGPoint(x: 200, y: 100), screenChoice: .display(3))
        )
        #expect(saved.origin == CGPoint(x: 200, y: 100))
        // … and with the saved spot gone too (it was on the missing display), the
        // centre of the active screen.
        let both = frame(
            .lastPosition,
            PlacementContext(mouse: mouseOnRight, screens: screens, lastOrigin: CGPoint(x: -500, y: 2500), screenChoice: .display(3))
        )
        #expect(both == centre)
        // No display at all (screens not known yet): at the mouse, never a crash.
        let none = frame(.screenCenter, PlacementContext(mouse: mouseOnRight, screens: [], screenChoice: .display(3)))
        #expect(none.minX == mouseOnRight.x)
    }

    /// EC-15: "Menu bar icon" falls back to the cursor when the status item is hidden
    /// or off every screen (an auto-hidden menu bar).
    @Test func testMenuBarFallsBackToCursorWhenHidden() {
        let mouse = CGPoint(x: 600, y: 700)
        let cursor = frame(.cursor, PlacementContext(mouse: mouse, screens: [Displays.main]))

        let hidden = frame(.menuBarIcon, PlacementContext(mouse: mouse, screens: [Displays.main], statusItemFrame: nil))
        let offscreen = frame(
            .menuBarIcon,
            PlacementContext(mouse: mouse, screens: [Displays.main], statusItemFrame: CGRect(x: 1200, y: 5000, width: 24, height: 25))
        )

        #expect(hidden == cursor)
        #expect(offscreen == cursor)
    }

    /// F-12 AC2, EC-14: the mouse 5 pt from display 1's right edge, next to display 2:
    /// the popup lies entirely within display 1.
    @Test func testClampedNearRightEdgeStaysOnDisplay1() {
        let context = PlacementContext(mouse: CGPoint(x: 1435, y: 600), screens: [Displays.main, Displays.right])

        let result = frame(.cursor, context)

        #expect(inside(result, Displays.main.visibleFrame))
        #expect(!result.intersects(Displays.right.frame))
        #expect(result.maxX == 1440)
        #expect(result.maxY == 600)
    }

    /// EC-14: a display above the main one, and the top and bottom edges.
    @Test func testDisplayAboveMain() {
        let screens = [Displays.main, Displays.above]

        let onAbove = frame(.cursor, PlacementContext(mouse: CGPoint(x: 100, y: 1500), screens: screens))
        #expect(inside(onAbove, Displays.above.visibleFrame))
        #expect(onAbove.origin == CGPoint(x: 100, y: 1000))

        // Mouse low on the upper display: pushed up so it doesn't spill onto the main one.
        let low = frame(.cursor, PlacementContext(mouse: CGPoint(x: 100, y: 950), screens: screens))
        #expect(inside(low, Displays.above.visibleFrame))
        #expect(low.minY == Displays.above.visibleFrame.minY)

        // Mouse at the very top of the upper display: below its menu bar.
        let top = frame(.cursor, PlacementContext(mouse: CGPoint(x: 1600, y: 1980), screens: screens))
        #expect(inside(top, Displays.above.visibleFrame))
        #expect(top.maxY == Displays.above.visibleFrame.maxY)
        #expect(top.maxX == Displays.above.visibleFrame.maxX)

        let centred = frame(.screenCenter, PlacementContext(mouse: CGPoint(x: 0, y: 1200), screens: screens))
        #expect(centred.midY == Displays.above.visibleFrame.midY)
    }

    /// A popup larger than the display shrinks to its visible frame.
    @Test func testOversizedPopupShrinksToVisibleFrame() {
        let result = frame(
            .cursor,
            PlacementContext(mouse: CGPoint(x: 10, y: 10), screens: [Displays.main]),
            size: CGSize(width: 3000, height: 2000)
        )

        #expect(result == Displays.main.visibleFrame)
    }

    /// A mouse outside every screen (between displays) uses the nearest one.
    @Test func testMouseOffScreensUsesNearestScreen() {
        let result = frame(.cursor, PlacementContext(mouse: CGPoint(x: 1500, y: 2000), screens: [Displays.main, Displays.right]))
        #expect(inside(result, Displays.right.visibleFrame))
        #expect(frame(.cursor, PlacementContext(mouse: CGPoint(x: 5, y: 5), screens: [])).size == size)
    }

    /// F-11 AC5: the saved origin, while it is on a screen; else screen centre. With
    /// "Active screen" the popup comes back exactly where it was left, even when the
    /// mouse is on another display now.
    @Test func testLastPositionRestored() {
        let screens = [Displays.main, Displays.right]
        let saved = frame(.lastPosition, PlacementContext(mouse: .zero, screens: screens, lastOrigin: CGPoint(x: 1600, y: 200)))
        #expect(saved.origin == CGPoint(x: 1600, y: 200))

        let gone = frame(
            .lastPosition,
            PlacementContext(mouse: CGPoint(x: 10, y: 10), screens: screens, lastOrigin: CGPoint(x: 9000, y: 9000))
        )
        #expect(gone.midX == Displays.main.visibleFrame.midX)
        let none = frame(.lastPosition, PlacementContext(mouse: CGPoint(x: 10, y: 10), screens: screens))
        #expect(none == gone)
    }

    /// `kCGWindowBounds` (top-left origin, y down) → Cocoa (bottom-left, y up), and
    /// the front layer-0 window of the right process.
    @Test @MainActor func testCGWindowBoundsConversion() {
        let bounds = CGRect(x: 100, y: 50, width: 800, height: 600)
        #expect(FrontWindowProvider.cocoaFrame(fromCGWindowBounds: bounds, primaryScreenHeight: 900) == CGRect(
            x: 100,
            y: 250,
            width: 800,
            height: 600
        ))
        // A window on a display above the main one has a negative CG y.
        let upper = CGRect(x: 0, y: -1000, width: 400, height: 300)
        #expect(FrontWindowProvider.cocoaFrame(fromCGWindowBounds: upper, primaryScreenHeight: 900).minY == 1600)

        func entry(pid: Int32, layer: Int, bounds: CGRect) -> [String: Any] {
            [
                kCGWindowOwnerPID as String: NSNumber(value: pid),
                kCGWindowLayer as String: NSNumber(value: layer),
                kCGWindowBounds as String: bounds.dictionaryRepresentation as NSDictionary,
            ]
        }
        let list = [
            entry(pid: 7, layer: 0, bounds: CGRect(x: 0, y: 0, width: 50, height: 50)),
            entry(pid: 42, layer: 25, bounds: CGRect(x: 0, y: 0, width: 30, height: 30)),
            entry(pid: 42, layer: 0, bounds: .zero),
            entry(pid: 42, layer: 0, bounds: bounds),
            entry(pid: 42, layer: 0, bounds: CGRect(x: 5, y: 5, width: 10, height: 10)),
        ]
        let provider = FrontWindowProvider(windowList: { list }, primaryScreenHeight: { 900 })
        #expect(provider.frontWindowFrame(processID: 42) == CGRect(x: 100, y: 250, width: 800, height: 600))
        #expect(provider.frontWindowFrame(processID: 99) == nil)
        #expect(FrontWindowProvider(windowList: { list }, primaryScreenHeight: { nil }).frontWindowFrame(processID: 42) == nil)
    }

    @Test @MainActor func testSystemProvidersAreReadable() {
        let screens = SystemScreenProvider()
        _ = screens.snapshot()
        _ = screens.mouseLocation()
        _ = FrontWindowProvider().frontWindowFrame(processID: ProcessInfo.processInfo.processIdentifier)
    }
}
