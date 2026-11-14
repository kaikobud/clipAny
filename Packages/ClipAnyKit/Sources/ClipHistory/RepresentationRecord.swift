import Foundation
import GRDB

/// A row of `representation`: inline bytes (≤ 256 KB) or a blob file name (ADR-0010).
struct RepresentationRecord: Codable, Sendable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "representation"

    var id: Int64?
    var itemId: Int64
    var pbIndex: Int
    var type: String
    var ordinal: Int
    var inlineData: Data?
    var blobName: String?
    var byteSize: Int64

    enum Columns {
        static let itemId = Column(CodingKeys.itemId)
        static let blobName = Column(CodingKeys.blobName)
        static let pbIndex = Column(CodingKeys.pbIndex)
        static let ordinal = Column(CodingKeys.ordinal)
    }

    mutating func didInsert(_ inserted: InsertionSuccess) {
        id = inserted.rowID
    }
}
