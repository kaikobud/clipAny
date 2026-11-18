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

    func copyText(_: String) async {}
    func saveImage(_: ItemID) async {}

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
    let suiteName = "test-\(UUID().uuidString)"
    /// The view model's clock (the preview's auto-open timer).
    let clock = ManualClock()
    let settings: SettingsStore
    let viewModel: PopupViewModel

    /// - Parameters:
    ///   - pinKey: the key the fake store gives every new pin (`nil` = None), unless
    ///   - randomPinKeys: the fake store picks a random unused key, as the real one does.
    init(_ summaries: [ClipSummary], pinKey: PinKey? = nil, randomPinKeys: Bool = false) async {
        history = randomPinKeys ? FakeHistory(summaries) : FakeHistory(summaries) { _ in pinKey }
        spy = SpySearch(index)
        settings = SettingsStore(defaults: UserDefaults(suiteName: suiteName) ?? UserDefaults())
        viewModel = PopupViewModel(
            reader: history,
            editor: history,
            search: spy,
            settings: settings,
            actions: actions,
            clock: clock
        )
        await index.replaceAll(history.searchDocuments())
        viewModel.willOpen()
        await waitUntil { self.viewModel.rows.count == summaries.count }
    }

    deinit {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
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
