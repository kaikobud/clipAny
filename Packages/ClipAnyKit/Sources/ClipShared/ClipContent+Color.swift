// AppKit is imported for `NSColor` only: decoding the colour archive and converting
// it to sRGB. No UI is used here; both are safe off the main thread.
import AppKit

public extension ClipContent {
    /// The sRGB hex of the item's native colour (F-06 AC3): the first colour type whose
    /// bytes decode to an `NSColor` that converts to sRGB, as `#RRGGBB`, or `#RRGGBBAA`
    /// when alpha < 1. `nil` without a colour type or when none decodes. The capture
    /// title, the plain paste and the preview all use it.
    var nativeColorHex: String? {
        for type in PasteboardType.colorTypes {
            if let representation = firstRepresentation(of: type), let hex = NativeColor.hex(fromArchive: representation.data) {
                return hex
            }
        }
        return nil
    }
}

/// Decodes a native colour from the pasteboard (F-06 AC3).
public enum NativeColor {
    /// The sRGB hex of an `NSColor` keyed archive, each component rounded to the nearest
    /// 8-bit value; `nil` for other data or a colour with no sRGB form (a pattern).
    public static func hex(fromArchive data: Data) -> String? {
        guard let color = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: data),
              let srgb = color.usingColorSpace(.sRGB)
        else { return nil }
        let alpha = byte(srgb.alphaComponent)
        return HexColor(
            red: byte(srgb.redComponent),
            green: byte(srgb.greenComponent),
            blue: byte(srgb.blueComponent),
            alpha: alpha < UInt8.max ? alpha : nil
        ).hexString
    }

    /// `value` clamped to 0…1 (an out-of-gamut component can fall outside) and scaled.
    private static func byte(_ value: CGFloat) -> UInt8 {
        guard value.isFinite else { return 0 }
        return UInt8((min(max(value, 0), 1) * 255).rounded())
    }
}
