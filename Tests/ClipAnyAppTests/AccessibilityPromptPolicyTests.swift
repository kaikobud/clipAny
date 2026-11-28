import AppKit
import Carbon.HIToolbox
import ClipHistory
import ClipShared
import Foundation
import Testing
@testable import ClipAnyApp

/// NFR-12, ADR-0014: the system Accessibility prompt appears only when the user turns
/// on "Paste automatically" or clicks "Grant access…" in clipAny's explanation. These
/// tests drive the real composition root with `SpyAccessibilityPermission`, which
/// counts prompt requests and never reaches TCC.
@MainActor
@Suite(.serialized)
struct AccessibilityPromptPolicyTests {
    /// F-24 AC4, NFR-12: launch, copy, select (↩), delete, pin, Esc and Settings
    /// never prompt. Built through the DEBUG launch argument
    /// `-ClipAnyFakeAccessibility untrusted` (with UI-test mode, so the store and
    /// pasteboard are throwaway), i.e. the same path a UI test or a manual run uses.
    @Test func testFreshInstallLaunchCopySelectDeleteNeverPrompts() async throws {
        let token = UUID().uuidString
        let dataDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("clipany-policy-\(token)", isDirectory: true)
        let pasteboardName = "clipany-policy-\(token)"
        defer {
            try? FileManager.default.removeItem(at: dataDirectory)
            NSPasteboard(name: NSPasteboard.Name(pasteboardName)).releaseGlobally()
        }
        let configuration = try #require(DebugLaunchConfiguration.current(
            arguments: ["clipAny", "-ClipAnyUITestMode", "YES", "-ClipAnyFakeAccessibility", "untrusted"],
            environment: ["CLIPANY_DATA_DIR": dataDirectory.path, "CLIPANY_PASTEBOARD_NAME": pasteboardName]
        ))
        var dependencies = configuration.dependencies()
        dependencies.statusBar = TestStatusBar.shared // not the user's menu bar
        dependencies.activateApp = {}
        dependencies.terminate = {}
        let spy = try #require(dependencies.accessibility as? SpyAccessibilityPermission)
        #expect(!spy.trusted)
        #expect(!dependencies.startsHotkeys)

        // Launch.
        let environment = AppEnvironment(productName: "clipAny", dependencies: dependencies)
        environment.start()
        environment.statusItem?.statusItem?.button?.identifier = EnvironmentHarness.fixtureStatusItemIdentifier
        await environment.waitUntilReady()
        defer {
            environment.explainer.close()
            environment.popup.close(reason: .other)
            environment.settingsWindow.close()
            environment.statusItem?.remove()
        }

        // Copy (another app writes the monitored pasteboard; the monitor polls every 500 ms).
        let pasteboard = NSPasteboard(name: NSPasteboard.Name(pasteboardName))
        for text in ["first \(token)", "second \(token)"] {
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            await waitUntil { environment.viewModel.rows.first?.title == text }
        }
        #expect(environment.viewModel.rows.count == 2)

        // Select (↩): copied.
        environment.popup.open(from: .hotkey)
        await environment.viewModel.handle(.select(.primary))
        #expect(environment.popupCoordinator.lastOutcome == .copied)

        // Delete, pin, Esc, Settings.
        environment.popup.open(from: .hotkey)
        await environment.viewModel.handle(.deleteSelected)
        await waitUntil { environment.viewModel.rows.count == 1 }
        await environment.viewModel.handle(.togglePinSelected)
        await environment.viewModel.handle(.escape)
        environment.popupCoordinator.openSettings()

        #expect(spy.promptRequests.isEmpty, "no prompt at launch, copy, select, delete, pin, Esc or Settings")
        #expect(!environment.explainer.isVisible)
        await environment.shutdown()
    }

    /// F-22 AC2: ⌥↩ without trust copies, shows the explanation and doesn't prompt.
    @Test func testOptionReturnUntrustedShowsSheetAndCopiesWithoutPrompt() async throws {
        let harness = EnvironmentHarness(trusted: false)
        await harness.start()
        await harness.copy("beta")
        await harness.openPopup()

        await harness.environment.viewModel.handle(.select(.alternate))

        #expect(harness.environment.popupCoordinator.lastOutcome == .copiedNeedsAccessibility)
        let written = try #require(harness.pasteboard.writes.last)
        #expect(written.flatMap(\.self).contains { $0.data == Data("beta".utf8) }, "the item is on the clipboard")
        #expect(harness.poster.strokes.isEmpty, "no key event without trust")
        #expect(harness.environment.explainer.isVisible)
        #expect(harness.accessibility.promptRequests.isEmpty)
        await harness.tearDown()
    }

    /// F-22 AC2: ⌥n and ⌥⇧↩ show the same sheet, still without a prompt.
    @Test func testOptionDigitAndPlainPasteUntrustedShowSameSheet() async {
        let harness = EnvironmentHarness(trusted: false)
        await harness.start()
        await harness.copy("one")
        await harness.copy("two")

        await harness.openPopup()
        #expect(harness.pressKey(UInt16(kVK_ANSI_2), "2", modifiers: .option))
        await harness.waitUntil { harness.environment.explainer.isVisible }
        #expect(harness.environment.popupCoordinator.lastOutcome == .copiedNeedsAccessibility)
        #expect(harness.environment.explainer.isVisible)
        harness.environment.explainer.close()
        #expect(!harness.environment.explainer.isVisible)

        await harness.openPopup()
        await harness.environment.viewModel.handle(.select(.plain))
        #expect(harness.environment.popupCoordinator.lastOutcome == .copiedNeedsAccessibility)
        #expect(harness.environment.explainer.isVisible)

        #expect(harness.pasteboard.writes.count == 2)
        #expect(harness.poster.strokes.isEmpty)
        #expect(harness.accessibility.promptRequests.isEmpty)
        await harness.tearDown()
    }

    /// F-22 AC2, NFR-12: the paste-previous hotkey without trust copies item 2, shows
    /// the same sheet and doesn't prompt (F-10).
    @Test func testPastePreviousUntrustedShowsSheetNoPrompt() async throws {
        let harness = EnvironmentHarness(trusted: false)
        await harness.start()
        harness.registry.setShortcut(PastePreviousTests.optionShiftCommandV, for: .pastePrevious)
        await harness.copy("beta")
        await harness.copy("newest")

        harness.registry.press(shortcut: PastePreviousTests.optionShiftCommandV)
        await harness.waitUntil { harness.environment.explainer.isVisible }

        #expect(harness.environment.popupCoordinator.lastOutcome == .copiedNeedsAccessibility)
        let written = try #require(harness.pasteboard.writes.last)
        #expect(written.flatMap(\.self).contains { $0.data == Data("beta".utf8) }, "item 2 is on the clipboard")
        #expect(harness.poster.strokes.isEmpty, "no key event without trust")
        #expect(harness.environment.explainer.isVisible)
        #expect(harness.accessibility.promptRequests.isEmpty)
        await harness.tearDown()
    }

    /// F-22 AC2: only "Grant access…" prompts, once per click.
    @Test func testGrantAccessClickPromptsExactlyOnce() async {
        let harness = EnvironmentHarness(trusted: false)
        await harness.start()
        await harness.copy("beta")
        await harness.openPopup()
        await harness.environment.viewModel.handle(.select(.alternate))
        #expect(harness.accessibility.promptRequests.isEmpty)

        harness.environment.explainer.model.grantAccess()

        #expect(harness.accessibility.promptRequests == [.userClickedGrantAccess])
        #expect(harness.environment.explainer.isVisible, "the sheet stays to show the result")
        await harness.tearDown()
    }

    /// F-24 AC3: turning on "Paste automatically" untrusted explains and prompts once.
    @Test func testEnablingAutoPasteUntrustedShowsExplanationAndPrompts() async {
        let harness = EnvironmentHarness(trusted: false)
        await harness.start()
        let general = harness.environment.settingsWindow.general

        general.autoPaste = true

        #expect(harness.environment.settings.autoPaste)
        #expect(general.showsAutoPasteExplanation)
        #expect(harness.accessibility.promptRequests == [.userEnabledAutoPaste])
        await harness.tearDown()
    }

    /// EC-29: with "Paste automatically" on, a revoked permission shows the sheet on
    /// the next ↩ (the item is still copied), without prompting.
    @Test func testRevokedWithAutoPasteShowsSheetOnReturn() async {
        let harness = EnvironmentHarness(trusted: true)
        await harness.start()
        harness.environment.settings.autoPaste = true
        await harness.copy("beta")

        await harness.openPopup()
        await harness.environment.viewModel.handle(.select(.primary))
        #expect(harness.environment.popupCoordinator.lastOutcome == .pasted)

        harness.accessibility.trusted = false
        await harness.openPopup()
        await harness.environment.viewModel.handle(.select(.primary))

        #expect(harness.environment.popupCoordinator.lastOutcome == .copiedNeedsAccessibility)
        #expect(harness.environment.explainer.isVisible)
        #expect(harness.pasteboard.writes.count == 2)
        #expect(harness.poster.strokes.count == 1, "only the first ↩ pasted")
        #expect(harness.accessibility.promptRequests.isEmpty)
        await harness.tearDown()
    }

    /// ADR-0014 §4: the sheet checks trust every second and switches to "Access
    /// granted"; it stops checking after 120 s.
    @Test func testExplainerUpdatesWhenTrustGranted() async {
        let spy = SpyAccessibilityPermission(trusted: false)
        let clock = ManualClock()
        let model = AccessibilityExplainerModel(accessibility: spy, clock: clock)

        model.didShow()
        #expect(!model.isGranted)
        #expect(model.isPolling)
        await clock.waitForSleepers()
        clock.advance(by: AccessibilityExplainerModel.pollInterval)
        await clock.waitForSleepers()
        #expect(!model.isGranted)

        spy.trusted = true
        clock.advance(by: AccessibilityExplainerModel.pollInterval)
        await model.pollTask?.value
        #expect(model.isGranted)
        #expect(!model.isPolling)
        #expect(spy.promptRequests.isEmpty, "checking never prompts")

        // Without a grant, polling ends after the timeout.
        let untrusted = SpyAccessibilityPermission(trusted: false)
        let timeoutClock = ManualClock()
        let timingOut = AccessibilityExplainerModel(accessibility: untrusted, clock: timeoutClock)
        timingOut.didShow()
        for _ in 0 ..< 120 {
            await timeoutClock.waitForSleepers()
            timeoutClock.advance(by: AccessibilityExplainerModel.pollInterval)
        }
        await timingOut.pollTask?.value
        #expect(!timingOut.isPolling)
        #expect(!timingOut.isGranted)
    }

    /// Waits (up to 5 s) for `condition`.
    private func waitUntil(_ condition: @MainActor () -> Bool) async {
        for _ in 0 ..< 500 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }
}
