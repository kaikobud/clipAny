import ClipShared

/// What a key press in the popup asks for (ADR-0007 §2, architecture §3.8).
public enum PopupCommand: Sendable, Equatable {
    case moveDown, moveUp, pageDown, pageUp
    /// ↩ / ⌥↩ / ⌥⇧↩ on the selected row.
    case select(SelectGesture)
    /// ⌘n / ⌥n / ⌥⇧n on row n (1…9, F-20).
    case quickSelect(Int, SelectGesture)
    /// ⌘ + a pin's key (F-28).
    case pin(PinKey)
    case deleteSelected, togglePinSelected, toggleProtectSelected, togglePreview
    /// ⌥⌘⌫ / ⇧⌥⌘⌫ (F-43).
    case clear(ClearScope)
    case openSettings
    /// Esc: clears a non-empty query first, then closes (I-04).
    case escape
    /// Search-field editing (F-17): ⌃W, ⌃H, ⌃U and ⌘⌫.
    case deleteWordBackward, deleteCharBackward, clearQuery
    /// ⌘V: paste the pasteboard's text into the search field (F-17). The popup has no
    /// Edit menu, so the field editor would never see ⌘V by itself.
    case pasteIntoField
    /// ⌘0: the snippets alone, or back to the history (F-64 AC2).
    case toggleSnippets
    /// ⌘S: save the image the preview shows (F-68). A pin on S gets `.pin` instead.
    case saveImage
}
