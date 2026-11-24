import CryptoKit
import Foundation

/// The de-duplication key: `SHA256(prefix ‖ canonical)` (architecture §4.3, F-37, EC-12).
public struct ContentHash: Hashable, Sendable {
    public let bytes: Data

    public init(bytes: Data) {
        self.bytes = bytes
    }

    /// SHA-256 of arbitrary bytes.
    public static func sha256(_ data: Data) -> ContentHash {
        ContentHash(bytes: Data(SHA256.hash(data: data)))
    }

    /// Text and rich text: `"t\0"` + the NFC-normalised plain text, not trimmed.
    public static func text(_ plainText: String) -> ContentHash {
        hash(prefix: "t", canonical: Data(plainText.precomposedStringWithCanonicalMapping.utf8))
    }

    /// Files: `"f\0"` + the ordered file paths joined with `\n`.
    public static func files(_ urls: [URL]) -> ContentHash {
        hash(prefix: "f", canonical: Data(urls.map(\.path).joined(separator: "\n").utf8))
    }

    /// One image: `"i\0"` + SHA-256 of its bytes.
    public static func image(_ imageBytes: Data) -> ContentHash {
        images([imageBytes])
    }

    /// Images: `"i\0"` + the SHA-256 of each image's bytes, in order (EC-33).
    public static func images(_ images: [Data]) -> ContentHash {
        hash(prefix: "i", canonical: images.reduce(into: Data()) { $0.append(contentsOf: SHA256.hash(data: $1)) })
    }

    /// Colours: `"c\0"` + the uppercase `#RRGGBB(AA)`.
    public static func color(_ hex: String) -> ContentHash {
        hash(prefix: "c", canonical: Data(hex.uppercased().utf8))
    }

    private static func hash(prefix: String, canonical: Data) -> ContentHash {
        var input = Data(prefix.utf8)
        input.append(0)
        input.append(canonical)
        return sha256(input)
    }
}
