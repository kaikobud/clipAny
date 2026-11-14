import Foundation

/// A `#RRGGBB` or `#RRGGBBAA` colour (F-06).
public struct HexColor: Hashable, Sendable {
    public let red: UInt8
    public let green: UInt8
    public let blue: UInt8
    /// `nil` for the six-digit form.
    public let alpha: UInt8?

    public init(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8? = nil) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// Parses `#RRGGBB` or `#RRGGBBAA` (any case), ignoring surrounding whitespace.
    /// Anything else (no `#`, three digits, extra text) is `nil`.
    public init?(_ string: String) {
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("#") else { return nil }
        let digits = Array(trimmed.utf8.dropFirst())
        guard digits.count == 6 || digits.count == 8 else { return nil }
        var components: [UInt8] = []
        var position = 0
        while position < digits.count {
            guard let high = Self.nibble(digits[position]), let low = Self.nibble(digits[position + 1]) else {
                return nil
            }
            components.append(high << 4 | low)
            position += 2
        }
        red = components[0]
        green = components[1]
        blue = components[2]
        alpha = components.count == 4 ? components[3] : nil
    }

    /// The canonical uppercase form, `#RRGGBB` or `#RRGGBBAA`.
    public var hexString: String {
        let parts = [red, green, blue] + (alpha.map { [$0] } ?? [])
        return "#" + parts.map(Self.twoDigits).joined()
    }

    private static func nibble(_ byte: UInt8) -> UInt8? {
        switch byte {
        case UInt8(ascii: "0") ... UInt8(ascii: "9"): byte - UInt8(ascii: "0")
        case UInt8(ascii: "a") ... UInt8(ascii: "f"): byte - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A") ... UInt8(ascii: "F"): byte - UInt8(ascii: "A") + 10
        default: nil
        }
    }

    private static func twoDigits(_ value: UInt8) -> String {
        let digits = Array("0123456789ABCDEF")
        return String([digits[Int(value >> 4)], digits[Int(value & 0x0F)]])
    }
}
