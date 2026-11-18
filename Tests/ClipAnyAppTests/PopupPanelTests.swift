import AppKit
import ClipPopupUI
import CoreGraphics
import Testing

/// Whether the window server can grant key status: an unlocked GUI session on the
/// console. While the screen is locked, no app's window becomes key.
enum InteractiveSession {
    static var canBecomeKey: Bool {
        guard let info = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return (info["CGSSessionScreenIsLocked"] as? Bool) != true && (info["kCGSSessionOnConsoleKey"] as? Bool) == true
    }
}

/// ADR-0006 panel behaviour, inside the app (a real window server and NSApp).
@MainActor
@Suite(.serialized)
struct PopupPanelTests {
    private func orderedFrontPanel() -> PopupPanel {
        let panel = PopupPanel(contentRect: NSRect(x: 200, y: 200, width: 300, height: 200))
        panel.orderFrontRegardless()
        return panel
    }

    /// Lets deferred main-actor work (the resign-key decision) run.
    private func settle() async {
        for _ in 0 ..< 20 {
            await Task.yield()
        }
    }

    /// Waits, with real sleeps so the run loop handles window-server events, until
    /// `condition` holds or 2 s pass.
    private func waitForWindowServer(_ condition: () -> Bool) async {
        for _ in 0 ..< 200 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func testPanelIsNonActivatingAndCanBecomeKey() {
        let panel = orderedFrontPanel()
        defer { panel.orderOut(nil) }

        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.styleMask.contains(.resizable))
        #expect(panel.isFloatingPanel)
        #expect(panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
        #expect(!panel.hidesOnDeactivate)
        #expect(!panel.becomesKeyOnlyIfNeeded)
        #expect(panel.isVisible)
        #expect(panel.accessibilityLabel()?.isEmpty == false)
    }

    /// The shown panel really takes key focus (needs an unlocked GUI session).
    @Test(.enabled(if: InteractiveSession.canBecomeKey, "needs an unlocked GUI session to grant key status"))
    func testShownPanelBecomesKey() async {
        let panel = orderedFrontPanel()
        defer { panel.orderOut(nil) }

        panel.makeKey()
        await waitForWindowServer { panel.isKeyWindow }

        #expect(panel.isKeyWindow)
    }

    /// EC-15: every Space and over full-screen apps.
    @Test func testCollectionBehaviorJoinsAllSpacesAndFullScreen() {
        let panel = PopupPanel()
        #expect(panel.collectionBehavior.contains(.canJoinAllSpaces))
        #expect(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        #expect(panel.collectionBehavior.contains(.transient))
        #expect(panel.collectionBehavior.contains(.ignoresCycle))
    }

    /// EC-27: above floating panels and the status bar.
    @Test func testLevelIsPopUpMenu() {
        let panel = PopupPanel()
        #expect(panel.level == .popUpMenu)
        #expect(panel.level > .floating)
        #expect(panel.level > .statusBar)
    }

