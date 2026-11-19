import AppKit
import Carbon.HIToolbox
import ClipPopupUI
import ClipSettings
import Foundation
import Testing
@testable import ClipAnyApp

/// The preview panel beside the popup (F-31, ADR-0006, EC-16), with real windows.
@MainActor
@Suite(.serialized)
struct PreviewPanelTests {
    private let suiteName = "test-\(UUID().uuidString)"

    private func makeController(reduceMotion: Bool = true) -> PreviewPanelController {
        let settings = SettingsStore(defaults: UserDefaults(suiteName: suiteName) ?? UserDefaults())
        let model = PreviewModel(reader: FakeHistory(), settings: settings, clock: ManualClock())
        return PreviewPanelController(model: model, reduceMotion: { reduceMotion })
    }

    private func popup(at frame: NSRect) -> PopupPanel {
        let panel = PopupPanel(contentRect: frame)
        panel.setFrame(frame, display: false)
        panel.orderFrontRegardless()
        return panel
    }

    /// Waits, with real sleeps so the run loop handles window-server events, until
    /// `condition` holds or 2 s pass.
    private func waitForWindowServer(_ condition: () -> Bool) async {
        for _ in 0 ..< 200 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    /// The preview is a child panel beside the popup, on the side that fits: right
    /// when there is room, else left (near the right edge), else the roomier side. It
    /// is borderless (no window buttons), never key, and goes away with `hide()`.
    @Test func testChildPanelPlacedOnFittingSide() throws {
        expectPurePlacementPicksTheFittingSide()

        // Real windows: a popup near the right edge of the main screen.
        let screen = try #require(NSScreen.main?.visibleFrame)
        let popup = popup(at: NSRect(x: screen.maxX - 460, y: screen.minY + 50, width: 450, height: 400))
        defer { popup.orderOut(nil) }
        let controller = makeController()
        defer { controller.hide() }

        controller.show(beside: popup)

        let preview = controller.panel
        #expect(controller.side == .left)
        #expect(preview.isVisible)
        #expect(preview.parent === popup)
        #expect(popup.childWindows?.contains(preview) == true)
        #expect(preview.frame.maxX <= popup.frame.minX)
        #expect(screen.contains(preview.frame))
        #expect(preview.styleMask.contains(.borderless))
        #expect(preview.styleMask.contains(.nonactivatingPanel))
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            #expect(preview.standardWindowButton(type) == nil, "no \(type.rawValue) button")
        }
        #expect(!preview.canBecomeKey)
        #expect(!preview.canBecomeMain)
        #expect(preview.level == popup.level)
        #expect(preview.accessibilityLabel()?.isEmpty == false)

        // On the left edge it goes to the right.
        popup.setFrameOrigin(NSPoint(x: screen.minX + 10, y: screen.minY + 50))
        controller.show(beside: popup)
        #expect(controller.side == .right)
        #expect(preview.frame.minX >= popup.frame.maxX)

        controller.hide()
        #expect(!preview.isVisible)
        #expect(preview.parent == nil)
        #expect(popup.childWindows?.contains(preview) != true)
    }

