import ClipShared
import SwiftUI

/// Settings › Pins (F-28, F-29): every pin with its title (renamable), its shortcut
/// key (a menu of the allowed keys no other pin uses, plus None) and a preview of
/// its content. Drag a row to reorder the pins; VoiceOver and keyboard users get
/// "Move up" / "Move down" actions. Below the pins, the snippets (F-64).
struct PinsTab: View {
    @Bindable var model: PinsSettingsModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.pins.isEmpty {
                Text(String(
                    localized: "No pinned items. Pin an item in the popup with ⌥P.",
                    comment: "Settings › Pins: shown when nothing is pinned (F-26)."
                ))
                .settingsNoteStyle()
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, minHeight: 60)
                .accessibilityIdentifier("pinsEmptyState")
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    header
                    List {
                        ForEach(model.pins) { pin in
                            PinRowView(pin: pin, model: model)
                        }
                        .onMove { source, destination in
                            Task { await model.move(fromOffsets: source, toOffset: destination) }
                        }
                    }
                    .accessibilityLabel(String(
                        localized: "Pinned items",
                        comment: "Settings: where pinned items are listed in the popup (F-27)."
                    ))
                    .accessibilityIdentifier("pinsList")
                    Text(String(
                        localized: "Drag a pin to change its place in the popup. A pin’s key selects it with ⌘ while the popup is open.",
                        comment: "Settings › Pins: explanation under the list (F-28, F-29)."
                    ))
                    .font(.caption)
                    .settingsNoteStyle()
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            SnippetsSection(model: model)
        }
        .padding()
        // A container, so the tab's own identifier (SettingsRootView) doesn't replace
        // the empty state's when that is the only element.
        .accessibilityElement(children: .contain)
        .task { await model.follow() }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text(String(localized: "Title", comment: "Settings › Pins: column title (F-29)."))
                .frame(minWidth: 160, alignment: .leading)
            Text(String(localized: "Key", comment: "Settings › Pins: column title, the pin's shortcut key (F-28)."))
                .frame(width: 90, alignment: .leading)
            Text(String(localized: "Content", comment: "Settings › Pins: column title, a preview of the pin's content."))
            Spacer()
        }
        .font(.caption)
        .settingsNoteStyle()
        .padding(.horizontal, 28)
        .accessibilityHidden(true)
    }
}

/// One pin: drag handle, title field, key menu and content preview.
private struct PinRowView: View {
    let pin: PinRow
    let model: PinsSettingsModel
    @State private var draft = ""
    @FocusState private var isEditing: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            TextField(
                String(localized: "Title", comment: "Settings › Pins: column title (F-29)."),
                text: $draft,
                prompt: Text(pin.preview)
            )
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .frame(minWidth: 160)
            .focused($isEditing)
            .onSubmit(commitTitle)
            .onChange(of: isEditing) { _, editing in
                if !editing {
                    commitTitle()
                }
            }
            .accessibilityLabel(String(
                localized: "Title of the pin \(pin.preview)",
                comment: "VoiceOver: the custom title field of a pin in Settings › Pins. The argument is the pin's content."
            ))
            .accessibilityIdentifier("pinTitleField")
            Picker(
                String(localized: "Key", comment: "Settings › Pins: column title, the pin's shortcut key (F-28)."),
                selection: Binding(get: { pin.key }, set: { key in Task { await model.setKey(key, for: pin.id) } })
            ) {
                ForEach(model.keyOptions(for: pin.id), id: \.self) { key in
                    Text(PinsSettingsModel.title(of: key)).tag(key)
                }
            }
            .labelsHidden()
            .frame(width: 90)
            .accessibilityLabel(String(
                localized: "Shortcut key of the pin \(pin.title)",
                comment: "VoiceOver: the key menu of a pin in Settings › Pins (F-28). The argument is the pin's title."
            ))
            .accessibilityIdentifier("pinKeyPicker")
            Text(pin.preview)
                .lineLimit(1)
                .truncationMode(.tail)
                .settingsNoteStyle()
                .accessibilityLabel(String(
                    localized: "Content: \(pin.preview)",
                    comment: "VoiceOver: the content preview of a pin in Settings › Pins. The argument is the content's first line."
                ))
        }
        .padding(.vertical, 2)
        .onAppear { draft = pin.customTitle ?? "" }
        .onChange(of: pin.customTitle) { _, title in
            if !isEditing {
                draft = title ?? ""
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text(String(
            localized: "Move up",
            comment: "VoiceOver action: move a pin up in Settings › Pins (F-29 AC3)."
        ))) {
            move(by: -1)
        }
        .accessibilityAction(named: Text(String(
            localized: "Move down",
            comment: "VoiceOver action: move a pin down in Settings › Pins (F-29 AC3)."
        ))) {
            move(by: 1)
        }
    }

    private func commitTitle() {
        guard draft != (pin.customTitle ?? "") else { return }
        let title = draft
        Task { await model.rename(pin.id, to: title) }
    }

    private func move(by offset: Int) {
        guard let index = model.pins.firstIndex(where: { $0.id == pin.id }) else { return }
        let target = index + offset
        guard model.pins.indices.contains(target) else { return }
        Task { await model.move(fromOffsets: IndexSet(integer: index), toOffset: offset > 0 ? target + 1 : target) }
    }
}
