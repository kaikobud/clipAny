import ClipShared
import Foundation

/// The JSON export file (F-62), version 1, UTF-8:
/// `{ "format": "clipany-export", "version": 1, "items": [ … ] }`.
///
/// Every item keeps its content (each representation's type and bytes, base64), its
/// timestamps, copy count, pin (flag, key, order), custom title, collection and
/// protection, and the content hash the store de-duplicates by (F-37). Per-item expiry
/// isn't exported. Items are in the order they were stored, so equal timestamps keep
/// their order after an import.
struct ExportFile: Codable, Equatable {
    static let formatName = "clipany-export"
    static let currentVersion = 1

    var format: String
    var version: Int
    var items: [ExportItem]
}

struct ExportItem: Codable, Equatable {
    var kind: String
    var title: String
    var customTitle: String?
    /// Hex SHA-256, as the store keeps it.
    var contentHash: String
    var types: [ExportRepresentation]
    /// Seconds since 1970, as the store keeps them.
    var firstCopiedAt: Double
    var lastCopiedAt: Double
    var copyCount: Int
    var pinned: Bool
    var pinKey: String?
    var pinOrder: Int?
    var collection: String
    var isProtected: Bool
    var source: ExportSource?
    var searchText: String
    var ocrText: String?
    var colorHex: String?
    var fileCount: Int
    var imageWidth: Int?
    var imageHeight: Int?
    /// Base64 PNG.
    var thumbnail: String?
}

struct ExportRepresentation: Codable, Equatable {
    /// The pasteboard item the representation belongs to (several files or images in one copy).
    var item: Int
    var type: String
    var base64: String
}

struct ExportSource: Codable, Equatable {
    var bundleID: String?
    var name: String
    var isRemoteDevice: Bool
}

/// Why a file can't be imported. Nothing is changed when any of these is thrown (AC3).
public enum HistoryImportError: Error, Equatable, LocalizedError {
    case notAnExport
    case unsupportedVersion(Int)
    case invalidItem(Int, String)

    public var errorDescription: String? {
        switch self {
        case .notAnExport:
            String(
                localized: "The file isn’t a clipAny export.",
                comment: "Settings › Storage: importing a file that isn't a clipAny export (F-62)."
            )
        case let .unsupportedVersion(version):
            String(
                localized: "The file is from a newer version of clipAny (format \(version)).",
                comment: "Settings › Storage: importing an export of a later format version (F-62). The argument is the version."
            )
        case let .invalidItem(index, _):
            String(
                localized: "Item \(index) of the file is damaged. Nothing was imported.",
                comment: "Settings › Storage: an item of the imported file is invalid (F-62). The argument is its number, from 1."
            )
        }
    }
}

extension ContentHash {
    var hex: String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    /// A 32-byte hash from 64 hex digits; `nil` otherwise.
    init?(hex: String) {
        guard hex.count == 64 else { return nil }
        var bytes = Data(capacity: 32)
        var index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index ..< next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        self.init(bytes: bytes)
    }
}
