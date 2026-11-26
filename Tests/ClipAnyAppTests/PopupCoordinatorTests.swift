import AppKit
import Carbon.HIToolbox
import ClipPopupUI
import ClipShared
import Testing
@testable import ClipAnyApp

/// Hotkey and status item → popup, actions → Paster and store, ⌘, → Settings (T-038).
@MainActor
@Suite(.serialized)
struct PopupCoordinatorTests {
    /// F-08 AC1, AC2: the hotkey opens the popup; pressing it again closes it.
    @Test func testHotkeyTogglesPopup() async {
        let harness = EnvironmentHarness()
        await harness.start()

        harness.registry.press(.togglePopup)
        await harness.waitUntil { harness.popup.isOpen }
        #expect(harness.popup.isOpen)

        harness.registry.press(.togglePopup)
        await harness.waitUntil { !harness.popup.isOpen }
        #expect(!harness.popup.isOpen)
        await harness.tearDown()
    }

    /// F-09 AC1, AC2 through the composed app: holding ⇧⌘ and pressing the hotkey three
    /// times opens the popup with item 3 selected; releasing ⇧⌘ (the panel's
    /// `flagsChanged`) copies item 3 and closes the popup.
    @Test func testHistoryCyclingCommitsThirdItemOnRelease() async throws {
        let harness = EnvironmentHarness()
        await harness.start()
        for text in ["one", "two", "three"] {
            await harness.copy(text)
        }
        #expect(harness.titles == ["three", "two", "one"])

        harness.heldModifiers = [.shift, .command]
        harness.registry.press(.togglePopup)
        await harness.waitUntil { harness.popup.isOpen && harness.selectedTitle == "three" }
        harness.registry.press(.togglePopup)
        await harness.waitUntil { harness.selectedTitle == "two" }
        harness.registry.press(.togglePopup)
        await harness.waitUntil { harness.selectedTitle == "one" }
        #expect(harness.popup.isOpen)
        #expect(harness.selectedTitle == "one")

        #expect(harness.holdModifiers(.command)) // ⇧ released first: still cycling
        #expect(harness.popup.isOpen)
        #expect(harness.holdModifiers([]))
        await harness.waitUntil { !harness.popup.isOpen && harness.environment.popupCoordinator.lastOutcome != nil }

        #expect(!harness.popup.isOpen)
        #expect(harness.environment.popupCoordinator.lastOutcome == .copied)
        let written = try #require(harness.pasteboard.writes.last)
        #expect(written.flatMap(\.self).contains { $0.data == Data("one".utf8) })

        // One press and a release: the popup stays open; the next press closes it (F-08 AC2).
        harness.heldModifiers = [.shift, .command]
        harness.registry.press(.togglePopup)
        await harness.waitUntil { harness.popup.isOpen }
        harness.holdModifiers([])
        #expect(harness.popup.isOpen)
        harness.registry.press(.togglePopup)
        await harness.waitUntil { !harness.popup.isOpen }
        #expect(!harness.popup.isOpen)
        #expect(harness.pasteboard.writes.count == 1)
        await harness.tearDown()
    }

    /// F-26, F-28 AC1 through the composed app and the real store: ⌥P pins the
    /// selected item with a key the store chose; ⌘ + that key copies the pin and
    /// closes the popup, while the bare key goes to the search field (AC5).
    @Test func testPinChordCopiesStoreAssignedPin() async throws {
        let harness = EnvironmentHarness()
        await harness.start()
        await harness.copy("home address")
        await harness.copy("newest")
        await harness.openPopup()
        #expect(harness.pressKey(UInt16(kVK_DownArrow), "\u{F701}"))
        #expect(harness.pressKey(UInt16(kVK_ANSI_P), "p", modifiers: .option))
        await harness.waitUntil { harness.environment.viewModel.rows.first?.isPinned == true }
        let pin = try #require(harness.environment.viewModel.rows.first)
        let key = try #require(pin.pinKey, "the store assigned a key")
        #expect(pin.title == "home address")
        #expect(PinKey.allowed.contains(key))

        let character = key.rawValue.lowercased()
        #expect(!harness.pressKey(0, character), "the bare key is typed into the query (F-28 AC5)")
        #expect(harness.pressKey(0, character, modifiers: .command))
        await harness.waitUntil { !harness.popup.isOpen && harness.environment.popupCoordinator.lastOutcome != nil }

        #expect(harness.environment.popupCoordinator.lastOutcome == .copied)
        let written = try #require(harness.pasteboard.writes.last)
        #expect(written.flatMap(\.self).contains { $0.data == Data("home address".utf8) })
        await harness.tearDown()
    }

