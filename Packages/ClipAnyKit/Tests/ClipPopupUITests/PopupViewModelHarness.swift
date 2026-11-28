import ClipHotkeys
import ClipSearch
import ClipSettings
import ClipShared
import ClipTestSupport
import Foundation
@testable import ClipPopupUI

/// Records what the view model asks the app to do.
@MainActor
final class SpyActions: PopupActions {
    struct Selection: Equatable {
        let id: ItemID
        let gesture: SelectGesture
    }

    var selections: [Selection] = []
    var closeCount = 0
    var settingsCount = 0
    var clearRequests: [ClearScope] = []
    var aboutCount = 0
    var quitCount = 0

    func select(_ id: ItemID, gesture: SelectGesture) async {
        selections.append(Selection(id: id, gesture: gesture))
    }

    func openSettings() {
        settingsCount += 1
    }

    func quit() {
        quitCount += 1
    }

    func showAbout() {
        aboutCount += 1
    }

    func clearHistory(_ scope: ClearScope) async {
        clearRequests.append(scope)
    }

    /// "Copy text" (F-18 AC2), recorded; with ``pasteboard`` set it is also written
    /// there the way `PopupCoordinator` writes it (as the image item's own write).
    var copiedTexts: [(text: String, id: ItemID)] = []
    var pasteboard: (any PasteboardWriting)?

    func copyText(_ text: String, from id: ItemID) async {
        copiedTexts.append((text, id))
        let content = ClipContent(
            id: id,
            kind: .text,
            representations: [Representation(pasteboardItemIndex: 0, type: PasteboardType.plainText, data: Data(text.utf8))]
        )
        _ = await pasteboard?.write(content, mode: .full)
    }

    /// "Save Image…" / ⌘S (F-68), recorded with the suggested file name.
    var savedImages: [(id: ItemID, name: String)] = []

    func saveImage(_ id: ItemID, suggestedName: String) async {
        savedImages.append((id, suggestedName))
    }

    func closePopup() {
        closeCount += 1
    }
}

/// A view model over `FakeHistory`, a real `SearchIndex` (behind a spy that records
/// each search's mode) and throwaway settings.
@MainActor
final class Harness {
    let history: FakeHistory
    let index = SearchIndex()
    let spy: SpySearch
    let actions = SpyActions()
    let defaults = InMemoryDefaults.throwaway()
    /// The view model's clock (the preview's auto-open timer).
    let clock = ManualClock()
    let settings: SettingsStore
    let viewModel: PopupViewModel

    /// - Parameters:
    ///   - pinKey: the key the fake store gives every new pin (`nil` = None), unless
    ///   - randomPinKeys: the fake store picks a random unused key, as the real one does.
    init(
        _ summaries: [ClipSummary],
        pinKey: PinKey? = nil,
        randomPinKeys: Bool = false,
        signposts: PerfSignposter = PerfSignposter()
    ) async {
        history = randomPinKeys ? FakeHistory(summaries) : FakeHistory(summaries) { _ in pinKey }
        spy = SpySearch(index)
        settings = SettingsStore(defaults: defaults)
        viewModel = PopupViewModel(
            reader: history,
            editor: history,
            search: spy,
            settings: settings,
            actions: actions,
            clock: clock,
            signposts: signposts
        )
        await index.replaceAll(history.searchDocuments())
        viewModel.willOpen()
        await waitUntil { !self.viewModel.isLoading && self.viewModel.rows.count == summaries.count }
    }

    var titles: [String] {
        viewModel.rows.map(\.title)
    }

    var selectedTitle: String? {
        viewModel.rows.first { $0.id == viewModel.selection }?.title
    }

    /// Types `text` (one change) and waits for its search.
    func type(_ text: String) async {
        viewModel.query = text
        await viewModel.pendingSearch?.value
    }

    func send(_ commands: PopupCommand...) async {
        for command in commands {
            await viewModel.handle(command)
        }
    }

    /// Lets the summary observation deliver; the suite's time limit stops a hang.
    func waitUntil(_ condition: @MainActor () -> Bool) async {
        while !condition() {
            await Task.yield()
        }
    }
}

func items(_ titles: String...) -> [ClipSummary] {
    titles.enumerated().map { FakeHistory.text(Int64($0.offset + 1), $0.element) }
}
