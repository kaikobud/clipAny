import AppKit
import ClipPopupUI
import Testing

/// ADR-0006 panel behaviour, inside the app (a real window server and NSApp).
@MainActor
@Suite(.serialized)
struct PopupPanelTests {
    private func shownPanel() -> PopupPanel {
        let panel = PopupPanel(contentRect: NSRect(x: 200, y: 200, width: 300, height: 200))
        panel.orderFrontRegardless()
        panel.makeKey()
        return panel
    }

    /// Lets the deferred resign-key decision run.
    private func settle() async {
        for _ in 0 ..< 20 {
            await Task.yield()
        }
    }

    @Test func testPanelIsNonActivatingAndCanBecomeKey() {
        let panel = shownPanel()
        defer { panel.orderOut(nil) }

        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.styleMask.contains(.resizable))
        #expect(panel.isFloatingPanel)
        #expect(panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
        #expect(!panel.hidesOnDeactivate)
        #expect(!panel.becomesKeyOnlyIfNeeded)
        #expect(panel.isKeyWindow)
        #expect(panel.isVisible)
        #expect(panel.accessibilityLabel()?.isEmpty == false)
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

    /// EC-16: key focus moving to the popup's own child panel (or another of
    /// clipAny's windows) does not close it; leaving for another app does.
    @Test func testDoesNotCloseWhenOwnChildPanelBecomesKey() async {
        let panel = shownPanel()
        defer { panel.orderOut(nil) }
        var closeRequests = 0
        panel.resignKeyHandler = { closeRequests += 1 }
        let child = PopupPanel(contentRect: NSRect(x: 520, y: 200, width: 200, height: 200))
        panel.addChildWindow(child, ordered: .above)
        defer {
            panel.removeChildWindow(child)
            child.orderOut(nil)
        }

        child.makeKey()
        await settle()

        #expect(child.isKeyWindow)
        #expect(!panel.isKeyWindow)
        #expect(closeRequests == 0)
        #expect(panel.shouldCloseOnResignKey(newKeyWindow: child) == false)
        // Another of clipAny's windows (e.g. Settings).
        let settings = NSWindow(contentRect: .zero, styleMask: .titled, backing: .buffered, defer: true)
        #expect(panel.shouldCloseOnResignKey(newKeyWindow: settings) == false)
        // Key focus left clipAny (another app's window is key: none of ours is).
        #expect(panel.shouldCloseOnResignKey(newKeyWindow: nil))
        // A window that isn't clipAny's.
        panel.isOwnWindow = { _ in false }
        #expect(panel.shouldCloseOnResignKey(newKeyWindow: settings))
        // Never once it is hidden.
        panel.orderOut(nil)
        #expect(panel.shouldCloseOnResignKey(newKeyWindow: nil) == false)
    }

    /// F-34 AC1: showing and closing the popup never touches the pasteboard.
    @Test func testCloseDoesNotChangePasteboard() async {
        let before = NSPasteboard.general.changeCount
        let panel = shownPanel()
        await settle()

        panel.orderOut(nil)
        await settle()

        #expect(NSPasteboard.general.changeCount == before)
        #expect(!panel.isVisible)
    }

    /// Key-downs reach the injected handler first; a handled key stops there.
    @Test func testKeyDownsFunnelIntoHandler() throws {
        let panel = shownPanel()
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

        #expect(received == [53, 18])
        #expect(flags == [.shift])
    }
}
