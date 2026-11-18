import ClipHistory
import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipSettingsUI

/// Settings › Pins over a real store (F-28, F-29).
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct PinsSettingsModelTests {
    private static func record(_ store: HistoryStore, _ texts: [String]) async throws -> [ItemID] {
        var ids: [ItemID] = []
        for (offset, text) in texts.enumerated() {
            try await ids.append(store.insertManualText(text, at: Date(timeIntervalSince1970: 1_800_000_000 + Double(offset))))
        }
        return ids
    }

    private static func key(_ raw: String) throws -> PinKey {
        try #require(PinKey(rawValue: raw))
    }

    /// F-29 AC1: renaming a pin "Home address" shows that title, and the content
    /// that would be pasted is unchanged. A blank title restores the captured one.
    @Test func testRenameShowsCustomTitleContentUnchanged() async throws {
        let store = try HistoryStore.inMemory()
        let ids = try await Self.record(store, ["221B Baker Street\nLondon", "other"])
        try await store.setPinned(true, for: ids[0], key: Self.key("K"))
        let model = PinsSettingsModel(reader: store, editor: store)
        await model.refresh()
        #expect(model.pins.map(\.title) == ["221B Baker Street"])

        await model.rename(ids[0], to: "Home address")

        #expect(model.pins.map(\.title) == ["Home address"])
        #expect(model.pins.first?.customTitle == "Home address")
        #expect(model.pins.first?.preview == "221B Baker Street", "the preview still shows the content")
        let summary = try #require(try await store.summaries(sort: .lastCopied).first)
        #expect(summary.displayTitle == "Home address", "the popup's row shows it too")
        let content = try await store.content(for: ids[0])
        #expect(content.plainText == "221B Baker Street\nLondon", "the pasted content is unchanged")

        await model.rename(ids[0], to: "   ")
        #expect(model.pins.map(\.title) == ["221B Baker Street"])
        #expect(model.pins.first?.customTitle == nil)
    }

    /// F-29 AC3: dragging P2 above P1 stores the order; it is still there after the
    /// history is closed and opened again from disk (a relaunch).
    @Test func testReorderPersistsAfterReopen() async throws {
        let directory = try TempDataDirectory()
        defer { directory.remove() }
        let store = try await HistoryStore.openOnDisk(paths: directory.paths)
        let ids = try await Self.record(store, ["P1", "P2", "P3"])
        for id in ids {
            try await store.pin(id)
        }
        let model = PinsSettingsModel(reader: store, editor: store)
        await model.refresh()
        #expect(model.pins.map(\.title) == ["P1", "P2", "P3"])

        await model.move(fromOffsets: IndexSet(integer: 1), toOffset: 0)
        #expect(model.pins.map(\.title) == ["P2", "P1", "P3"])
        // The last pin to the top, then the first to the end.
        await model.move(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        await model.move(fromOffsets: IndexSet(integer: 0), toOffset: 3)
        #expect(model.pins.map(\.title) == ["P2", "P1", "P3"])
        await model.move(fromOffsets: IndexSet(integer: 9), toOffset: 0)
        #expect(model.pins.map(\.title) == ["P2", "P1", "P3"], "an offset outside the list changes nothing")
        try await store.close()

        let reopened = try await HistoryStore.openOnDisk(paths: directory.paths)
        let again = PinsSettingsModel(reader: reopened, editor: reopened)
        await again.refresh()
        #expect(again.pins.map(\.title) == ["P2", "P1", "P3"])
        #expect(try await reopened.summaries(sort: .lastCopied).prefix(3).map(\.title) == ["P2", "P1", "P3"])
        try await reopened.close()
    }

    /// F-28 AC2: a pin's key menu offers None, its own key and every allowed key no
    /// other pin uses; never A, V, W, Z or a digit. Choosing a key stores it.
    @Test func testKeyPickerExcludesDisallowedAndUsed() async throws {
        let store = try HistoryStore.inMemory()
        let ids = try await Self.record(store, ["first", "second"])
        try await store.setPinned(true, for: ids[0], key: Self.key("K"))
        try await store.setPinned(true, for: ids[1], key: Self.key("."))
        let model = PinsSettingsModel(reader: store, editor: store)
        await model.refresh()

        let options = model.keyOptions(for: ids[0])
        #expect(options.first == .some(nil), "None comes first")
        #expect(try options.contains(Self.key("K")), "its own key")
        #expect(try !options.contains(Self.key(".")), "another pin's key")
        let raw = Set(options.compactMap { $0?.rawValue })
        #expect(raw.isDisjoint(with: ["A", "V", "W", "Z"] + (0 ... 9).map(String.init)))
        #expect(options.count == 1 + PinKey.allowed.count - 1)
        #expect(options.compactMap(\.self).map(PinsSettingsModel.title(of:)).first == "⌘B")

        let keyJ = try Self.key("J")
        await model.setKey(keyJ, for: ids[0])
        #expect(model.pins.first?.key == keyJ)
        #expect(try await store.summaries(sort: .lastCopied).first?.pinKey == keyJ)
        #expect(try model.keyOptions(for: ids[1]).contains(Self.key("K")), "the old key is free again")
    }

    /// F-28 AC4 setup: "None" removes the key; the pin stays pinned.
    @Test func testRemoveKey() async throws {
        let store = try HistoryStore.inMemory()
        let ids = try await Self.record(store, ["pinned"])
        let assigned = try await store.pin(ids[0])
        #expect(assigned != nil)
        let model = PinsSettingsModel(reader: store, editor: store)
        await model.refresh()

        await model.setKey(nil, for: ids[0])

        #expect(model.pins.first?.key == nil)
        #expect(PinsSettingsModel.title(of: nil) == "None")
        let summary = try #require(try await store.summaries(sort: .lastCopied).first)
        #expect(summary.isPinned)
        #expect(summary.pinKey == nil)
    }

    /// The list follows the store while the tab is shown (pins made in the popup appear).
    @Test func testFollowsPinsMadeElsewhere() async throws {
        let store = try HistoryStore.inMemory()
        let ids = try await Self.record(store, ["later pin"])
        let model = PinsSettingsModel(reader: store, editor: store)
        let following = Task { await model.follow() }
        defer { following.cancel() }
        try await store.pin(ids[0])
        while model.pins.isEmpty {
            await Task.yield()
        }
        #expect(model.pins.map(\.title) == ["later pin"])
    }
}
