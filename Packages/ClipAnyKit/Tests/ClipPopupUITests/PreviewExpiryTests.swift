import AppKit
import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipPopupUI

/// The preview's "Expire after…" menu (F-63).
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct PreviewExpiryTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    private static func openPreview() async -> Harness {
        let harness = await Harness([FakeHistory.text(1, "one"), FakeHistory.text(2, "two")])
        harness.viewModel.preview.now = { now }
        await harness.send(.togglePreview)
        return harness
    }

    /// Each choice stores its date on the shown item only; the metadata follows the store.
    @Test func testChoicesSetTheShownItemsExpiry() async {
        let harness = await Self.openPreview()
        let preview = harness.viewModel.preview
        #expect(preview.canSetExpiry)
        #expect(preview.metadata?.expires == nil)
        let expected: [(ExpiryChoice, TimeInterval)] = [(.hour, 3600), (.day, 86400), (.week, 604_800)]
        for (choice, seconds) in expected {
            await preview.expire(after: choice)
            let date = Self.now.addingTimeInterval(seconds)
            await harness.waitUntil { preview.metadata?.expires == date }
            #expect(preview.metadata?.expires == date)
        }
        await preview.expire(after: .never)
        await harness.waitUntil { preview.metadata?.expires == nil }
        #expect(preview.metadata?.expires == nil)

        await preview.expire(after: .hour)
        await harness.waitUntil { preview.metadata?.expires != nil }
        let stored = await harness.history.summaries(sort: .lastCopied)
        #expect(stored.map(\.expiresAt) == [Self.now.addingTimeInterval(3600), nil])
        #expect(ExpiryChoice.allCases.map(\.title) == ["1 hour", "1 day", "7 days", "Never"])
    }

    /// Nothing is offered without an item, or without an editor.
    @Test func testNotOfferedWithoutItemOrEditor() async {
        let harness = await Self.openPreview()
        await harness.send(.togglePreview)
        #expect(!harness.viewModel.preview.canSetExpiry, "closed")
        await harness.viewModel.preview.expire(after: .hour)
        #expect(await harness.history.summaries(sort: .lastCopied).allSatisfy { $0.expiresAt == nil })

        let readOnly = PreviewModel(reader: harness.history, settings: harness.settings, clock: ManualClock())
        readOnly.popupDidOpen(selecting: FakeHistory.text(1, "one"))
        readOnly.toggle()
        #expect(readOnly.item == ItemID(1))
        #expect(!readOnly.canSetExpiry)
    }

    /// The menu itself: its title, then the four choices; choosing one reaches the model.
    @Test func testMenuItemsReachTheModel() async {
        let harness = await Self.openPreview()
        let preview = harness.viewModel.preview
        let coordinator = ExpiryMenu.Coordinator(model: preview)
        let item = NSMenuItem(title: "1 hour", action: nil, keyEquivalent: "")
        item.representedObject = ExpiryChoice.hour
        coordinator.choose(item)
        await harness.waitUntil { preview.metadata?.expires != nil }
        #expect(preview.metadata?.expires == Self.now.addingTimeInterval(3600))
    }
}
