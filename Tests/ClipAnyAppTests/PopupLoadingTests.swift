import AppKit
import Carbon.HIToolbox
import ClipHistory
import ClipShared
import Foundation
import os
import Testing
@testable import ClipAnyApp

/// The popup opened before the history has loaded (NFR-19, human decision of
/// 2026-11-23), in the composed app: a real panel, its search field and key events,
/// and a store whose opening the test holds back.
@MainActor
@Suite(.serialized)
struct PopupLoadingTests {
    private final class Announcements {
        var messages: [String] = []
    }

    /// A store with "beta" over "alpha", opened only when `gate` opens.
    private func makeHarness(_ gate: OpenGate) -> (EnvironmentHarness, Announcements) {
        let harness = EnvironmentHarness(openStore: {
            await gate.wait()
            let store = try HistoryStore.inMemory()
            _ = try await store.insertManualText("alpha", at: Date(timeIntervalSinceNow: -20))
            _ = try await store.insertManualText("beta", at: Date(timeIntervalSinceNow: -10))
            return store
        })
        let announcements = Announcements()
        harness.popup.announce = { announcements.messages.append($0) }
        return (harness, announcements)
    }

    /// The loading state shows and is announced once; the search field keeps key
    /// focus through it and through the list's arrival; text typed into it meanwhile
    /// stays and filters the list.
    @Test func testLoadingIsAnnouncedAndKeepsSearchFieldFocus() async throws {
        let gate = OpenGate()
        let (harness, announcements) = makeHarness(gate)
        harness.launch()
        let viewModel = harness.environment.viewModel
        harness.popup.open(from: .hotkey)
        #expect(viewModel.listState == .loading)
        await harness.waitUntil { !announcements.messages.isEmpty }
        #expect(announcements.messages == ["Loading history…"])
        let editor = try #require(harness.popup.panel.firstResponder as? NSTextView)
        #expect(editor.isFieldEditor)

        editor.insertText("bet", replacementRange: editor.selectedRange())
        await harness.waitUntil { viewModel.query == "bet" }
        #expect(viewModel.query == "bet")
        #expect(viewModel.listState == .loading, "not a false No results")

        await gate.open()
        await harness.environment.waitUntilReady()
        await harness.waitUntil { viewModel.listState == .items }
        #expect(harness.titles == ["beta"], "the query typed while loading applies")
        #expect(harness.selectedTitle == "beta")
        #expect(harness.popup.panel.firstResponder === editor, "key focus never moved")
        #expect(editor.string == "bet")

        harness.popup.close(reason: .escape)
        await harness.openPopup()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(announcements.messages.count == 1, "loaded: nothing to announce")
        await harness.tearDown()
    }

    /// ↩, ⌥↩, ⌥⇧↩, ⌘1, ⌘9, delete, pin and clear, as real key events: taken, and
    /// without effect, then and after the history arrives. Esc still closes.
    @Test(arguments: ["", "typed"])
    func testKeysWhileLoadingAreSafe(query: String) async throws {
        let gate = OpenGate()
        let (harness, _) = makeHarness(gate)
        harness.launch()
        harness.popup.open(from: .hotkey)
        harness.environment.viewModel.query = query
        func press(_ keyCode: Int, _ characters: String, _ modifiers: NSEvent.ModifierFlags = []) {
            #expect(
                harness.pressKey(UInt16(keyCode), characters, modifiers: modifiers),
                "\(characters.debugDescription) is a popup command"
            )
        }
        press(kVK_Return, "\r")
        press(kVK_Return, "\r", .option)
        press(kVK_Return, "\r", [.option, .shift])
        press(kVK_ANSI_1, "1", .command)
        press(kVK_ANSI_9, "9", .command)
        press(kVK_ANSI_1, "1", .option)
        press(kVK_Delete, "\u{7F}", .option)
        press(kVK_ANSI_P, "p", .option)
        press(kVK_Delete, "\u{7F}", [.option, .command])
        press(kVK_Delete, "\u{7F}", [.option, .command, .shift])
        try? await Task.sleep(for: .milliseconds(100))
        #expect(harness.popup.isOpen)

        await gate.open()
        await harness.environment.waitUntilReady()
        await harness.waitUntil { harness.environment.viewModel.listState != .loading }
        try? await Task.sleep(for: .milliseconds(200))
        let store = try #require(harness.environment.store)
        let summaries = try await store.summaries(sort: .lastCopied)
        #expect(summaries.map(\.title) == ["beta", "alpha"], "nothing created, deleted or cleared")
        #expect(summaries.allSatisfy { !$0.isPinned })
        #expect(harness.pasteboard.writes.isEmpty, "nothing copied")
        #expect(harness.poster.strokes.isEmpty, "nothing pasted")
        #expect(harness.clearConfirmations.isEmpty, "not even asked")
        #expect(harness.popup.isOpen)
        await harness.tearDown()
    }

    /// A store that can't be opened: the popup and its loading state are gone before
    /// the alert, and the popup can't be opened over it. After Quit it stays closed.
    @Test func testStoreFailureLeavesNoLoadingPopup() async {
        let gate = OpenGate()
        let harness = EnvironmentHarness(openStore: {
            await gate.wait()
            throw HistoryStoreError.integrityFailed
        })
        harness.popup.announce = { _ in }
        var openDuringAlert: [Bool] = []
        harness.duringStoreFailureAlert = {
            openDuringAlert.append(harness.popup.isOpen)
            harness.popup.toggle(from: .hotkey)
            harness.popup.open(from: .statusItem(anchor: nil))
            openDuringAlert.append(harness.popup.isOpen)
        }
        harness.launch()
        harness.popup.open(from: .hotkey)
        #expect(harness.environment.viewModel.listState == .loading)

        await gate.open()
        await harness.environment.waitUntilReady()
        #expect(harness.storeFailures.count == 1)
        #expect(openDuringAlert == [false, false])
        #expect(harness.terminations == 1)
        #expect(!harness.popup.isOpen)
        await harness.tearDown()
    }

    /// After Reset History the popup opens again, on a history that is really empty.
    @Test func testPopupOpensOnEmptyHistoryAfterReset() async throws {
        let directory = try TempDataDirectory()
        defer { directory.remove() }
        let attempts = OSAllocatedUnfairLock(initialState: 0)
        let harness = EnvironmentHarness(
            openStore: {
                let attempt = attempts.withLock { count in
                    count += 1
                    return count
                }
                guard attempt > 1 else { throw HistoryStoreError.integrityFailed }
                return try HistoryStore.inMemory()
            },
            dataPaths: directory.paths
        )
        harness.popup.announce = { _ in }
        harness.storeFailureChoice = .resetHistory
        await harness.start()
        #expect(harness.storeFailures.count == 1)
        harness.popup.open(from: .hotkey)
        #expect(harness.popup.isOpen)
        #expect(harness.environment.viewModel.listState == .emptyHistory)
        await harness.tearDown()
    }
}

/// Holds the store's opening until the test opens it.
private actor OpenGate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}
