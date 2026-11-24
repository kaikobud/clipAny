import ClipShared

public extension HistoryStore {
    /// F-67: a protected item is spared by the size limit and "Clear" (``Eviction/candidates``)
    /// and keeps its place in the list; "Clear all" removes it.
    func setProtected(_ protected: Bool, for id: ItemID) async throws {
        try await updateItem(id, sql: "UPDATE item SET isProtected = ? WHERE id = ?", [protected, id.rawValue])
    }
}
