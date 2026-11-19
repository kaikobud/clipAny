import AppKit
import ClipShared
import SwiftUI

/// The preview's content (F-31): the item's full text (scrollable), its RTF with
/// formatting, or its image scaled to fit, then the metadata. HTML is shown as plain
/// text and never rendered (I-05, EC-04). Semantic colours only (light and dark).
struct PreviewView: View {
    @Bindable var model: PreviewModel
    var appIcons = AppIconCache()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.isEditing {
                PreviewEditor(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                if model.ocrText != nil {
                    Button(String(localized: "Copy text", comment: "Preview button: copies the text recognised in an image (F-18).")) {
                        Task { await model.copyOCRText() }
                    }
                    .controlSize(.small)
                    .accessibilityHint(String(
                        localized: "Copies the text recognised in this image.",
                        comment: "VoiceOver hint of the preview's Copy text button (F-18)."
                    ))
                    .accessibilityIdentifier("previewCopyTextButton")
                }
                if model.canEdit {
                    Button(String(localized: "Edit", comment: "Preview button: edit the text of a pinned item (F-29).")) {
                        model.beginEditing()
                    }
                    .controlSize(.small)
                    .accessibilityHint(String(
                        localized: "Changes the text this pin pastes.",
                        comment: "VoiceOver hint of the preview's Edit button (F-29)."
                    ))
                    .accessibilityIdentifier("previewEditButton")
                }
            }
            if case .text(_, truncated: true) = model.body {
                Text(String(localized: "Showing the first 2 MB.", comment: "Preview: a long text is cut for display (EC-01)."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("previewTruncatedNote")
            }
            if let metadata = model.metadata {
                Divider()
                PreviewMetadataGrid(
                    metadata: metadata,
                    sourceIcon: model.showsAppIcon ? appIcons.icon(forBundleID: metadata.sourceBundleID) : nil
                )
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(
            localized: "Item preview",
            comment: "Title of the preview panel beside the popup (read by VoiceOver, F-31)."
        ))
        .accessibilityIdentifier("previewContent")
    }

    @ViewBuilder
    private var content: some View {
        switch model.body {
        case .none:
            ProgressView()
                .controlSize(.small)
                .accessibilityLabel(String(localized: "Loading the preview", comment: "VoiceOver: the preview's content is loading."))
        case let .text(text, _):
            PreviewTextView(item: model.item) {
                NSAttributedString(string: text, attributes: PreviewTextView.plainAttributes)
            }
        case let .richText(attributed):
            PreviewTextView(item: model.item) {
                (try? NSAttributedString(attributed, including: \.appKit)) ?? NSAttributedString(attributed)
            }
        case let .image(data):
            if let image = NSImage(data: data) {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .accessibilityLabel(String(
                        localized: "Image",
                        comment: "VoiceOver: the kind of a history item, and the image in the preview (F-31)."
                    ))
                    .accessibilityIdentifier("previewImage")
            } else {
                unavailable
            }
        case .unavailable:
            unavailable
        }
    }

    private var unavailable: some View {
        Text(String(localized: "No preview available.", comment: "Preview: the content can't be shown."))
            .foregroundStyle(.secondary)
    }
}

/// The editor for a text pin (F-29 AC2): the draft, Save (⌘S or ⌘↩) and Cancel
/// (Esc), and the reason when a save was refused.
private struct PreviewEditor: View {
    @Bindable var model: PreviewModel
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextEditor(text: $model.draft)
                .font(.body)
                .scrollContentBackground(.hidden)
                .focused($focused)
                .accessibilityLabel(String(
                    localized: "Pin text",
                    comment: "VoiceOver: the editor for a pinned item's text in the preview (F-29)."
                ))
                .accessibilityIdentifier("previewEditor")
            if let error = model.editError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("previewEditError")
            }
            HStack {
                Spacer()
                Button(String(localized: "Cancel", comment: "Alert button.")) {
                    model.cancelEditing()
                }
                .keyboardShortcut(.cancelAction)
                .accessibilityIdentifier("previewCancelEditButton")
                Button(String(localized: "Save", comment: "Preview button: save the edited text of a pinned item (F-29).")) {
                    Task { await model.saveEdit() }
                }
                .keyboardShortcut("s", modifiers: .command)
                .disabled(model.isSaving)
                .accessibilityIdentifier("previewSaveEditButton")
            }
            .controlSize(.small)
        }
        .onAppear { focused = true }
    }
}

