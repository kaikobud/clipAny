import AppKit
import ClipHotkeys

/// Gives the panel access to the search field (ADR-0006): focus, whether the field
/// editor holds uncommitted IME text (EC-21), and the field-editing commands (F-17).
@MainActor
public final class SearchFieldController {
    weak var field: NSSearchField?

    public init() {}

    /// The field editor while the search field is being edited.
    var editor: NSTextView? {
        field?.currentEditor() as? NSTextView
    }

    /// The field editor has marked (uncommitted) text.
    public var hasMarkedText: Bool {
        editor?.hasMarkedText() ?? false
    }

    /// The field has key focus in its window.
    var isFocused: Bool {
        guard let field, let responder = field.window?.firstResponder else { return false }
        return responder === field || responder === field.currentEditor()
    }

    /// Posts an accessibility notification about the field (tests replace it).
    var postNotification: @MainActor (NSSearchField, NSAccessibility.Notification) -> Void = { field, notification in
        NSAccessibility.post(element: field, notification: notification)
    }

    /// Tells VoiceOver that the search field has the focus, so it is announced when
    /// the popup opens (F-57 AC1): the panel doesn't activate clipAny, and a focus
    /// that is already there when the panel is reused posts nothing by itself.
    public func announceFocus() {
        guard let field else { return }
        postNotification(field, .focusedUIElementChanged)
    }

    /// SwiftUI has created the field and put it in a window.
    var isAttached: Bool {
        field?.window != nil
    }

    /// Makes the search field the first responder of its window.
    public func focus() {
        guard let field, let window = field.window else { return }
        if window.firstResponder !== field.currentEditor() {
            window.makeFirstResponder(field)
        }
    }

    /// The field editor's text, as a key press would leave it.
    public var stringValue: String {
        field?.stringValue ?? ""
    }

    /// Runs a field-editing command (F-17) in the field editor, so it applies at the
    /// insertion point like any text field: ⌃W deletes the word before it, ⌃H the
    /// character before it (or the selection), ⌃U and ⌘⌫ clear the field. The
    /// change reaches the query through the delegate. Returns `false` when the field
    /// isn't being edited, or for any other command.
    @discardableResult
    public func perform(_ command: PopupCommand) -> Bool {
        guard let editor else { return false }
        switch command {
        case .deleteWordBackward:
            editor.doCommand(by: #selector(NSResponder.deleteWordBackward(_:)))
        case .deleteCharBackward:
            editor.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        case .clearQuery:
            Self.clear(editor)
        default:
            return false
        }
        return true
    }

    /// Inserts `text` at the insertion point, replacing the selection (⌘V). Returns
    /// `false` when the field isn't being edited.
    @discardableResult
    public func insert(_ text: String) -> Bool {
        guard let editor else { return false }
        editor.insertText(text, replacementRange: editor.selectedRange())
        return true
    }

    /// Drops uncommitted IME text, e.g. when the popup closes mid-composition.
    public func discardMarkedText() {
        guard let editor, editor.hasMarkedText() else { return }
        editor.inputContext?.discardMarkedText()
        editor.unmarkText()
    }

    /// Empties the field through the editor, so the change is reported like typing.
    static func clear(_ editor: NSTextView) {
        guard !editor.string.isEmpty else { return }
        editor.selectAll(nil)
        editor.deleteBackward(nil)
    }

    /// The longest text ⌘V puts into the query.
    static let pasteLimit = 1000

    /// Pasted text as a one-line query: line breaks become spaces (the field is one
    /// line), capped at ``pasteLimit`` characters so a huge copy can't become a
    /// huge query (EC-01).
    static func queryText(fromPasted text: String) -> String {
        let line = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).joined(separator: " ")
        return String(line.prefix(pasteLimit))
    }
}

/// The search field's delegate (ADR-0006, F-17, EC-21).
///
/// - The query follows committed text only: while the IME composes, the query keeps
///   its value and the view model only learns that composition is going on, so a
///   hidden field ("During search") is shown for it (F-17 AC3, AC4).
/// - `doCommand(by:)`: ⌃W (`deleteWordBackward:`) and ⌃H (`deleteBackward:`) run in
///   the field editor as usual; ⌘⌫ (`deleteToBeginningOfLine:`) and the custom ⌃U
///   clear the whole field; ↩ never ends editing or selects from here (selection
///   goes through `LocalShortcutMatcher`, which leaves ↩ to the IME while composing).
@MainActor
public final class SearchFieldCoordinator: NSObject, NSSearchFieldDelegate {
    private weak var viewModel: PopupViewModel?
    private let controller: SearchFieldController

    public init(viewModel: PopupViewModel, controller: SearchFieldController) {
        self.viewModel = viewModel
        self.controller = controller
    }

    /// Sets up `field` as the popup's search field and connects it to `controller`.
    public func configure(_ field: NSSearchField) {
        field.placeholderString = String(localized: "Type to search", comment: "Placeholder of the popup's search field.")
        field.setAccessibilityLabel(String(localized: "Search clipboard history", comment: "VoiceOver label of the popup's search field."))
        field.setAccessibilityIdentifier("popupSearchField")
        field.sendsSearchStringImmediately = true
        field.focusRingType = .none
        field.delegate = self
        field.stringValue = viewModel?.query ?? ""
        controller.field = field
    }

    /// Searches committed text only: IME composition doesn't change the query (EC-21).
    public func controlTextDidChange(_ notification: Notification) {
        guard let field = notification.object as? NSSearchField else { return }
        let composing = controller.hasMarkedText
        viewModel?.isComposing = composing
        guard !composing, let viewModel, viewModel.query != field.stringValue else { return }
        viewModel.query = field.stringValue
    }

    public func control(_: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch Self.action(for: selector) {
        case .standard:
            return false
        case .clear:
            SearchFieldController.clear(textView)
            return true
        case .swallow:
            return true
        }
    }

    enum FieldAction: Equatable {
        /// The field editor's own behaviour.
        case standard
        /// Empty the whole field.
        case clear
        /// Nothing: the command is handled elsewhere.
        case swallow
    }

    static func action(for selector: Selector) -> FieldAction {
        switch selector {
        case #selector(NSResponder.deleteToBeginningOfLine(_:)), #selector(NSResponder.deleteToBeginningOfParagraph(_:)):
            .clear
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertLineBreak(_:)),
             #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            .swallow
        default:
            .standard
        }
    }
}
