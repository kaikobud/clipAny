import ClipSearch
import ClipSettings
import ClipShared
import Foundation
import os

/// What the F-60 Shortcuts actions do (architecture §3.12). The App Intents in
/// `Intents/` are thin: they reach this service through ``AppEnvironment/current``
/// and call one method. Tests drive the service directly, with the real store.
///
/// - Positions are 1-based in the order I-13 defines: the unpinned items in the
///   current sort order, then the pins (`HistoryReading.summary(at:sort:)`), so
///   item 1 is the newest copy under "Last copied" whatever the pin placement.
/// - "Selected" is the popup's selection while it is open, else item 1 (I-13).
/// - Delete scrubs, like ⌥⌫ in the popup (`HistoryEditing.delete`, NFR-13).
/// - Clear removes the unpinned items through the app's one clear path (F-43, F-45),
///   without the confirmation alert: a shortcut runs unattended.
/// - Item text is never logged (architecture §6).
@MainActor
final class IntentsService {
    private let reader: any HistoryReading
    private let editor: any HistoryEditing
    private let search: any SearchServing
    private let settings: SettingsStore
    private let popupSelection: @MainActor () -> ItemID?
    private let clear: @MainActor (ClearScope) async -> Void
    private let logger = Log.logger(.intents)

    /// - Parameters:
    ///   - popupSelection: the popup's selected item while it is open, else `nil`.
    ///   - clear: the app's clear path (`PopupCoordinator.performClear`).
    init(
        reader: any HistoryReading,
        editor: any HistoryEditing,
        search: any SearchServing,
        settings: SettingsStore,
        popupSelection: @escaping @MainActor () -> ItemID?,
        clear: @escaping @MainActor (ClearScope) async -> Void
    ) {
        self.reader = reader
        self.editor = editor
        self.search = search
        self.settings = settings
        self.popupSelection = popupSelection
        self.clear = clear
    }

    /// "Get clipAny item": the text of the item at `position` (F-60 AC1).
    func itemText(atPosition position: Int) async throws -> String {
        try await text(of: summary(atPosition: position))
    }

    /// "Get selected clipAny item" (F-60 AC3).
    func selectedItemText() async throws -> String {
        if let id = popupSelection(), let summary = try await reader.summaries(sort: settings.sortOrder).first(where: { $0.id == id }) {
            return try await text(of: summary)
        }
        guard let first = try await reader.summary(at: 1, sort: settings.sortOrder) else { throw IntentsError.emptyHistory }
        return try await text(of: first)
    }

    /// "Delete clipAny item": scrubs the item at `position` (F-60 AC4, NFR-13).
    /// Returns its title.
    @discardableResult
    func deleteItem(atPosition position: Int) async throws -> String {
        let summary = try await summary(atPosition: position)
        try await editor.delete([summary.id])
        await search.remove([summary.id])
        logger.info("deleted item \(summary.id.rawValue, privacy: .public) at position \(position, privacy: .public)")
        return summary.displayTitle
    }

    /// "Clear clipAny history": the unpinned items; pins stay (F-60 AC2, F-30).
    func clearHistory() async {
        await clear(.unpinned)
        logger.info("history cleared from Shortcuts")
    }

    private func summary(atPosition position: Int) async throws -> ClipSummary {
        if position >= 1, let summary = try await reader.summary(at: position, sort: settings.sortOrder) {
            return summary
        }
        // Positions count the history only, not the snippets (F-64).
        let count = try await reader.summaries(sort: settings.sortOrder).filter { $0.collection == .history }.count
        throw count == 0 ? IntentsError.emptyHistory : IntentsError.positionOutOfRange(position, count: count)
    }

    /// The item's plain text; its title for images and files.
    private func text(of summary: ClipSummary) async throws -> String {
        let content = try await reader.content(for: summary.id)
        return content.plainText ?? summary.displayTitle
    }
}

/// Why a Shortcuts action failed; Shortcuts shows the description.
enum IntentsError: LocalizedError, Equatable {
    /// No item at that position (1-based); the history has `count` items.
    case positionOutOfRange(Int, count: Int)
    case emptyHistory
    /// The app is still starting or quitting.
    case unavailable

    var errorDescription: String? {
        switch self {
        case let .positionOutOfRange(position, count):
            String(
                localized: "There is no item at position \(position). Positions go from 1 to \(count).",
                comment: "Shortcuts action error. The arguments are the position asked for and the number of items (F-60)."
            )
        case .emptyHistory:
            String(localized: "The history is empty.", comment: "Shortcuts action error (F-60).")
        case .unavailable:
            String(
                localized: "The app isn’t ready yet. Try again in a moment.",
                comment: "Shortcuts action error: the app is starting or quitting (F-60)."
            )
        }
    }

    var recoverySuggestion: String? {
        switch self {
        case .positionOutOfRange:
            String(
                localized: "Use a smaller position, or copy more items first.",
                comment: "Shortcuts action error: what to do about a position outside the history (F-60)."
            )
        case .emptyHistory, .unavailable:
            nil
        }
    }
}
