import ClipShared
import Foundation

/// One snippet in Settings › Pins (F-64).
public struct SnippetRow: Identifiable, Equatable, Sendable {
    public let id: ItemID
    /// The title the popup shows for it.
    public let title: String
    public let kind: ItemKind
}

// MARK: Snippets (F-64)

public extension PinsSettingsModel {
    /// Adds `text` as a snippet; blank text adds nothing. Returns whether it was added.
    @discardableResult
    func addSnippet(_ text: String) async -> Bool {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        do {
            try await editor.insertSnippet(text, at: Date())
            await refresh()
            return true
        } catch {
            logger.error("adding a snippet failed: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Deletes the snippet, scrubbed like any deleted item (NFR-13): the only way a
    /// snippet goes (AC1).
    func deleteSnippet(_ id: ItemID) async {
        do {
            try await editor.delete([id])
            await refresh()
        } catch {
            logger.error("deleting snippet \(id.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        }
    }
}
