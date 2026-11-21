import AppKit
import ClipSettings
import SwiftUI

/// One history row (F-04 AC1, F-20 AC4, F-26 AC1). Semantic system colours only, so it
/// works in light and dark mode and with Increase Contrast (NFR-14).
struct HistoryRowView: View {
    /// F-50 AC1: a row's title is one line, cut at the popup's width with "…" at the end.
    static let titleLineLimit = 1
    static let titleTruncation: Text.TruncationMode = .tail

    let row: RowModel
    let isSelected: Bool
    let imageHeight: Int
    let highlightStyle: HighlightStyle
    let thumbnail: NSImage?
    /// The source app's icon (F-32 AC2), only with "Show app icons" on.
    var appIcon: NSImage?

    var body: some View {
        HStack(spacing: 8) {
            if let appIcon {
                Image(nsImage: appIcon)
                    .resizable()
                    .frame(width: AppIconCache.iconSize.width, height: AppIconCache.iconSize.height)
                    .accessibilityHidden(true)
            }
            content
            Spacer(minLength: 4)
            if row.showsPinIndicator {
                Image(systemName: "pin.fill")
                    .font(.caption)
                    .opacity(0.8)
            }
            if let pinKeyHint = row.pinKeyHint {
                hint(pinKeyHint)
            }
            if let shortcutHint = row.shortcutHint {
                hint(shortcutHint)
            }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: rowHeight)
        .foregroundStyle(isSelected ? Color(nsColor: .alternateSelectedControlTextColor) : Color(nsColor: .labelColor))
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: .selectedContentBackgroundColor))
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(row.accessibilityLabel)
        .accessibilityHint(row.accessibilityHint ?? "")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("historyRow")
    }

    private var rowHeight: CGFloat {
        row.thumbnailPNG == nil ? PopupLayout.rowHeight : PopupLayout.imageRowHeight(imageHeight: imageHeight)
    }

    @ViewBuilder
    private var content: some View {
        if let thumbnail, let size = row.thumbnailSize(imageHeight: imageHeight) {
            Image(nsImage: thumbnail)
                .resizable()
                .interpolation(.medium)
                .frame(width: size.width, height: size.height)
                .padding(.vertical, 3)
        } else {
            title
                .lineLimit(Self.titleLineLimit)
                .truncationMode(Self.titleTruncation)
        }
    }

    /// The title with the query's matches in the F-16 style.
    private var title: Text {
        if row.titleHighlights.isEmpty {
            Text(row.title)
        } else {
            Text(HighlightRenderer.attributedTitle(row.title, highlights: row.titleHighlights, style: highlightStyle))
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.caption.monospaced())
            .opacity(0.7)
    }
}
