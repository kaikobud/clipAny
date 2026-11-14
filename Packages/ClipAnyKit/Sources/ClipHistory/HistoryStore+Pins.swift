import ClipShared
import Foundation
import GRDB

extension HistoryStore: HistoryEditing {
    /// F-26. Pinning appends to the pins (`pinOrder = max + 1`); unpinning returns the
    /// item to the list and clears its order and key. Pin keys are assigned by the
    /// caller (T-057); v1 passes `nil`. A key held by another pin moves to this one.
    public func setPinned(_ pinned: Bool, for id: ItemID, key: PinKey?) async throws {
        try await writer.write { database in
            guard let isPinned = try Bool.fetchOne(database, sql: "SELECT isPinned FROM item WHERE id = ?", arguments: [id.rawValue])
            else { throw HistoryStoreError.notFound(id) }
            guard pinned else {
                try database.execute(
                    sql: "UPDATE item SET isPinned = 0, pinOrder = NULL, pinKey = NULL WHERE id = ?",
                    arguments: [id.rawValue]
                )
                return
            }
            if !isPinned {
                let next = try Int.fetchOne(database, sql: "SELECT COALESCE(MAX(pinOrder), -1) + 1 FROM item WHERE isPinned = 1") ?? 0
                try database.execute(sql: "UPDATE item SET isPinned = 1, pinOrder = ? WHERE id = ?", arguments: [next, id.rawValue])
            }
            try Self.assignPinKey(key, to: id, in: database)
        }
    }

    /// F-28: sets or clears a pin's key; a key held by another pin moves to this one.
    public func setPinKey(_ key: PinKey?, for id: ItemID) async throws {
        try await writer.write { database in
            guard try Bool.fetchOne(database, sql: "SELECT isPinned FROM item WHERE id = ?", arguments: [id.rawValue]) == true else {
                throw HistoryStoreError.notFound(id)
            }
            try Self.assignPinKey(key, to: id, in: database)
        }
    }

    /// F-29 AC1: a custom row title; `nil` or blank restores the captured title.
    public func setCustomTitle(_ title: String?, for id: ItemID) async throws {
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = trimmed?.isEmpty == false ? trimmed : nil
        try await updateItem(id, sql: "UPDATE item SET customTitle = ? WHERE id = ?", [value, id.rawValue])
    }

    /// F-29 AC3: moves a pin to `index` (clamped) among the pins and renumbers them.
    public func movePin(_ id: ItemID, to index: Int) async throws {
        try await writer.write { database in
            var order = try Int64.fetchAll(database, sql: "SELECT id FROM item WHERE isPinned = 1 ORDER BY pinOrder, id")
            guard let current = order.firstIndex(of: id.rawValue) else { throw HistoryStoreError.notFound(id) }
            order.remove(at: current)
            order.insert(id.rawValue, at: min(max(index, 0), order.count))
            for (position, pinID) in order.enumerated() {
                try database.execute(sql: "UPDATE item SET pinOrder = ? WHERE id = ?", arguments: [position, pinID])
            }
        }
    }

    static func assignPinKey(_ key: PinKey?, to id: ItemID, in database: Database) throws {
        if let key {
            try database.execute(
                sql: "UPDATE item SET pinKey = NULL WHERE pinKey = ? AND id <> ?",
                arguments: [key.rawValue, id.rawValue]
            )
        }
        try database.execute(sql: "UPDATE item SET pinKey = ? WHERE id = ?", arguments: [key?.rawValue, id.rawValue])
    }
}
