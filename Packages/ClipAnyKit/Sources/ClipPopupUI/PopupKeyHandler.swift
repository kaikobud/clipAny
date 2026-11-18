import ClipHotkeys
import ClipShared

/// Routes a key-down in the popup (ADR-0006 "Keyboard", architecture §8).
///
/// 1. `LocalShortcutMatcher` decides, told whether the field editor has marked text
///    (while the IME composes, every key, ↩ included, goes to the IME, EC-21).
/// 2. ⌘V pastes the pasteboard's text into the search field (F-17).
/// 3. The field-editing chords (⌃W, ⌃H, ⌃U, ⌘⌫) run in the field editor, at the
///    insertion point (F-17 AC1, AC2); without a field editor the view model edits
///    the query instead.
/// 4. Every other command goes to the view model.
///
/// Anything unmatched goes to the search field, which is focused first.
@MainActor
public final class PopupKeyHandler {
    private let viewModel: PopupViewModel
    private let searchField: SearchFieldController
    private let bindings: @MainActor (Set<PinKey>) -> LocalBindings
    private let pasteboardText: @MainActor () -> String?

    /// - Parameters:
    ///   - bindings: the in-popup shortcuts for the current pin keys (F-25, F-26, F-28).
    ///   - pasteboardText: the pasteboard's plain text, for ⌘V (read only on ⌘V).
    public init(
        viewModel: PopupViewModel,
        searchField: SearchFieldController,
        bindings: @escaping @MainActor (Set<PinKey>) -> LocalBindings,
        pasteboardText: @escaping @MainActor () -> String?
    ) {
        self.viewModel = viewModel
        self.searchField = searchField
        self.bindings = bindings
        self.pasteboardText = pasteboardText
    }

    /// `true` when the key was a popup command; `false` sends it on to the search field.
    public func handle(_ press: KeyPress) -> Bool {
        let matcher = LocalShortcutMatcher(bindings: bindings(viewModel.pinKeys))
        let context = MatchContext(hasMarkedText: searchField.hasMarkedText, isPreviewOpen: viewModel.isPreviewOpen)
        guard let command = matcher.command(for: press, context: context) else {
            searchField.focus()
            return false
        }
        if command == .pasteIntoField {
            paste()
            return true
        }
        if searchField.perform(command) {
            return true
        }
        if !viewModel.handleImmediately(command) {
            Task { await viewModel.handle(command) }
        }
        return true
    }

    /// A key went to the search field: the IME may have started, changed or ended a
    /// composition, which doesn't always report a text change. The view model
    /// learns of it, so a hidden field shows while composing (F-17 AC3, EC-21).
    public func keyDidReachField() {
        let composing = searchField.hasMarkedText
        if viewModel.isComposing != composing {
            viewModel.isComposing = composing
        }
    }

    /// ⌘V: the pasteboard's text, as one line, at the insertion point (F-17).
    private func paste() {
        let text = SearchFieldController.queryText(fromPasted: pasteboardText() ?? "")
        guard !text.isEmpty else { return }
        searchField.focus()
        if !searchField.insert(text) {
            viewModel.query += text
        }
    }
}
