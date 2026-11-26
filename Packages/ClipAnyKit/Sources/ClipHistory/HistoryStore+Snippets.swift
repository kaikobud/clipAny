import ClipShared
import Foundation
import GRDB

public extension HistoryStore {
    /// F-64: the item becomes a snippet. It leaves the history list and its pin (key and
    /// order are freed); eviction, "Clear" and "Clear all" never touch it (``Eviction``,
    /// ``clear(_:)``). Only an explicit ``delete(_:)`` removes it, scrubbed (NFR-13).
    func addToSnippets(_ id: ItemID) async throws {
        try await updateItem(id, sql: Self.makeSnippet, [id.rawValue])
    }

    /// F-64: `text` as a new snippet, built like a typed text item. Content is unique
    /// (F-37), so an item with the same text becomes the snippet instead.
    @discardableResult
    func insertSnippet(_ text: String, at date: Date) async throws -> ItemID {
        let id = try await insertManualText(text, at: date)
        try await addToSnippets(id)
        return id
    }

    private static let makeSnippet = """
    UPDATE item SET collection = 'snippet', isPinned = 0, pinOrder = NULL, pinKey = NULL WHERE id = ?
    """
}
