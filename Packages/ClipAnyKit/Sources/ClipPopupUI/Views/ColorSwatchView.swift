import ClipShared
import SwiftUI

/// The HEX colour swatch next to a row's title (F-06 AC1). Its size follows the
/// row's text size (Dynamic Type), and its outline is the system separator colour,
/// so it stays visible on any background (NFR-14). The fill is the item's own colour.
struct ColorSwatchView: View {
    let color: HexColor
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 14

    var body: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(Self.fill(for: color))
            .overlay {
                RoundedRectangle(cornerRadius: 3)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
            }
            .frame(width: side, height: side)
            .accessibilityElement()
            .accessibilityLabel(RowModel.swatchAccessibilityLabel(color))
            .accessibilityIdentifier("colorSwatch")
    }

    /// The swatch's sRGB fill: RGB(255,136,0) for #FF8800; the alpha of #RRGGBBAA.
    static func fill(for color: HexColor) -> Color {
        Color(
            .sRGB,
            red: Double(color.red) / 255,
            green: Double(color.green) / 255,
            blue: Double(color.blue) / 255,
            opacity: Double(color.alpha ?? 255) / 255
        )
    }
}
