import ClipShared
import Foundation
import KeyboardShortcuts
import Testing
@testable import ClipAnyApp

extension FakeHotkeyRegistry {
    /// Presses `shortcut` on the keyboard as Carbon would: only the names that
    /// store it get the key-down; with no name storing it, nothing happens.
    func press(shortcut: KeyboardShortcuts.Shortcut) {
        for (name, stored) in shortcuts where stored == shortcut {
            press(name)
        }
    }
}

/// F-10 (T-098): the "Paste previous item" hotkey pastes unpinned item #2, which
/// then becomes item 1; it is unassigned by default and always pastes.
@MainActor
@Suite(.serialized)
struct PastePreviousTests {
    /// The suggested binding (requirements §6 item 6).
    static let optionShiftCommandV = KeyboardShortcuts.Shortcut(.v, modifiers: [.option, .shift, .command])

    /// F-10 AC1: history ["b","a"], hotkey assigned, trusted → "a" is pasted and becomes item 1.
    @Test func testPastesSecondItemAndMakesItFirst() async throws {
        let harness = EnvironmentHarness(trusted: true)
        await harness.start()
        harness.registry.setShortcut(Self.optionShiftCommandV, for: .pastePrevious)
        await harness.copy("a")
        await harness.copy("b")
        #expect(harness.titles == ["b", "a"])

        harness.registry.press(shortcut: Self.optionShiftCommandV)
        await harness.waitUntil { harness.environment.popupCoordinator.lastOutcome != nil }

        #expect(harness.environment.popupCoordinator.lastOutcome == .pasted)
        let written = try #require(harness.pasteboard.writes.last)
        #expect(written.flatMap(\.self).contains { $0.data == Data("a".utf8) }, "item 2 is on the clipboard")
        #expect(harness.poster.strokes == [KeyStroke(keyCode: harness.keyCodes.keyCode, command: true)])
        #expect(!harness.popup.isOpen)

        // The monitor sees clipAny's own write and touches the item (EC-25).
        await harness.poll()
        await harness.waitUntil { harness.titles == ["a", "b"] }
        #expect(harness.titles == ["a", "b"])
        await harness.tearDown()
    }

    /// F-10 AC2: with no shortcut stored (the default), pressing ⌥⇧⌘V does nothing in clipAny.
    @Test func testUnassignedDoesNothing() async {
        let harness = EnvironmentHarness(trusted: true)
        await harness.start()
        await harness.copy("a")
        await harness.copy("b")
        #expect(harness.registry.shortcut(for: .pastePrevious) == nil)

        harness.registry.press(shortcut: Self.optionShiftCommandV)
        try? await Task.sleep(for: .milliseconds(300))
        await harness.poll()

        #expect(harness.environment.popupCoordinator.lastOutcome == nil)
        #expect(harness.pasteboard.writes.isEmpty)
        #expect(harness.poster.strokes.isEmpty)
        #expect(harness.titles == ["b", "a"])
        await harness.tearDown()
    }

    /// Only unpinned items count: one unpinned item plus a pin → nothing is pasted.
    @Test func testFewerThanTwoUnpinnedItemsDoesNothing() async throws {
        let harness = EnvironmentHarness(trusted: true)
        await harness.start()
        harness.registry.setShortcut(Self.optionShiftCommandV, for: .pastePrevious)
        await harness.copy("pinned")
        let summaries = try await harness.environment.history.summaries(sort: .lastCopied)
        let pinned = try #require(summaries.first { $0.title == "pinned" })
        _ = try await harness.environment.history.pin(pinned.id)
        await harness.copy("only")

        harness.registry.press(shortcut: Self.optionShiftCommandV)
        try? await Task.sleep(for: .milliseconds(300))

        #expect(harness.environment.popupCoordinator.lastOutcome == nil)
        #expect(harness.pasteboard.writes.isEmpty, "a pin is never the previous item")
        #expect(harness.poster.strokes.isEmpty)
        await harness.tearDown()
    }

    /// F-23 AC3 applies to the hotkey; "Paste automatically" doesn't turn it into a copy.
    @Test func testAlwaysPastePlainPastesWithoutFormatting() async {
        let harness = EnvironmentHarness(trusted: true)
        await harness.start()
        harness.environment.settings.alwaysPastePlain = true
        harness.environment.settings.autoPaste = true
        harness.registry.setShortcut(Self.optionShiftCommandV, for: .pastePrevious)
        let rtf = TypedData(type: PasteboardType.rtf, data: Data(#"{\rtf1 {\b bold}}"#.utf8))
        let plain = TypedData(type: PasteboardType.plainText, data: Data("bold".utf8))
        let handled = harness.environment.capture.handledEventCount
        _ = harness.pasteboard.copy([[rtf, plain]])
        await harness.poll()
        await harness.waitUntil { harness.environment.capture.handledEventCount > handled }
        await harness.copy("newest")

        harness.registry.press(shortcut: Self.optionShiftCommandV)
        await harness.waitUntil { harness.environment.popupCoordinator.lastOutcome != nil }

        #expect(harness.environment.popupCoordinator.lastOutcome == .pasted)
        #expect(harness.pasteboard.writes.last == [[plain]], "only the plain text is written")
        #expect(harness.poster.strokes.count == 1)
        await harness.tearDown()
    }
}
