import ClipShared

// MARK: Snippets (F-64)

public extension PreviewModel {
    /// "Add to Snippets": a history item, not while its text is edited.
    var canAddToSnippets: Bool {
        editor != nil && summary?.collection == .history && item == summary?.id && !isEditing
    }

    /// The shown item becomes a snippet: it leaves the history list (and its pin) and
    /// is shown with ⌘0. A failure changes nothing.
    func addToSnippets() async {
        guard canAddToSnippets, let editor, let id = item else { return }
        do {
            try await editor.addToSnippets(id)
        } catch {
            logger.error("adding to the snippets failed: \(String(describing: error), privacy: .public)")
        }
    }
}
