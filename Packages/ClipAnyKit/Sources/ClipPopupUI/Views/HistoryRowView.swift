import AppKit
import ClipSettings
import SwiftUI

/// One history row (F-04 AC1, F-20 AC4, F-26 AC1, F-67), drawn with the Appearance options
/// (F-06 swatch, F-16 highlights, F-51 image height, F-52 special symbols). Semantic
/// system colours only, so it works in light and dark mode; with Increase Contrast
/// the ``HighlightColours`` are high-contrast ones and nothing is dimmed (NFR-14).
struct HistoryRowView: View {
    /// F-50 AC1: a row's title is one line, cut at the popup's width with "…" at the end.
    static let titleLineLimit = 1
    static let titleTruncation: Text.TruncationMode = .tail

    let row: RowModel
    let isSelected: Bool
    let options: RowDisplayOptions
    let thumbnail: NSImage?
    /// The source app's icon (F-32 AC2), only with "Show app icons" on.
    var appIcon: NSImage?
    /// What is known of a file item's files (EC-03).
    var missingFiles: MissingFiles?

    var body: some View {
        HStack(spacing: 8) {
            if let appIcon {
                Image(nsImage: appIcon)
                    .resizable()
                    .frame(width: AppIconCache.iconSize.width, height: AppIconCache.iconSize.height)
                    .accessibilityHidden(true)
            }
            if let swatch = row.swatchColor(showHexSwatch: options.showHexSwatch) {
                ColorSwatchView(color: swatch)
            }
            content
            Spacer(minLength: 4)
            if let missingBadge = row.missingBadge(missingFiles) {
                Label(missingBadge, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .lineLimit(1)
                    .fixedSize()
            }
            if row.showsProtectIndicator {
                Image(systemName: "lock.fill")
                    .font(.caption)
                    .opacity(options.increaseContrast ? 1 : 0.8)
            }
            if row.showsPinIndicator {
                Image(systemName: "pin.fill")
                    .font(.caption)
                    .opacity(options.increaseContrast ? 1 : 0.8)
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
        .foregroundStyle(Color(nsColor: isSelected ? selectionColours.text : .labelColor))
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: selectionColours.background))
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint(row.accessibilityHint ?? "")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("historyRow")
    }

    private var selectionColours: HighlightColours {
        .selection(increaseContrast: options.increaseContrast)
    }

    private var rowHeight: CGFloat {
        row.rowHeight(imageHeight: options.imageHeight)
    }

    /// The row's VoiceOver label, plus the swatch's colour (F-06) and the "missing" badge
    /// (EC-03) when shown.
    private var accessibilityLabel: String {
        let swatch = row.swatchColor(showHexSwatch: options.showHexSwatch).map(RowModel.swatchAccessibilityLabel)
        return [row.accessibilityLabel, swatch, row.missingBadge(missingFiles)].compactMap(\.self).joined(separator: ", ")
    }

    @ViewBuilder
    private var content: some View {
        if let thumbnail, let size = row.thumbnailSize(imageHeight: options.imageHeight) {
            Image(nsImage: thumbnail)
                .resizable()
                .interpolation(.medium)
                .frame(width: size.width, height: size.height)
        } else {
            title
                .lineLimit(Self.titleLineLimit)
                .truncationMode(Self.titleTruncation)
        }
    }

    /// The title with the query's matches in the F-16 style; with special symbols
    /// on (F-52), the mapped text keeps the same UTF-16 offsets, so the matches stay
    /// on the same characters.
    private var title: Text {
        let text = row.displayTitle(showSpecialSymbols: options.showSpecialSymbols)
        if row.titleHighlights.isEmpty {
            return Text(text)
        } else {
            return Text(HighlightRenderer.attributedTitle(
                text,
                highlights: row.titleHighlights,
                style: options.highlightStyle,
                increaseContrast: options.increaseContrast
            ))
        }
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(.caption.monospaced())
            .opacity(options.increaseContrast ? 1 : 0.7)
    }
}
