import AppKit
import Carbon.HIToolbox
import ClipHotkeys
import ClipSettings
import ClipShared
import ClipTestSupport
import Testing
@testable import ClipPopupUI

/// A real `NSSearchField` with its field editor in an off-screen window, wired to a
/// view model the way the popup wires it (`SearchFieldCoordinator`), and the popup's
/// key routing (`PopupKeyHandler`).
@MainActor
private final class FieldHarness {
    let harness: Harness
    let window: NSWindow
    let field = NSSearchField(frame: NSRect(x: 0, y: 0, width: 300, height: 22))
    let controller = SearchFieldController()
    let coordinator: SearchFieldCoordinator
    let keys: PopupKeyHandler
    private let pasteboardBox = PasteboardBox()

    /// The pasteboard's plain text, as ⌘V reads it.
    var pasteboard: String? {
        get { pasteboardBox.text }
        set { pasteboardBox.text = newValue }
    }

    init(_ summaries: [ClipSummary] = items("foo bar", "alpha"), visibility: SearchFieldVisibility = .always) async {
        harness = await Harness(summaries)
        harness.settings.searchFieldVisibility = visibility
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 320, height: 60), styleMask: [.titled], backing: .buffered, defer: true)
        coordinator = SearchFieldCoordinator(viewModel: harness.viewModel, controller: controller)
        let box = pasteboardBox
        keys = PopupKeyHandler(
            viewModel: harness.viewModel,
            searchField: controller,
            bindings: { keys in
                var bindings = LocalBindings.defaults
                bindings.pinKeys = keys
                return bindings
            },
            pasteboardText: { box.text }
        )
        window.contentView?.addSubview(field)
        coordinator.configure(field)
        controller.focus()
    }

    var viewModel: PopupViewModel {
        harness.viewModel
    }

    var editor: NSTextView? {
        controller.editor
    }

    /// Types `text` at the insertion point, as committed keyboard input, and waits for its search.
    func type(_ text: String) async {
        editor?.insertText(text, replacementRange: editor?.selectedRange() ?? NSRange(location: NSNotFound, length: 0))
        await viewModel.pendingSearch?.value
    }

    /// IME composition: `text` as marked (uncommitted) text.
    func compose(_ text: String) {
        editor?.setMarkedText(
            text,
            selectedRange: NSRange(location: (text as NSString).length, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0)
        )
    }

    /// A key-down through the popup's routing; `true` when it was a popup command.
    @discardableResult
    func press(_ keyCode: Int, _ characters: String, _ modifiers: KeyModifiers = []) async -> Bool {
        let handled = keys.handle(KeyPress(keyCode: UInt16(keyCode), charactersIgnoringModifiers: characters, modifiers: modifiers))
        await viewModel.pendingSearch?.value
        return handled
    }

    /// Lets the view model's command tasks run.
    func settle() async {
        for _ in 0 ..< 20 {
            await Task.yield()
        }
    }
}

@MainActor
private final class PasteboardBox {
    var text: String?
}

