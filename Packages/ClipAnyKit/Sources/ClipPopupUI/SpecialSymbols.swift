/// "Show special symbols" (F-52): whitespace a row would hide, drawn as visible
/// symbols. Applied when a row is drawn, never to stored content, so it applies to
/// existing items as soon as the setting changes (F-52 AC2).
///
/// Every mapping replaces **one UTF-16 code unit with one UTF-16 code unit** (each
/// symbol is in the Basic Multilingual Plane), so the search's UTF-16 highlight
/// ranges (`SearchHit.titleHighlights`, F-16) still cover the same characters after
/// the mapping.
public enum SpecialSymbols {
    /// A tab, anywhere in the text.
    public static let tab: Character = "\u{21E5}" // ⇥ RIGHTWARDS ARROW TO BAR
    /// A line feed, anywhere in the text; also appended to a row whose text goes on
    /// after its first line (F-50 AC2).
    public static let newline: Character = "\u{23CE}" // ⏎ RETURN SYMBOL
    /// A carriage return, anywhere in the text.
    public static let carriageReturn: Character = "\u{240D}" // ␍ SYMBOL FOR CARRIAGE RETURN
    /// A space or no-break space at the start or the end of the text.
    public static let edgeSpace: Character = "\u{2423}" // ␣ OPEN BOX

    /// `text` with tabs, line breaks and leading and trailing spaces replaced by
    /// their symbols. The result has exactly as many UTF-16 code units as `text`.
    public static func map(_ text: String) -> String {
        let units = Array(text.utf16)
        guard units.contains(where: isSpecial) else { return text }
        // Spaces next to a leading or trailing tab or line break are edge spaces too.
        let firstVisible = units.firstIndex { !isSpecial($0) } ?? units.count
        let lastVisible = units.lastIndex { !isSpecial($0) } ?? -1
        var mapped = units
        for index in mapped.indices {
            let unit = mapped[index]
            if let symbol = symbol(for: unit) {
                mapped[index] = symbol
            } else if isEdgeSpace(unit), index < firstVisible || index > lastVisible {
                mapped[index] = utf16(edgeSpace)
            }
        }
        return String(decoding: mapped, as: UTF16.self)
    }

    private static func symbol(for unit: UTF16.CodeUnit) -> UTF16.CodeUnit? {
        switch unit {
        case 0x09: utf16(tab)
        case 0x0A: utf16(newline)
        case 0x0D: utf16(carriageReturn)
        default: nil
        }
    }

    private static func isEdgeSpace(_ unit: UTF16.CodeUnit) -> Bool {
        unit == 0x20 || unit == 0xA0
    }

    private static func isSpecial(_ unit: UTF16.CodeUnit) -> Bool {
        symbol(for: unit) != nil || isEdgeSpace(unit)
    }

    /// The single UTF-16 code unit of a BMP symbol above.
    private static func utf16(_ symbol: Character) -> UTF16.CodeUnit {
        symbol.utf16.first ?? 0x20
    }
}
