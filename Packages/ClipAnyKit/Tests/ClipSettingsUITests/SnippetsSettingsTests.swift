import ClipHistory
import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipSettingsUI

/// Settings › Pins › Snippets over a real store (F-64).
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SnippetsSettingsTests {
    /// A typed snippet is added (blank text isn't), listed by title apart from the pins,
    /// and kept by "Clear all"; deleting it is the only way it goes.
    @Test func testAddListAndDeleteSnippets() async throws {
        let store = try HistoryStore.inMemory()
        let pinned = try await store.insertManualText("pinned", at: Date(timeIntervalSince1970: 1_800_000_000))
        _ = try await store.pin(pinned)
        let model = PinsSettingsModel(reader: store, editor: store)

        #expect(await model.addSnippet("Kind regards, Kai"))
        #expect(await model.addSnippet("Best, K."))
        #expect(await !model.addSnippet("  \n"))
        #expect(model.snippets.map(\.title) == ["Best, K.", "Kind regards, Kai"])
        #expect(model.pins.map(\.title) == ["pinned"])

        #expect(try await store.clear(.all) == 1)
        await model.refresh()
        #expect(model.snippets.count == 2 && model.pins.isEmpty)

        let best = try #require(model.snippets.first?.id)
        await model.deleteSnippet(best)
        #expect(model.snippets.map(\.title) == ["Kind regards, Kai"])
        #expect(try await store.summaries(sort: .lastCopied).map(\.title) == ["Kind regards, Kai"])
    }
}
