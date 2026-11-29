import ClipShared
import Foundation
import Testing
@testable import ClipAnyApp

/// macOS clipboard privacy in the app (T-111): a blocked state dims the icon and shows
/// a lasting popup notice; the one-time explainer comes before the first read.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct PasteboardAccessAppTests {
    /// Opens the popup as the hotkey does; with an empty history there are no rows to wait for.
    private static func openPopup(_ harness: EnvironmentHarness) async {
        harness.popup.open(from: .hotkey)
        await harness.waitUntil { harness.popup.isOpen }
    }

    /// Another app copies `text`; the next poll sees it (whether or not it is recorded).
    private static func copyBlocked(_ text: String, _ harness: EnvironmentHarness) async {
        _ = harness.pasteboard.copyText(text)
        await harness.poll()
    }

    /// Always Deny (and Ask): nothing is read or recorded, the icon is dimmed although
    /// "Pause recording" stays off, and the popup shows the notice. At the next copy
    /// after macOS allows it, recording resumes and the notice and the dimming go.
    @Test func testDenyPausesRecordingWithNotice() async {
        let harness = EnvironmentHarness(trusted: true)
        harness.pasteboard.access = .deny
        await harness.start()
        let settings = harness.environment.settings

        await Self.copyBlocked("secret", harness)
        await harness.waitUntil { settings.pasteboardAccess == .deny }
        // The icon follows the state through observation, on the next main-actor turn.
        await harness.waitUntil { harness.environment.statusItem?.isShownPaused == true }

        #expect(settings.pasteboardAccess == .deny)
        #expect(harness.environment.statusItem?.isShownPaused == true)
        #expect(!settings.paused, "the user's own pause setting is untouched")
        #expect(harness.pasteboard.dataReadCount == 0)
        #expect(harness.environment.capture.pasteboardExplainer == nil, "no explainer outside Default")
        await Self.openPopup(harness)
        #expect(harness.environment.viewModel.shownNotice == .clipboardAccessBlocked)
        #expect(harness.titles.isEmpty)
        harness.popup.close(reason: .escape)

        harness.pasteboard.access = .ask
        await Self.copyBlocked("still secret", harness)
        await harness.waitUntil { settings.pasteboardAccess == .ask }
        #expect(settings.pasteboardAccess == .ask)
        #expect(harness.pasteboard.dataReadCount == 0)

        harness.pasteboard.access = .unrestricted
        await harness.copy("hello")
        await harness.waitUntil { harness.environment.statusItem?.isShownPaused == false }
        #expect(harness.titles == ["hello"])
        #expect(settings.pasteboardAccess == .unrestricted)
        #expect(harness.environment.statusItem?.isShownPaused == false)
        await Self.openPopup(harness)
        #expect(harness.environment.viewModel.shownNotice == nil)
        await harness.tearDown()
    }

    /// The explainer shows only in Default with the key unset; nothing is read before
    /// Continue; Continue sets the key and recording starts. It never shows again.
    @Test func testExplanationShownOnce() async {
        let harness = EnvironmentHarness(trusted: true)
        harness.pasteboard.access = .notYetAsked
        await harness.start()
        let capture = harness.environment.capture
        await harness.waitUntil { capture.pasteboardExplainer?.isShown == true }
        #expect(capture.pasteboardExplainer?.isShown == true)

        await Self.copyBlocked("before", harness)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(harness.pasteboard.dataReadCount == 0, "no read before Continue")
        #expect(harness.titles.isEmpty)
        #expect(!harness.environment.settings.pasteboardExplainerShown)

        capture.pasteboardExplainer?.continueRecording()
        #expect(harness.environment.settings.pasteboardExplainerShown)
        #expect(capture.pasteboardExplainer?.isShown == false)
        await harness.copy("after")
        #expect(harness.titles == ["after"])
        capture.pasteboardExplainer?.close()
        await harness.tearDown()

        // The next launch: the key is set, so no explainer, and recording starts at once.
        let again = EnvironmentHarness(trusted: true)
        again.pasteboard.access = .notYetAsked
        again.environment.settings.pasteboardExplainerShown = true
        await again.start()
        await again.copy("next")
        #expect(again.titles == ["next"])
        #expect(again.environment.capture.pasteboardExplainer == nil)
        await again.tearDown()

        // Always Allow (or before macOS 15.4): never shown.
        let allowed = EnvironmentHarness(trusted: true)
        await allowed.start()
        await allowed.copy("x")
        #expect(allowed.environment.capture.pasteboardExplainer == nil)
        #expect(!allowed.environment.settings.pasteboardExplainerShown)
        await allowed.tearDown()
    }
}