    /// `PreviewPlacement` on a synthetic 1440×875 visible frame.
    private func expectPurePlacementPicksTheFittingSide() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)
        let width = PreviewPlacement.preferredWidth
        let leftPopup = CGRect(x: 100, y: 200, width: 450, height: 500)
        let right = PreviewPlacement.frame(beside: leftPopup, in: visible)
        #expect(right.side == .right)
        #expect(right.frame.minX == leftPopup.maxX + PreviewPlacement.gap)
        #expect(right.frame.maxY == leftPopup.maxY)
        #expect(right.frame.height == leftPopup.height)
        #expect(right.frame.width == width)
        let edgePopup = CGRect(x: 1440 - 450 - 10, y: 200, width: 450, height: 500)
        let left = PreviewPlacement.frame(beside: edgePopup, in: visible)
        #expect(left.side == .left)
        #expect(left.frame.maxX == edgePopup.minX - PreviewPlacement.gap)
        #expect(visible.contains(left.frame))
        // Neither side fits: the roomier side, narrowed but on screen.
        let wide = CGRect(x: 300, y: 100, width: 900, height: 600)
        let squeezed = PreviewPlacement.frame(beside: wide, in: visible)
        #expect(squeezed.side == .left)
        #expect(squeezed.frame.width >= PreviewPlacement.minimumWidth)
        #expect(visible.contains(squeezed.frame))
        // A popup taller than its room is kept inside the visible frame.
        let high = PreviewPlacement.frame(beside: CGRect(x: 100, y: 500, width: 450, height: 500), in: visible)
        #expect(high.frame.maxY <= visible.maxY)
    }

    /// F-31 AC4 through the composed app: ⌃Space in the popup shows the preview panel
    /// beside it with the selected item's text; ⌃Space again, or closing the popup,
    /// hides it.
    @Test func testControlSpaceShowsPreviewBesidePopup() async {
        let harness = EnvironmentHarness()
        await harness.start()
        harness.environment.settings.previewAutoOpen = false
        await harness.copy("preview me")
        await harness.openPopup()
        let preview = harness.popup.preview

        #expect(harness.pressKey(UInt16(kVK_Space), " ", modifiers: .control))
        await harness.waitUntil { harness.environment.viewModel.preview.body != nil }
        #expect(preview.isShown)
        #expect(preview.panel.parent === harness.popup.panel)
        #expect(harness.environment.viewModel.preview.body == .text("preview me", truncated: false))
        #expect(harness.popup.isOpen, "the popup stays open (EC-16)")

        #expect(harness.pressKey(UInt16(kVK_Space), " ", modifiers: .control))
        #expect(!preview.isShown)

        #expect(harness.pressKey(UInt16(kVK_Space), " ", modifiers: .control))
        #expect(preview.isShown)
        harness.popup.close(reason: .escape)
        #expect(!preview.isShown)
        #expect(preview.panel.parent == nil)
        await harness.tearDown()
    }

    /// EC-16: showing the preview never takes key focus from the popup.
    @Test(.enabled(if: InteractiveSession.canBecomeKey, "needs an unlocked GUI session to grant key status"))
    func testPreviewNeverTakesKeyFocus() async throws {
        let screen = try #require(NSScreen.main?.visibleFrame)
        let popup = popup(at: NSRect(x: screen.minX + 50, y: screen.minY + 50, width: 450, height: 400))
        defer { popup.orderOut(nil) }
        popup.makeKey()
        await waitForWindowServer { popup.isKeyWindow }
        let controller = makeController(reduceMotion: false)
        defer { controller.hide() }

        controller.show(beside: popup)
        controller.panel.makeKey()
        await waitForWindowServer { controller.panel.isKeyWindow }

        #expect(popup.isKeyWindow)
        #expect(!controller.panel.isKeyWindow)
    }

    /// F-29 AC2 through the composed app: editing a text pin lets the preview take
    /// the keyboard (for its editor) while the popup stays open; Cancel gives it back
    /// to the popup. Without editing the preview can't become key (EC-16).
    @Test func testEditingPinLetsPreviewTakeKeyFocus() async throws {
        let harness = EnvironmentHarness()
        await harness.start()
        harness.environment.settings.previewAutoOpen = false
        await harness.copy("pin me")
        let id = try #require(harness.environment.viewModel.rows.first?.id)
        _ = try await harness.environment.history.pin(id)
        await harness.waitUntil { harness.environment.viewModel.rows.first?.isPinned == true }
        await harness.openPopup()
        let model = harness.environment.viewModel.preview
        let panel = harness.popup.preview.panel

        #expect(harness.pressKey(UInt16(kVK_Space), " ", modifiers: .control))
        await harness.waitUntil { model.canEdit }
        #expect(!panel.canBecomeKey)
        model.beginEditing()
        #expect(model.isEditing)
        #expect(panel.canBecomeKey)
        if InteractiveSession.canBecomeKey {
            await waitForWindowServer { panel.isKeyWindow }
            #expect(panel.isKeyWindow)
        }
        // Focus moving to the preview (one of the popup's own windows) keeps it open:
        // let the panels' deferred resign-key checks run.
        for _ in 0 ..< 10 {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(harness.popup.isOpen)

        model.cancelEditing()
        #expect(!panel.canBecomeKey)
        if InteractiveSession.canBecomeKey {
            await waitForWindowServer { harness.popup.panel.isKeyWindow }
            #expect(harness.popup.panel.isKeyWindow)
        }
        #expect(harness.popup.isOpen)
        #expect(harness.popup.preview.isShown)
        await harness.tearDown()
    }

    /// NFR-14: Reduce Motion turns the slide-out off; the panel is placed at once.
    @Test func testReduceMotionPlacesWithoutSliding() throws {
        #expect(PreviewPanelController.slideDuration(reduceMotion: true) == 0)
        #expect(PreviewPanelController.slideDuration(reduceMotion: false) > 0)
        let screen = try #require(NSScreen.main?.visibleFrame)
        let popup = popup(at: NSRect(x: screen.minX + 20, y: screen.minY + 40, width: 450, height: 400))
        defer { popup.orderOut(nil) }
        let controller = makeController(reduceMotion: true)
        defer { controller.hide() }

        controller.show(beside: popup)

        let expected = PreviewPlacement.frame(beside: popup.frame, in: popup.screen?.visibleFrame ?? screen).frame
        #expect(controller.panel.frame == expected)
    }
}