    /// ADR-0006: hidden title bar. No close, minimise or zoom buttons, no zoom or
    /// full screen; still resizable by its edges (F-49).
    @Test func testStandardWindowButtonsHidden() {
        let panel = orderedFrontPanel()
        defer { panel.orderOut(nil) }

        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            let button = panel.standardWindowButton(type)
            #expect(button == nil || button?.isHidden == true, "\(type.rawValue) must not show")
        }
        #expect(!panel.isZoomable)
        let frame = panel.frame
        panel.zoom(nil)
        panel.performZoom(nil)
        #expect(panel.frame == frame, "zooming (e.g. a title-bar double-click) does nothing")
        #expect(!panel.collectionBehavior.contains(.fullScreenPrimary))
        #expect(!panel.styleMask.contains(.fullScreen))
        #expect(panel.styleMask.contains(.resizable))
    }

    /// EC-16: the real resign-key path. Key focus moving to the popup's own child
    /// panel or another of clipAny's windows does not request a close; leaving
    /// clipAny does. The new key window is injected, so this runs in any session.
    @Test func testDoesNotCloseWhenOwnChildPanelBecomesKey() async {
        let panel = orderedFrontPanel()
        defer { panel.orderOut(nil) }
        var closeRequests = 0
        panel.resignKeyHandler = { closeRequests += 1 }
        let child = PopupPanel(contentRect: NSRect(x: 520, y: 200, width: 200, height: 200))
        panel.addChildWindow(child, ordered: .above)
        defer {
            panel.removeChildWindow(child)
            child.orderOut(nil)
        }
        let settings = NSWindow(contentRect: .zero, styleMask: .titled, backing: .buffered, defer: true)

        panel.currentKeyWindow = { child }
        panel.resignKey()
        await settle()
        #expect(closeRequests == 0)

        panel.currentKeyWindow = { settings }
        panel.resignKey()
        await settle()
        #expect(closeRequests == 0)

        // Key focus left clipAny: no key window of ours.
        panel.currentKeyWindow = { nil }
        panel.resignKey()
        await settle()
        #expect(closeRequests == 1)

        // A key window that isn't clipAny's.
        panel.isOwnWindow = { _ in false }
        #expect(panel.shouldCloseOnResignKey(newKeyWindow: settings))
        #expect(panel.shouldCloseOnResignKey(newKeyWindow: child) == false)
        // Never once it is hidden.
        panel.orderOut(nil)
        #expect(panel.shouldCloseOnResignKey(newKeyWindow: nil) == false)
    }

    /// EC-16 end to end: a real child panel takes key focus from the shown popup and
    /// no close is requested (needs an unlocked GUI session).
    @Test(.enabled(if: InteractiveSession.canBecomeKey, "needs an unlocked GUI session to grant key status"))
    func testChildPanelTakingKeyFocusDoesNotRequestClose() async {
        let panel = orderedFrontPanel()
        defer { panel.orderOut(nil) }
        var closeRequests = 0
        panel.resignKeyHandler = { closeRequests += 1 }
        let child = PopupPanel(contentRect: NSRect(x: 520, y: 200, width: 200, height: 200))
        panel.addChildWindow(child, ordered: .above)
        defer {
            panel.removeChildWindow(child)
            child.orderOut(nil)
        }
        panel.makeKey()
        await waitForWindowServer { panel.isKeyWindow }

        child.makeKey()
        await waitForWindowServer { child.isKeyWindow }
        await settle()

        #expect(child.isKeyWindow)
        #expect(!panel.isKeyWindow)
        #expect(closeRequests == 0)
    }

    /// F-34 AC1: showing and closing the popup never touches the pasteboard.
    @Test func testCloseDoesNotChangePasteboard() async {
        let before = NSPasteboard.general.changeCount
        let panel = orderedFrontPanel()
        panel.makeKey()
        await settle()

        panel.orderOut(nil)
        await settle()

        #expect(NSPasteboard.general.changeCount == before)
        #expect(!panel.isVisible)
    }

    /// Key-downs reach the injected handler first; a handled key stops there, an
    /// unhandled one is dispatched and then reported (`keyDownDispatchedHandler`).
    @Test func testKeyDownsFunnelIntoHandler() throws {
        let panel = orderedFrontPanel()
        defer { panel.orderOut(nil) }
        var received: [UInt16] = []
        panel.keyDownHandler = { event in
            received.append(event.keyCode)
            return true
        }
        var flags: [NSEvent.ModifierFlags] = []
        panel.flagsChangedHandler = { flags.append($0.modifierFlags.intersection(.deviceIndependentFlagsMask)) }

        let escape = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
            context: nil, characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53
        ))
        panel.sendEvent(escape)
        let commandOne = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: panel.windowNumber,
            context: nil, characters: "1", charactersIgnoringModifiers: "1", isARepeat: false, keyCode: 18
        ))
        #expect(panel.performKeyEquivalent(with: commandOne))
        let shiftDown = try #require(NSEvent.keyEvent(
            with: .flagsChanged, location: .zero, modifierFlags: .shift, timestamp: 0, windowNumber: panel.windowNumber,
            context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 56
        ))
        panel.sendEvent(shiftDown)
        var dispatched = 0
        panel.keyDownDispatchedHandler = { dispatched += 1 }
        panel.sendEvent(escape)
        #expect(dispatched == 0, "a handled key stops at the handler")

        // An unhandled key reaches the responders (the search field, EC-21), then the hook.
        panel.keyDownHandler = { _ in false }
        let letter = try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
            context: nil, characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0
        ))
        panel.sendEvent(letter)

        #expect(received == [53, 18, 53])
        #expect(flags == [.shift])
        #expect(dispatched == 1)
    }
}
