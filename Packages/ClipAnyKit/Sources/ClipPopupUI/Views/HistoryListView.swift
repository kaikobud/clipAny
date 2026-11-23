import AppKit
import ClipSettings
import ClipShared
import SwiftUI

/// The lazily rendered list (NFR-01): only visible rows build views. The selection is
/// kept visible as it moves (F-19, F-50 AC3).
struct HistoryListView: View {
    @Bindable var viewModel: PopupViewModel
    /// The Appearance options every row is drawn with.
    let options: RowDisplayOptions
    let thumbnails: ThumbnailCache
    let appIcons: AppIconCache

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(PopupLayout.entries(for: viewModel.rows)) { entry in
                        if let row = entry.row {
                            HistoryRowView(
                                row: row,
                                isSelected: row.id == viewModel.selection,
                                options: options,
                                thumbnail: thumbnails.image(for: row),
                                appIcon: appIcons.icon(forBundleID: row.appIconBundleID(showAppIcons: options.showAppIcons)),
                                missingFiles: viewModel.missingFiles.state(of: row.summary)
                            )
                            .id(row.id)
                            .onAppear { viewModel.missingFiles.rowDidAppear(row.summary) }
                            .onDisappear { viewModel.missingFiles.rowDidDisappear(row.summary) }
                            .onTapGesture { activate(row.id) }
                            // VoiceOver's press and Full Keyboard Access: same as a click (NFR-14).
                            .accessibilityAction { activate(row.id) }
                        } else {
                            Divider()
                                .padding(.vertical, 4)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, PopupLayout.listVerticalPadding)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(String(
                    localized: "Clipboard items",
                    comment: "VoiceOver: the list of history items in the popup (F-57)."
                ))
            }
            .onChange(of: viewModel.selection) { _, selection in
                if let selection {
                    proxy.scrollTo(selection)
                }
            }
            .onGeometryChange(for: CGFloat.self) { geometry in
                geometry.size.height
            } action: { height in
                viewModel.visibleRowCount = max(1, Int(height / PopupLayout.rowHeight))
            }
        }
        .accessibilityIdentifier("historyList")
    }

    /// A click selects the row and copies it; ⌥ pastes, ⌥⇧ pastes as plain text (F-21–F-23).
    private func activate(_ id: ItemID) {
        let flags = NSEvent.modifierFlags
        let gesture: SelectGesture = if flags.contains(.option) {
            flags.contains(.shift) ? .plain : .alternate
        } else {
            .primary
        }
        viewModel.select(id)
        Task { await viewModel.handle(.select(gesture)) }
    }
}
