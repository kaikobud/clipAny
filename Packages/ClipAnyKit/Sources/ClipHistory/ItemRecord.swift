import ClipShared
import Foundation
import GRDB

/// A row of `item`. Never leaves ClipHistory; callers get `ClipSummary` (ADR-0001).
struct ItemRecord: Codable, Sendable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "item"

    var id: Int64?
    var kind: String
    var title: String
    var searchText: String
    var ocrText: String?
    var contentHash: Data
    var customTitle: String?
    var isPinned: Bool
    var pinKey: String?
    var pinOrder: Int?
    var copyCount: Int
    /// Seconds since 1970.
    var firstCopiedAt: Double
    /// Seconds since 1970.
    var lastCopiedAt: Double
    var sourceBundleID: String?
    var sourceName: String?
    var sourceIsRemote: Bool
    var byteSize: Int64
    var imageWidth: Int?
    var imageHeight: Int?
    var thumbnail: Data?
    var colorHex: String?
    var fileCount: Int
    // Schema v2 (§4.2).
    /// Seconds since 1970 (F-63).
    var expiresAt: Double?
    /// F-67.
    var isProtected: Bool
    /// An `ItemCollection` raw value (F-64).
    var collection: String
    /// F-50 AC2.
    var hasMoreLines: Bool

    enum Columns {
        static let id = Column(CodingKeys.id)
        static let contentHash = Column(CodingKeys.contentHash)
        static let isPinned = Column(CodingKeys.isPinned)
        static let pinOrder = Column(CodingKeys.pinOrder)
        static let pinKey = Column(CodingKeys.pinKey)
        static let copyCount = Column(CodingKeys.copyCount)
        static let firstCopiedAt = Column(CodingKeys.firstCopiedAt)
        static let lastCopiedAt = Column(CodingKeys.lastCopiedAt)
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}

extension ItemRecord {
    /// A new row for `clip` (copy count 1, first and last copied at capture time).
    init(_ clip: NewClip) {
        self.init(
            id: nil,
            kind: clip.kind.rawValue,
            title: clip.title,
            searchText: String(clip.searchText.prefix(NewClip.searchTextLimit)),
            ocrText: nil,
            contentHash: clip.contentHash.bytes,
            customTitle: nil,
            isPinned: false,
            pinKey: nil,
            pinOrder: nil,
            copyCount: 1,
            firstCopiedAt: clip.capturedAt.timeIntervalSince1970,
            lastCopiedAt: clip.capturedAt.timeIntervalSince1970,
            sourceBundleID: clip.source?.bundleID,
            sourceName: clip.source?.name,
            sourceIsRemote: clip.source?.isRemoteDevice ?? false,
            byteSize: clip.byteSize,
            imageWidth: clip.pixelSize?.width,
            imageHeight: clip.pixelSize?.height,
            thumbnail: clip.thumbnailPNG,
            colorHex: clip.colorHex,
            fileCount: clip.fileCount,
            expiresAt: nil,
            isProtected: false,
            collection: ItemCollection.history.rawValue,
            hasMoreLines: clip.hasMoreLines
        )
    }
}