@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SearchFieldBehaviourTests {
    /// F-17 AC1: query "foo bar", ⌃W → "foo ". It deletes the word before the
    /// insertion point, like any text field.
    @Test func testControlWDeletesWord() async {
        let field = await FieldHarness()
        await field.type("foo bar")
        #expect(field.viewModel.query == "foo bar")

        #expect(await field.press(kVK_ANSI_W, "w", .control))

        #expect(field.field.stringValue == "foo ")
        #expect(field.viewModel.query == "foo ")
        #expect(field.harness.titles == ["foo bar"])

        // In the middle of the text: only the word before the insertion point goes.
        await field.type("bar baz")
        field.editor?.setSelectedRange(NSRange(location: 7, length: 0)) // after "foo bar"
        await field.press(kVK_ANSI_W, "w", .control)
        #expect(field.viewModel.query == "foo  baz")
    }

    /// NFR-14: Tab and ⇧Tab are never popup commands, and once Tab has moved the focus off
    /// the field, Space, ↩ and the arrows belong to the control it is on; any other key
    /// goes back to the field. With the focus in the field ↩ and the arrows are commands.
    @Test func testKeysAfterTabBelongToTheFocusedControl() async {
        let field = await FieldHarness()
        let button = NSButton(title: "x", target: nil, action: nil)
        field.window.contentView?.addSubview(button)
        #expect(field.controller.isFocused)
        #expect(await field.press(kVK_DownArrow, ""))

        #expect(await !field.press(kVK_Tab, "\t"))
        #expect(await field.press(kVK_DownArrow, ""), "Tab left the focus in the field")

        #expect(await !field.press(kVK_Tab, "\t"))
        field.window.makeFirstResponder(nil)
        #expect(!field.controller.isFocused)
        #expect(await !field.press(kVK_Space, " "))
        #expect(await !field.press(kVK_Return, "\r"))
        #expect(await !field.press(kVK_DownArrow, ""))
        #expect(await !field.press(kVK_Tab, "\t", .shift))
        #expect(!field.controller.isFocused, "those keys stay with the control")
        #expect(field.harness.actions.selections.isEmpty)

        #expect(await !field.press(kVK_ANSI_A, "a"))
        #expect(field.controller.isFocused, "typing goes back to the field")
        #expect(await field.press(kVK_Return, "\r"))
        await field.settle()
        #expect(field.harness.actions.selections.count == 1)
    }

    /// F-17 AC2: ⌃U empties the query.
    @Test func testControlUClears() async {
        let field = await FieldHarness()
        await field.type("foo bar")

        #expect(await field.press(kVK_ANSI_U, "u", .control))

        #expect(field.field.stringValue.isEmpty)
        #expect(field.viewModel.query.isEmpty)
        #expect(field.harness.titles == ["foo bar", "alpha"])
        // Nothing to clear: still handled, still empty.
        #expect(await field.press(kVK_ANSI_U, "u", .control))
        #expect(field.viewModel.query.isEmpty)
    }

    /// ⌃H deletes the character before the insertion point (or the selection).
    @Test func testControlHDeletesChar() async {
        let field = await FieldHarness()
        await field.type("alpha")

        #expect(await field.press(kVK_ANSI_H, "h", .control))
        #expect(field.viewModel.query == "alph")

        field.editor?.setSelectedRange(NSRange(location: 1, length: 2)) // "lp"
        await field.press(kVK_ANSI_H, "h", .control)
        #expect(field.viewModel.query == "ah")
    }

    /// ⌘⌫ clears the query: through the matcher, and through the field editor's own
    /// key binding (`deleteToBeginningOfLine:`) if it ever gets there.
    @Test func testCommandBackspaceClears() async {
        let field = await FieldHarness()
        await field.type("foo bar")

        #expect(await field.press(kVK_Delete, "\u{7F}", .command))
        #expect(field.viewModel.query.isEmpty)

        await field.type("alpha")
        field.editor?.doCommand(by: #selector(NSResponder.deleteToBeginningOfLine(_:)))
        await field.viewModel.pendingSearch?.value
        #expect(field.viewModel.query.isEmpty)
        #expect(field.field.stringValue.isEmpty)
        #expect(SearchFieldCoordinator.action(for: #selector(NSResponder.deleteWordBackward(_:))) == .standard)
        #expect(SearchFieldCoordinator.action(for: #selector(NSResponder.deleteBackward(_:))) == .standard)
    }

    /// F-17: ⌘V pastes the pasteboard's text into the field at the insertion point,
    /// as one line, capped; an empty pasteboard changes nothing.
    @Test func testCommandVPastesIntoField() async {
        let field = await FieldHarness()
        await field.type("fo")
        field.pasteboard = "o b"

        #expect(await field.press(kVK_ANSI_V, "v", .command))

        #expect(field.field.stringValue == "foo b")
        #expect(field.viewModel.query == "foo b")
        #expect(field.harness.titles == ["foo bar"])

        // Line breaks become spaces; the selection is replaced.
        field.editor?.selectAll(nil)
        field.pasteboard = "foo\nbar"
        await field.press(kVK_ANSI_V, "v", .command)
        #expect(field.viewModel.query == "foo bar")

        // An empty pasteboard: nothing changes, and V is never typed into the query.
        field.pasteboard = nil
        #expect(await field.press(kVK_ANSI_V, "v", .command))
        #expect(field.viewModel.query == "foo bar")

        // A huge copy is capped.
        field.editor?.selectAll(nil)
        field.pasteboard = String(repeating: "x", count: 5000)
        await field.press(kVK_ANSI_V, "v", .command)
        #expect(field.viewModel.query.count == SearchFieldController.pasteLimit)
        #expect(SearchFieldController.queryText(fromPasted: "a\r\nb\rc") == "a b c")
    }

    /// F-17 AC3: with "During search" no field is shown when the popup opens; typing
    /// "a" shows it containing "a". Clearing the query hides it again.
    @Test func testDuringSearchVisibilityHidesFieldUntilTyping() async {
        let field = await FieldHarness(visibility: .duringSearch)
        field.viewModel.willOpen()
        #expect(!field.viewModel.showsSearchField)

        await field.type("a")

        #expect(field.viewModel.showsSearchField)
        #expect(field.field.stringValue == "a")
        #expect(field.viewModel.query == "a")
        #expect(field.harness.titles == ["foo bar", "alpha"])

        await field.press(kVK_Escape, "\u{1B}")
        #expect(field.viewModel.query.isEmpty)
        #expect(!field.viewModel.showsSearchField)

        // "Always" (the default) shows it with an empty query.
        field.harness.settings.searchFieldVisibility = .always
        #expect(field.viewModel.showsSearchField)
    }

    /// EC-21: ↩ while the IME composes confirms the conversion and selects nothing;
    /// so do the arrows. Once committed, ↩ selects again.
    @Test func testReturnDuringCompositionDoesNotSelect() async {
        let field = await FieldHarness()
        field.compose("か")
        #expect(field.controller.hasMarkedText)

        #expect(await field.press(kVK_Return, "\r") == false)
        #expect(await field.press(kVK_DownArrow, "\u{F701}", .function) == false)
        await field.settle()
        #expect(field.harness.actions.selections.isEmpty)
        #expect(field.harness.selectedTitle == "foo bar")
        #expect(SearchFieldCoordinator.action(for: #selector(NSResponder.insertNewline(_:))) == .swallow)

        // The IME commits the conversion; ↩ then selects the first row.
        field.editor?.insertText("火", replacementRange: NSRange(location: NSNotFound, length: 0))
        field.editor?.selectAll(nil)
        field.editor?.deleteBackward(nil)
        await field.viewModel.pendingSearch?.value
        #expect(await field.press(kVK_Return, "\r"))
        await field.settle()
        #expect(field.harness.actions.selections == [.init(id: ItemID(1), gesture: .primary)])
    }

    /// EC-21: search runs on committed text only. The marked text never reaches the
    /// query; the committed conversion does, and a hidden field shows while composing.
    @Test func testSearchUsesCommittedTextOnly() async {
        let field = await FieldHarness(items("日本語の文書", "alpha"), visibility: .duringSearch)
        #expect(!field.viewModel.showsSearchField)

        field.compose("にほん")
        field.keys.keyDidReachField() // the panel calls this after each key the field got
        await field.settle()

        #expect(field.viewModel.query.isEmpty)
        #expect(field.viewModel.isComposing)
        #expect(field.viewModel.showsSearchField, "the field shows while composing (F-17 AC3)")
        #expect(field.harness.titles == ["日本語の文書", "alpha"])

        field.editor?.insertText("日本", replacementRange: NSRange(location: NSNotFound, length: 0))
        await field.viewModel.pendingSearch?.value

        #expect(!field.controller.hasMarkedText)
        #expect(!field.viewModel.isComposing)
        #expect(field.viewModel.query == "日本")
        #expect(field.harness.titles == ["日本語の文書"])

        // Closing mid-composition drops the marked text and the composing state.
        field.compose("ご")
        field.controller.discardMarkedText()
        field.viewModel.didClose()
        #expect(!field.controller.hasMarkedText)
        #expect(!field.viewModel.isComposing)
    }
}
