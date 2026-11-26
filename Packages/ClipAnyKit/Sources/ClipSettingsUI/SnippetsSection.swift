import ClipShared
import SwiftUI

/// Settings › Pins › Snippets (F-64): texts kept apart from the history, never evicted
/// or cleared, shown in the popup with ⌘0. A new snippet is typed here (or an item is
/// added from the popup's preview); a snippet goes only when it is deleted here or in
/// the popup.
struct SnippetsSection: View {
    let model: PinsSettingsModel
    @State private var draft = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(localized: "Snippets", comment: "Popup header while ⌘0 shows the snippets (F-64)."))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if model.snippets.isEmpty {
                Text(String(
                    localized: "No snippets. Snippets are kept apart from the history and never cleared; ⌘0 shows them in the popup.",
                    comment: "Settings › Pins: shown when there is no snippet (F-64)."
                ))
                .settingsNoteStyle()
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("snippetsEmptyState")
            } else {
                List(model.snippets) { snippet in
                    SnippetRowView(snippet: snippet, model: model)
                }
                .frame(minHeight: 90)
                .accessibilityLabel(String(localized: "Snippets", comment: "Popup header while ⌘0 shows the snippets (F-64)."))
                .accessibilityIdentifier("snippetsList")
            }
            HStack {
                TextField(
                    String(localized: "New snippet", comment: "Settings › Pins: the field for a new snippet's text (F-64)."),
                    text: $draft
                )
                .textFieldStyle(.roundedBorder)
                .onSubmit(add)
                .accessibilityIdentifier("newSnippetField")
                Button(String(localized: "Add Snippet", comment: "Settings › Pins: adds the typed text as a snippet (F-64)."), action: add)
                    .accessibilityIdentifier("addSnippetButton")
            }
        }
    }

    private func add() {
        let text = draft
        Task {
            if await model.addSnippet(text) {
                draft = ""
            }
        }
    }
}

/// One snippet: its title and a delete button.
private struct SnippetRowView: View {
    let snippet: SnippetRow
    let model: PinsSettingsModel

    var body: some View {
        HStack {
            Text(snippet.title)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer()
            Button {
                Task { await model.deleteSnippet(snippet.id) }
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help(String(localized: "Delete snippet", comment: "Settings › Pins: tooltip of a snippet's delete button (F-64)."))
            .accessibilityLabel(String(
                localized: "Delete the snippet \(snippet.title)",
                comment: "VoiceOver: a snippet's delete button in Settings › Pins (F-64). The argument is the snippet's title."
            ))
            .accessibilityIdentifier("snippetDeleteButton")
        }
        .accessibilityElement(children: .contain)
    }
}