    /// F-13 AC1: a click on the icon opens the popup directly below it, centred.
    @Test func testStatusClickOpensAnchoredPopup() async {
        let harness = EnvironmentHarness()
        await harness.start()
        // The panel is a real window, which AppKit keeps on the real display: the anchor
        // is no higher than that display's visible top (CI's display is smaller, T-116).
        let top = min(875, NSScreen.screens.first?.visibleFrame.maxY ?? 875)
        let anchor = CGRect(x: 700, y: top, width: 30, height: 25)

        harness.environment.popupCoordinator.statusItemPrimaryClick(anchor: anchor)

        #expect(harness.popup.isOpen)
        let frame = harness.popup.panel.frame
        #expect(abs(frame.maxY - anchor.minY) < 1)
        #expect(abs(frame.midX - anchor.midX) < 1)

        // The icon's own click handler goes the same way (and toggles).
        harness.environment.statusItem?.handleClick(modifiers: [], isRightClick: false)
        #expect(!harness.popup.isOpen)
        await harness.tearDown()
    }

    /// F-41 AC2 through the composed app: ⌥⇧-click on the icon makes the monitor skip
    /// exactly the next copy; the one after it is recorded.
    @Test func testOptionShiftClickIgnoresNextCopy() async throws {
        let harness = EnvironmentHarness()
        await harness.start()
        let monitor = try #require(harness.environment.monitor)

        harness.environment.statusItem?.handleClick(modifiers: [.option, .shift], isRightClick: false)
        for _ in 0 ..< 300 where await !monitor.isIgnoringNextCopy {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(await monitor.isIgnoringNextCopy)
        #expect(!harness.environment.settings.paused)

        let handled = harness.environment.capture.handledEventCount
        _ = harness.pasteboard.copyText("one-time secret")
        await harness.poll()
        await harness.waitUntil { harness.environment.capture.handledEventCount > handled }
        await harness.copy("recorded again")

        #expect(harness.titles == ["recorded again"])
        #expect(await !monitor.isIgnoringNextCopy)
        await harness.tearDown()
    }

    /// ADR-0006: key focus moving to another app closes the popup (the product and
    /// the test host); DEBUG UI-test mode turns that off so a person using the Mac
    /// can't close the popup under a UI test.
    @Test func testFocusLossClosesPopupUnlessUITestMode() async throws {
        let harness = EnvironmentHarness()
        await harness.start()
        let popup = harness.popup
        #expect(popup.closesOnResignKey)

        popup.open(from: .hotkey)
        popup.panel.resignKeyHandler?()
        #expect(!popup.isOpen)

        popup.closesOnResignKey = false
        popup.open(from: .hotkey)
        popup.panel.resignKeyHandler?()
        #expect(popup.isOpen)

        // The harness builds its dependencies with the default (on); UI-test mode is off.
        let uiTest = try #require(DebugLaunchConfiguration.current(arguments: ["-ClipAnyUITestMode", "YES"], environment: [:]))
        #expect(!uiTest.dependencies().closesPopupOnFocusLoss)
        await harness.tearDown()
    }

    /// F-21 AC1: ↩ on item 2 copies it, closes the popup and moves it to item 1.
    @Test func testReturnCopiesClosesAndMovesToTop() async throws {
        let harness = EnvironmentHarness()
        await harness.start()
        await harness.copy("alpha")
        await harness.copy("beta")
        #expect(harness.titles == ["beta", "alpha"])

        await harness.openPopup()
        #expect(harness.pressKey(UInt16(kVK_DownArrow), "\u{F701}"))
        await harness.environment.viewModel.handle(.select(.primary))

        #expect(!harness.popup.isOpen)
        #expect(harness.environment.popupCoordinator.lastOutcome == .copied)
        let written = try #require(harness.pasteboard.writes.last)
        #expect(written.flatMap(\.self).contains { $0.data == Data("alpha".utf8) })
        #expect(harness.poster.strokes.isEmpty)

        // The monitor sees clipAny's own write and moves the item up (EC-25, I-02).
        await harness.poll()
        await harness.waitUntil { harness.titles.first == "alpha" }
        #expect(harness.titles == ["alpha", "beta"])
        await harness.tearDown()
    }

    /// F-58 AC1 end to end: typing "new note" (no match) and ↩ stores it as item 1,
    /// copies it through the real coordinator and paster, and closes the popup. The
    /// monitor sees clipAny's own write (EC-25): the item is only touched, never
    /// recorded a second time.
    @Test func testReturnWithNoResultsCreatesAndCopiesOwnItem() async throws {
        let harness = EnvironmentHarness()
        await harness.start()
        await harness.copy("alpha")
        await harness.openPopup()
        let viewModel = harness.environment.viewModel
        viewModel.query = "new note"
        await harness.waitUntil { viewModel.noResults }
        #expect(viewModel.noResults)

        await viewModel.handle(.select(.primary))

        #expect(!harness.popup.isOpen)
        #expect(harness.environment.popupCoordinator.lastOutcome == .copied)
        let written = try #require(harness.pasteboard.writes.last)
        #expect(written.flatMap(\.self).contains { $0.data == Data("new note".utf8) })
        let handled = harness.environment.capture.handledEventCount
        await harness.poll()
        await harness.waitUntil { harness.environment.capture.handledEventCount > handled }
        let summaries = try await harness.environment.history.summaries(sort: .lastCopied)
        #expect(summaries.map(\.title) == ["new note", "alpha"])
        #expect(summaries.first?.copyCount == 1, "not recorded twice")
        await harness.tearDown()
    }

    /// F-22 AC1: ⌥↩ pastes (⌘V posted) when trusted.
    @Test func testOptionReturnPastesWhenTrusted() async {
        let harness = EnvironmentHarness(trusted: true)
        await harness.start()
        await harness.copy("beta")
        await harness.openPopup()

        await harness.environment.viewModel.handle(.select(.alternate))

        #expect(harness.environment.popupCoordinator.lastOutcome == .pasted)
        #expect(harness.poster.strokes == [KeyStroke(keyCode: harness.keyCodes.keyCode, command: true)])
        #expect(harness.pasteboard.writes.count == 1)
        #expect(!harness.popup.isOpen)
        await harness.tearDown()
    }

    /// F-24 AC1, AC2: with "Paste automatically" ↩ pastes and ⌥↩ only copies.
    @Test func testAutoPasteSwapsRoles() async {
        let harness = EnvironmentHarness(trusted: true)
        await harness.start()
        harness.environment.settings.autoPaste = true
        await harness.copy("beta")

        await harness.openPopup()
        await harness.environment.viewModel.handle(.select(.primary))
        #expect(harness.environment.popupCoordinator.lastOutcome == .pasted)
        #expect(harness.poster.strokes.count == 1)

        await harness.openPopup()
        await harness.environment.viewModel.handle(.select(.alternate))
        #expect(harness.environment.popupCoordinator.lastOutcome == .copied)
        #expect(harness.poster.strokes.count == 1, "⌥↩ only copies")
        #expect(harness.pasteboard.writes.count == 2)
        await harness.tearDown()
    }

    /// F-33 AC1: ⌘, in the popup opens Settings (activation requested) and closes the popup.
    @Test func testCommandCommaOpensSettings() async {
        let harness = EnvironmentHarness()
        await harness.start()
        await harness.copy("x")
        await harness.openPopup()

        #expect(harness.pressKey(UInt16(kVK_ANSI_Comma), ",", modifiers: .command))

        #expect(harness.environment.settingsWindow.isVisible)
        #expect(harness.activations == 1)
        #expect(!harness.popup.isOpen)
        await harness.tearDown()
    }

    /// F-34 AC1: Esc closes the popup and leaves the pasteboard alone.
    @Test func testEscapeClosesWithoutPasteboardChange() async {
        let harness = EnvironmentHarness()
        await harness.start()
        await harness.copy("keep me")
        let changeCount = harness.pasteboard.changeCount
        await harness.openPopup()

        #expect(harness.pressKey(UInt16(kVK_Escape), "\u{1B}"))

        #expect(!harness.popup.isOpen)
        #expect(harness.pasteboard.changeCount == changeCount)
        #expect(harness.pasteboard.writes.isEmpty)
        await harness.tearDown()
    }

    /// Opening Settings from the popup must not hand activation back to the previous
    /// app (it would take focus from Settings, F-33); Esc does restore it (F-34 AC1).
    @Test func testOpeningSettingsDoesNotReactivatePreviousApp() async {
        let harness = EnvironmentHarness()
        harness.apps.frontmostProcessID = 4242
        harness.apps.isOwnAppActive = true // e.g. after the user clicked into clipAny
        await harness.start()
        await harness.copy("x")

        await harness.openPopup()
        #expect(harness.pressKey(UInt16(kVK_ANSI_Comma), ",", modifiers: .command))
        #expect(harness.environment.settingsWindow.isVisible)
        #expect(harness.apps.activated.isEmpty)

        await harness.openPopup()
        #expect(harness.pressKey(UInt16(kVK_Escape), "\u{1B}"))
        #expect(harness.apps.activated == [4242])
        await harness.tearDown()
    }

    /// F-18 AC2 through the composed app: the preview's "Copy text" of an image puts
    /// its recognised text on the pasteboard and closes the popup. It is clipAny's own
    /// write of the image (EC-25): the next poll touches the image and records no new
    /// text item.
    @Test func testCopyTextPutsOCRTextOnPasteboard() async throws {
        let harness = EnvironmentHarness(recognizer: SpyRecognizer(text: "Quarterly Report"))
        await harness.start()
        harness.environment.settings.previewAutoOpen = false
        await harness.copy("older text")
        let id = try #require(await harness.copyImage(CaptureCoordinatorTests.blankPNG(width: 300, height: 200)))
        await harness.environment.capture.ocrTask(for: id)?.value
        await harness.openPopup()
        let preview = harness.environment.viewModel.preview
        #expect(harness.environment.viewModel.selection == id)
        await harness.environment.viewModel.handle(.togglePreview)
        await harness.waitUntil { preview.ocrText != nil }
        #expect(preview.ocrText == "Quarterly Report")

        await preview.copyOCRText()

        #expect(!harness.popup.isOpen)
        #expect(harness.pasteboard.items.first?.first { $0.type == PasteboardType.plainText }
            .flatMap { String(bytes: $0.data, encoding: .utf8) } == "Quarterly Report")
        await harness.poll()
        let summaries = try await harness.environment.history.summaries(sort: .lastCopied)
        #expect(summaries.count == 2, "no new item for the copied text")
        #expect(summaries.first?.id == id)
        await harness.tearDown()
    }
}

