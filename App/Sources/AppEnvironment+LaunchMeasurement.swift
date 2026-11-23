import ClipPopupUI

extension AppEnvironment {
    /// NFR-19 measurement (DEBUG UI tests): the hotkey pressed as soon as the hotkeys
    /// exist. The popup opens before the store is ready, in its loading state. Two
    /// commits are marked with what the list area showed in them (`PopupListState`):
    /// the popup's first one, and the first one after the history arrived.
    func openPopupOnLaunch(mark: (@MainActor (String) -> Void)?, value: (@MainActor (String, Int) -> Void)?) {
        let popup = popup
        let viewModel = viewModel
        popup.open(from: .hotkey)
        popup.afterNextCommit { mark?("firstPopup.\(viewModel.listState.rawValue)") }
        viewModel.onFirstSummaries = {
            popup.afterNextCommit {
                mark?("history.\(viewModel.listState.rawValue)")
                value?("rows", viewModel.rows.count)
            }
        }
    }
}
