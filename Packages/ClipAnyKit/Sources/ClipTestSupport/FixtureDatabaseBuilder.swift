import ClipShared
import Foundation

/// The content of the committed v1 fixture database
/// (`Packages/ClipAnyKit/Tests/Fixtures/history-v1.sqlite`, architecture §4.6, T-044):
/// 20 items, 2 of them pinned, and 1 image whose representation names a blob file
/// that doesn't exist (a crash between unlink and commit, or a lost file).
///
/// It only produces SQL, so this module needs no SQLite library. `MigrationTests`
/// applies the real `v1_initial` migration to an empty database, runs
/// ``insertSQL()`` and commits the result; later migrations must open it unchanged.
public enum FixtureDatabaseBuilder {
    /// One item row and its single representation.
    public struct Item: Sendable {
        public let id: Int
        public let kind: ItemKind
        public let title: String
        public let isPinned: Bool
        public let pinKey: PinKey?
        public let pinOrder: Int?
        public let copyCount: Int
        public let firstCopiedAt: Double
        public let lastCopiedAt: Double
        /// `nil` for an image: its bytes are in the (missing) blob.
        public let text: String?
        /// Pixel width and height of an image.
        public let imageSize: [Int]?
        public let blobName: String?
        public let byteSize: Int
    }

    /// The item ids that are pinned, in pin order.
    public static let pinnedIDs = [3, 7]
    /// The image item, whose blob file is missing.
    public static let imageID = 20
    /// The missing blob's file name.
    public static let missingBlobName = "8E0C5A7B-3F7D-4E51-9B5E-2A6B1C9D0F11.bin"
    /// Seconds since 1970 of item 1's copy; item n was copied n − 1 minutes later.
    public static let epoch = 1_800_000_000.0

    public static var items: [Item] {
        (1 ... 20).map { id in
            let time = epoch + Double(id - 1) * 60
            if id == imageID {
                return Item(
                    id: id, kind: .image, title: "Screenshot 1920 × 1080", isPinned: false, pinKey: nil, pinOrder: nil,
                    copyCount: 1, firstCopiedAt: time, lastCopiedAt: time, text: nil,
                    imageSize: [1920, 1080], blobName: missingBlobName, byteSize: 300_000
                )
            }
            let text = "Fixture item \(id)"
            let pinIndex = pinnedIDs.firstIndex(of: id)
            return Item(
                id: id, kind: .text, title: text, isPinned: pinIndex != nil,
                pinKey: pinIndex.flatMap { PinKey(rawValue: ["B", "C"][$0]) }, pinOrder: pinIndex,
                copyCount: id.isMultiple(of: 5) ? 3 : 1, firstCopiedAt: time, lastCopiedAt: time + (id.isMultiple(of: 5) ? 30 : 0),
                text: text, imageSize: nil, blobName: nil, byteSize: Data(text.utf8).count
            )
        }
    }

    /// `INSERT`s for every item and representation of the v1 schema (architecture §4.1).
    public static func insertSQL() -> String {
        items.map { item in
            let hash = item.text.map { ContentHash.text($0) } ?? ContentHash.sha256(Data(missingBlobName.utf8))
            let itemRow = """
            INSERT INTO item (id, kind, title, searchText, contentHash, isPinned, pinKey, pinOrder, copyCount, \
            firstCopiedAt, lastCopiedAt, sourceBundleID, sourceName, byteSize, imageWidth, imageHeight, fileCount) VALUES (\
            \(item.id), \(quoted(item.kind.rawValue)), \(quoted(item.title)), \(quoted(item.text ?? "")), \(hex(hash.bytes)), \
            \(item.isPinned ? 1 : 0), \(item.pinKey.map { quoted($0.rawValue) } ?? "NULL"), \(item.pinOrder.map(String.init) ?? "NULL"), \
            \(item.copyCount), \(item.firstCopiedAt), \(item.lastCopiedAt), 'com.example.editor', 'Editor', \(item.byteSize), \
            \(item.imageSize.map { String($0[0]) } ?? "NULL"), \(item.imageSize.map { String($0[1]) } ?? "NULL"), 0);
            """
            let type = item.kind == .image ? PasteboardType.png : PasteboardType.plainText
            let data = item.text.map { hex(Data($0.utf8)) } ?? "NULL"
            let representation = """
            INSERT INTO representation (itemId, pbIndex, type, ordinal, inlineData, blobName, byteSize) VALUES (\
            \(item.id), 0, \(quoted(type)), 0, \(data), \(item.blobName.map(quoted) ?? "NULL"), \(item.byteSize));
            """
            return itemRow + "\n" + representation
        }.joined(separator: "\n")
    }

    private static func quoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "''") + "'"
    }

    private static func hex(_ data: Data) -> String {
        "X'" + data.map { String(format: "%02X", $0) }.joined() + "'"
    }
}