extension PopupCoordinatorTests {
    /// EC-03 through the composed app: ↩ on an item whose file is gone writes nothing and
    /// keeps the popup open with the notice, spoken by VoiceOver; a key takes it away.
    /// Once the file is there again, ↩ copies it and closes the popup.
    @Test func testMissingFileKeepsPopupOpenWithNotice() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let url = temp.url.appendingPathComponent("report.pdf")
        try Data("x".utf8).write(to: url)
        let harness = EnvironmentHarness()
        await harness.start()
        var spoken: [String] = []
        harness.popup.announce = { spoken.append($0) }
        _ = harness.pasteboard.copy([[TypedData(type: PasteboardType.fileURL, data: url.dataRepresentation)]])
        await harness.poll()
        await harness.waitUntil { harness.environment.viewModel.rows.first?.summary.kind == .file }
        try FileManager.default.removeItem(at: url)
        await harness.openPopup()

        #expect(harness.pressKey(UInt16(kVK_Return), "\r"))
        await harness.waitUntil { harness.environment.viewModel.notice != nil }

        #expect(harness.environment.viewModel.notice == .filesMissing)
        #expect(harness.environment.popupCoordinator.lastOutcome == .filesMissing)
        #expect(spoken == [PopupNotice.filesMissing.message])
        #expect(harness.popup.isOpen)
        #expect(harness.pasteboard.writes.isEmpty)

        #expect(harness.pressKey(UInt16(kVK_DownArrow), "\u{F701}"))
        #expect(harness.environment.viewModel.notice == nil)

        try Data("x".utf8).write(to: url)
        #expect(harness.pressKey(UInt16(kVK_Return), "\r"))
        // The popup closes and the pasteboard is written before the outcome is known.
        await harness.waitUntil { harness.environment.popupCoordinator.lastOutcome == .copied }
        #expect(harness.environment.popupCoordinator.lastOutcome == .copied)
        #expect(harness.pasteboard.writes.count == 1)
        #expect(!harness.popup.isOpen)
        await harness.tearDown()
    }
}
