import ClipHistory
import ClipMonitor
import ClipSearch
import ClipSettings
import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipPopupUI

/// Editing a pin's text in the preview (F-29 AC2), over a real store and index.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct PreviewEditingTests {
    /// A view model over a real in-memory store and a real search index.
    @MainActor
    final class StoreHarness {
        let store: HistoryStore
        let index = SearchIndex()
        let actions = SpyActions()
        let suiteName = "test-\(UUID().uuidString)"
        let settings: SettingsStore
        let viewModel: PopupViewModel
        let ids: [ItemID]

        /// `texts` become items 1…n (item 1 newest).
        init(_ texts: [String]) async throws {
            store = try HistoryStore.inMemory()
            var ids: [ItemID] = []
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            for (offset, text) in texts.reversed().enumerated() {
                try await ids.append(store.insertManualText(text, at: start.addingTimeInterval(Double(offset))))
            }
            self.ids = ids.reversed()
            settings = SettingsStore(defaults: UserDefaults(suiteName: suiteName) ?? UserDefaults())
            settings.previewAutoOpen = false
            viewModel = PopupViewModel(
                reader: store, editor: store, search: index, settings: settings, actions: actions, clock: ManualClock()
            )
            try await index.replaceAll(store.searchDocuments())
            viewModel.willOpen()
            await waitUntil { self.viewModel.rows.count == texts.count }
        }

        deinit {
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }

        var preview: PreviewModel {
            viewModel.preview
        }

        /// Selects `id` and opens its preview with ⌃Space.
        func openPreview(of id: ItemID) async {
            viewModel.select(id)
            await viewModel.handle(.togglePreview)
            await preview.waitForContent()
        }

        func pin(_ id: ItemID) async throws {
            try await store.pin(id)
            await waitUntil { self.viewModel.rows.first { $0.id == id }?.isPinned == true }
        }

        /// Lets the store's observation deliver, for at most 10 s (then the test's
        /// own expectations fail instead of spinning).
        func waitUntil(_ condition: @MainActor () -> Bool) async {
            let deadline = ContinuousClock.now + .seconds(10)
            while !condition(), ContinuousClock.now < deadline {
                await Task.yield()
            }
        }
    }

    /// F-29 AC2: editing a pin's content to "New text" and saving it makes the pin
    /// paste "New text": the content the paster writes is exactly that text.
    @Test func testEditPinContentPastesNewText() async throws {
        let harness = try await StoreHarness(["Old text", "other"])
        let pinID = harness.ids[0]
        try await harness.pin(pinID)
        await harness.openPreview(of: pinID)
        #expect(harness.preview.canEdit)

        harness.preview.beginEditing()
        #expect(harness.preview.isEditing)
        #expect(harness.preview.draft == "Old text")
        harness.preview.draft = "New text"
        await harness.preview.saveEdit()

        #expect(!harness.preview.isEditing)
        #expect(harness.preview.editError == nil)
        #expect(harness.preview.body == .text("New text", truncated: false))
        await harness.waitUntil { harness.viewModel.rows.first { $0.id == pinID }?.title == "New text" }
        #expect(harness.viewModel.rows.first { $0.id == pinID }?.title == "New text")

        // ↩ on the pin selects it; the app pastes its content (architecture §8).
        await harness.viewModel.handle(.select(.primary))
        #expect(harness.actions.selections.map(\.id) == [pinID])
        let content = try await harness.store.content(for: pinID)
        #expect(content.representations.map(\.type) == [PasteboardType.plainText])
        let fake = FakePasteboard()
        let pasteboard = PasteboardService { fake }
        _ = await pasteboard.write(content, mode: .full)
        let written = fake.items.flatMap(\.self).first { $0.type == PasteboardType.plainText }
        #expect(written.flatMap { String(bytes: $0.data, encoding: .utf8) } == "New text")
        let summary = try #require(try await harness.store.summaries(sort: .lastCopied).first { $0.id == pinID })
        #expect(summary.isPinned, "still a pin")
    }

    /// The edit stores a new content hash (an identical copy now merges into the pin)
    /// and the search index finds the new text, not the old.
    @Test func testEditUpdatesHashAndSearchIndex() async throws {
        let harness = try await StoreHarness(["alpha draft", "beta"])
        let pinID = harness.ids[0]
        try await harness.pin(pinID)
        harness.viewModel.query = "draft"
        await harness.viewModel.pendingSearch?.value
        #expect(harness.viewModel.rows.map(\.id) == [pinID])
        await harness.openPreview(of: pinID)

        harness.preview.beginEditing()
        harness.preview.draft = "gamma final"
        await harness.preview.saveEdit()
        #expect(harness.preview.editError == nil)

        // The shown search ran again: "draft" no longer matches the pin.
        await harness.viewModel.pendingSearch?.value
        await harness.waitUntil { harness.viewModel.rows.isEmpty }
        #expect(harness.viewModel.rows.isEmpty)
        #expect(try await harness.index.search("gamma", mode: .exact).map(\.id) == [pinID])
        #expect(try await harness.index.search("draft", mode: .exact).isEmpty)
        // New hash: copying "gamma final" again merges into the pin.
        let merged = try await harness.store.insertManualText("gamma final", at: Date(timeIntervalSince1970: 1_900_000_000))
        #expect(merged == pinID)
        // The old text is new content again.
        let fresh = try await harness.store.insertManualText("alpha draft", at: Date(timeIntervalSince1970: 1_900_000_001))
        #expect(fresh != pinID)
    }

    /// Only a pinned plain-text item can be edited: not an unpinned item, a rich
    /// text pin or an image pin.
    @Test func testEditOnlyForTextPins() async throws {
        let unpinned = try await StoreHarness(["plain", "other"])
        await unpinned.openPreview(of: unpinned.ids[0])
        #expect(!unpinned.preview.canEdit)
        unpinned.preview.beginEditing()
        #expect(!unpinned.preview.isEditing)

        // Pinning it while the preview is shown makes it editable.
        try await unpinned.pin(unpinned.ids[0])
        await unpinned.waitUntil { unpinned.preview.canEdit }
        #expect(unpinned.preview.canEdit)

        let summary = { (id: Int64, kind: ItemKind) in
            ClipSummary(
                id: ItemID(id), kind: kind, title: "x\(id)", isPinned: true, pinOrder: Int(id),
                firstCopiedAt: Date(), lastCopiedAt: Date(), byteSize: 3
            )
        }
        let history = FakeHistory([summary(1, .richText), summary(2, .image), summary(3, .text)])
        await history.setContent(ClipContent(id: ItemID(1), kind: .richText, representations: [
            Representation(pasteboardItemIndex: 0, type: PasteboardType.rtf, data: Data(#"{\rtf1\ansi {\b bold}}"#.utf8)),
            Representation(pasteboardItemIndex: 0, type: PasteboardType.plainText, data: Data("bold".utf8)),
        ]))
        await history.setContent(ClipContent(id: ItemID(2), kind: .image, representations: [
            Representation(pasteboardItemIndex: 0, type: PasteboardType.png, data: Data([0x89, 0x50])),
        ]))
        await history.setContent(ClipContent(id: ItemID(3), kind: .text, representations: [
            Representation(pasteboardItemIndex: 0, type: PasteboardType.plainText, data: Data("text pin".utf8)),
        ]))
        let settings = SettingsStore(defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)") ?? UserDefaults())
        let model = PreviewModel(reader: history, editor: history, settings: settings, clock: ManualClock())
        var editable: [ItemID: Bool] = [:]
        for id in 1 ... 3 {
            let item = await history.summaries(sort: .lastCopied).first { $0.id == ItemID(Int64(id)) }
            model.popupDidOpen(selecting: item)
            model.toggle()
            await model.waitForContent()
            editable[ItemID(Int64(id))] = model.canEdit
            model.popupDidClose()
        }
        #expect(editable == [ItemID(1): false, ItemID(2): false, ItemID(3): true])

        let readOnly = PreviewModel(reader: history, settings: settings, clock: ManualClock())
        readOnly.popupDidOpen(selecting: summary(3, .text))
        readOnly.toggle()
        await readOnly.waitForContent()
        #expect(!readOnly.canEdit, "no editor: read-only")
    }

    /// Saving a pin with the text of another item is refused with a message; nothing
    /// is merged and both items keep their content. A blank text is refused too.
    @Test func testEditCollidingWithExistingItemRefused() async throws {
        let harness = try await StoreHarness(["mine", "taken"])
        let pinID = harness.ids[0]
        try await harness.pin(pinID)
        await harness.openPreview(of: pinID)
        var editingChanges: [Bool] = []
        harness.preview.onEditingChange = { editingChanges.append($0) }

        harness.preview.beginEditing()
        harness.preview.draft = "taken"
        await harness.preview.saveEdit()

        #expect(harness.preview.isEditing, "the editor stays open")
        #expect(harness.preview.editError == "Another item already has this text.")
        #expect(try await harness.store.content(for: pinID).plainText == "mine")
        #expect(try await harness.store.content(for: harness.ids[1]).plainText == "taken")
        #expect(try await harness.store.summaries(sort: .lastCopied).count == 2, "nothing merged")

        harness.preview.draft = "  \n"
        await harness.preview.saveEdit()
        #expect(harness.preview.editError == "A pin can’t be empty.")
        #expect(try await harness.store.content(for: pinID).plainText == "mine")

        harness.preview.cancelEditing()
        #expect(!harness.preview.isEditing)
        #expect(harness.preview.editError == nil)
        #expect(harness.preview.body == .text("mine", truncated: false))
        #expect(editingChanges == [true, false])
    }
}
