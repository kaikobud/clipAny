import Carbon.HIToolbox
import ClipHistory
import ClipShared
import Foundation
import Testing
@testable import ClipAnyApp

/// The Shortcuts actions (F-60), driven through `IntentsService` as the real
/// composition root builds it (`EnvironmentHarness`: fakes for the pasteboard,
/// hotkeys and Accessibility). The system's App Intents runtime is never involved.
@MainActor
@Suite(.serialized)
struct IntentsServiceTests {
    /// F-60 AC1: history ["c","b","a"]; position 2 returns "b" (and 1 and 3 the others).
    @Test func testGetItemAtPosition2ReturnsB() async throws {
        let harness = await Self.started(copies: ["a", "b", "c"])
        let intents = harness.environment.intents
        #expect(try await intents.itemText(atPosition: 2) == "b")
        #expect(try await intents.itemText(atPosition: 1) == "c")
        #expect(try await intents.itemText(atPosition: 3) == "a")
        await harness.tearDown()
    }

    /// F-60 AC2: 2 pins and 5 unpinned items; "Clear clipAny history" leaves only the
    /// 2 pins, without asking (a shortcut runs unattended), and nothing cleared stays
    /// searchable.
    @Test func testClearKeepsPins() async throws {
        let harness = await Self.started(copies: ["p1", "p2", "u1", "u2", "u3", "u4", "u5"])
        harness.environment.settings.confirmBeforeClearing = true
        for title in ["p1", "p2"] {
            let id = try #require(harness.environment.viewModel.rows.first { $0.title == title }?.id)
            _ = try await harness.environment.history.pin(id)
        }
        await harness.waitUntil { harness.environment.viewModel.rows.filter(\.isPinned).count == 2 }

        await harness.environment.intents.clearHistory()

        let summaries = try await harness.environment.history.summaries(sort: .lastCopied)
        #expect(Set(summaries.map(\.title)) == ["p1", "p2"])
        let allPinned = summaries.allSatisfy(\.isPinned)
        #expect(allPinned)
        #expect(harness.clearConfirmations.isEmpty, "no alert")
        #expect(try await harness.environment.index.search("u3", mode: .exact).isEmpty)
        await harness.tearDown()
    }

    /// F-60 AC3: with the popup open and item 2 "b" selected, "Get selected" returns
    /// "b"; with the popup closed, the most recent item, "c" (I-13).
    @Test func testGetSelectedWhenOpenAndClosed() async throws {
        let harness = await Self.started(copies: ["a", "b", "c"])
        let intents = harness.environment.intents
        await harness.openPopup()
        #expect(harness.pressKey(UInt16(kVK_DownArrow), "\u{F701}"))
        #expect(harness.selectedTitle == "b")
        #expect(try await intents.selectedItemText() == "b")

        harness.popup.close(reason: .escape)
        #expect(!harness.popup.isOpen)
        #expect(try await intents.selectedItemText() == "c")

        // I-13: item 1 is the newest unpinned item even with pins on top.
        let pinned = try #require(harness.environment.viewModel.rows.first { $0.title == "a" }?.id)
        _ = try await harness.environment.history.pin(pinned)
        #expect(try await intents.selectedItemText() == "c")
        await harness.tearDown()
    }

    /// F-60 AC4: history ["c","b","a"]; "Delete clipAny item" at position 2 leaves
    /// ["c","a"], and "b" is gone from every file of the on-disk history (scrubbed,
    /// NFR-13), not only from the list, and from the search index.
    @Test func testDeleteAtPosition2RemovesFromDisk() async throws {
        let directory = try TempDataDirectory()
        defer { directory.remove() }
        let marker = "MARKER-B-7f3c2a"
        let harness = EnvironmentHarness(dataPaths: directory.paths)
        await harness.start()
        for text in ["alpha-a", marker, "gamma-c"] {
            await harness.copy(text)
        }
        #expect(try !directory.filesContaining(Data(marker.utf8)).isEmpty, "stored before the delete")

        let deleted = try await harness.environment.intents.deleteItem(atPosition: 2)

        #expect(deleted == marker)
        let titles = try await harness.environment.history.summaries(sort: .lastCopied).map(\.title)
        #expect(titles == ["gamma-c", "alpha-a"])
        #expect(try await harness.environment.index.search("MARKER", mode: .exact).isEmpty)
        await harness.tearDown()
        #expect(try directory.filesContaining(Data(marker.utf8)).isEmpty, "scrubbed from the database, WAL and blobs")
        let reopened = try await HistoryStore.openOnDisk(paths: directory.paths)
        #expect(try await reopened.summaries(sort: .lastCopied).map(\.title) == ["gamma-c", "alpha-a"])
        try await reopened.close()
    }

    /// A position outside the history throws an error whose description Shortcuts
    /// shows, from the string catalog; 0, negatives and an empty history too.
    @Test func testOutOfRangePositionThrowsLocalizedError() async throws {
        let harness = await Self.started(copies: ["a", "b", "c"])
        let intents = harness.environment.intents
        await #expect(throws: IntentsError.positionOutOfRange(7, count: 3)) { try await intents.itemText(atPosition: 7) }
        await #expect(throws: IntentsError.positionOutOfRange(0, count: 3)) { try await intents.deleteItem(atPosition: 0) }
        await #expect(throws: IntentsError.positionOutOfRange(-1, count: 3)) { try await intents.itemText(atPosition: -1) }
        #expect(try await harness.environment.history.summaries(sort: .lastCopied).count == 3, "nothing deleted")

        let error = IntentsError.positionOutOfRange(7, count: 3)
        #expect(error.errorDescription == "There is no item at position 7. Positions go from 1 to 3.")
        #expect(error.recoverySuggestion == "Use a smaller position, or copy more items first.")
        #expect((error as NSError).localizedDescription == error.errorDescription)
        await harness.tearDown()

        let empty = await Self.started(copies: [])
        await #expect(throws: IntentsError.emptyHistory) { try await empty.environment.intents.itemText(atPosition: 1) }
        await #expect(throws: IntentsError.emptyHistory) { try await empty.environment.intents.selectedItemText() }
        #expect(IntentsError.emptyHistory.errorDescription == "The history is empty.")
        await empty.tearDown()
    }

    /// The intents reach the app only through `AppEnvironment.current`, which test
    /// environments never set: the test host's own app delegate set it to its
    /// environment, not to a harness's.
    @Test func testIntentsReachOnlyTheAppsEnvironment() async throws {
        let harness = EnvironmentHarness()
        await harness.start()
        #expect(AppEnvironment.current !== harness.environment)
        if let current = AppEnvironment.current {
            #expect(try AppEnvironment.intentsService() === current.intents)
        } else {
            #expect(throws: IntentsError.unavailable) { try AppEnvironment.intentsService() }
        }
        await harness.tearDown()
    }

    /// `copies` copied in order (the last is item 1), with the store, index and monitor ready.
    private static func started(copies: [String]) async -> EnvironmentHarness {
        let harness = EnvironmentHarness()
        await harness.start()
        for text in copies {
            await harness.copy(text)
        }
        return harness
    }
}
