/// A pin's shortcut key, triggered as ⌘ + key (F-28, interpretation I-07).
///
/// Allowed: B–Z except V, W and Z (A is excluded too), plus `[ ] ; ' . / - = \`.
/// Digits are reserved for quick select. Letters are stored uppercase.
public struct PinKey: Hashable, Sendable, Codable, RawRepresentable, CustomStringConvertible {
    public let rawValue: String

    private static let excludedLetters: Set<Character> = ["A", "V", "W", "Z"]
    private static let symbols: [String] = ["[", "]", ";", "'", ".", "/", "-", "=", "\\"]

    /// Every allowed key: the 22 letters in alphabetical order, then the 9 symbols.
    public static let allowed: [PinKey] = {
        let letters = (UnicodeScalar("A").value ... UnicodeScalar("Z").value)
            .compactMap(UnicodeScalar.init)
            .map(Character.init)
            .filter { !excludedLetters.contains($0) }
            .map(String.init)
        return (letters + symbols).map(PinKey.init(unchecked:))
    }()

    private static let allowedRawValues = Set(allowed.map(\.rawValue))

    /// `nil` for A, V, W, Z, digits and anything else not in ``allowed``.
    /// Lowercase letters are accepted and stored uppercase.
    public init?(rawValue: String) {
        let normalized = rawValue.uppercased()
        guard Self.allowedRawValues.contains(normalized) else { return nil }
        self.rawValue = normalized
    }

    private init(unchecked rawValue: String) {
        self.rawValue = rawValue
    }

    public var description: String {
        rawValue
    }
}