/// Source app, copy times, copy count, and for images the pixel size; the byte size.
private struct PreviewMetadataGrid: View {
    let metadata: PreviewMetadata
    /// The source app's icon, with "Show app icons" on (F-32).
    let sourceIcon: NSImage?

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 2) {
            GridRow {
                Text(String(localized: "Source", comment: "Preview metadata: the app the item was copied from (F-31)."))
                    .foregroundStyle(.secondary)
                HStack(spacing: 4) {
                    if let sourceIcon {
                        Image(nsImage: sourceIcon)
                            .resizable()
                            .frame(width: AppIconCache.iconSize.width, height: AppIconCache.iconSize.height)
                            .accessibilityHidden(true)
                    }
                    Text(metadata.source ?? String(localized: "Unknown", comment: "Preview metadata: the source app isn't known."))
                        .textSelection(.enabled)
                }
            }
            .accessibilityElement(children: .combine)
            row(
                String(localized: "First copied", comment: "A sort order (Settings › Storage, F-36) and a preview metadata label (F-31)."),
                metadata.firstCopied.formatted(date: .abbreviated, time: .shortened)
            )
            row(
                String(localized: "Last copied", comment: "A sort order (Settings › Storage, F-36) and a preview metadata label (F-31)."),
                metadata.lastCopied.formatted(date: .abbreviated, time: .shortened)
            )
            row(
                String(localized: "Copies", comment: "Preview metadata: how often the item was copied (F-31)."),
                metadata.copyCount.formatted()
            )
            if let dimensions = metadata.dimensionsText {
                row(String(localized: "Dimensions", comment: "Preview metadata: an image's size in pixels (F-31 AC2)."), dimensions)
            }
            row(String(localized: "Size", comment: "Preview metadata: the item's size in bytes (F-31 AC2)."), metadata.sizeText)
        }
        .font(.caption)
        .accessibilityIdentifier("previewMetadata")
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label)
                .foregroundStyle(.secondary)
            Text(value)
                .textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A read-only, scrollable `NSTextView`: it lays out long text lazily, which a
/// SwiftUI `Text` can't do for megabytes (EC-01). The text is set once per item.
private struct PreviewTextView: NSViewRepresentable {
    let item: ItemID?
    let text: () -> NSAttributedString

    final class Coordinator {
        var shownItem: ItemID?
    }

    static let plainAttributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: NSFont.systemFontSize),
        .foregroundColor: NSColor.labelColor,
    ]

    func makeNSView(context _: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        if let textView = scrollView.documentView as? NSTextView {
            textView.isEditable = false
            textView.isSelectable = true
            textView.drawsBackground = false
            textView.isRichText = true
            textView.usesAdaptiveColorMappingForDarkAppearance = true
            textView.textContainerInset = NSSize(width: 2, height: 4)
            textView.layoutManager?.allowsNonContiguousLayout = true
            textView.setAccessibilityIdentifier("previewText")
            textView.setAccessibilityLabel(String(localized: "Preview text", comment: "VoiceOver: the text shown in the preview (F-31)."))
        }
        return scrollView
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView,
              context.coordinator.shownItem != item || textView.string.isEmpty
        else { return }
        context.coordinator.shownItem = item
        textView.textStorage?.setAttributedString(text())
        textView.scrollToBeginningOfDocument(nil)
    }
}
