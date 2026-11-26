import ClipShared
import Foundation
import Observation
import os

/// One pinned item in Settings › Pins.
public struct PinRow: Identifiable, Equatable, Sendable {
    public let id: ItemID
    /// What the popup's row shows: the custom title if set (F-29 AC1), else the
    /// captured title.
    public let title: String
    /// The custom title, `nil` when none is set.
    public let customTitle: String?
    /// The pin's key (F-28); `nil` = None.
    public let key: PinKey?
    /// A short preview of the content: the captured title (the content's first line).
    public let preview: String
    public let kind: ItemKind
}

/// Settings › Pins (F-28, F-29, F-64): the pins in their order, each with a custom title,
/// a key and a content preview. Renaming, key changes and reordering go through
/// `HistoryEditing`; the list follows the store's summaries (ADR-0013: Settings
/// never touches persistence directly).
@MainActor
@Observable
public final class PinsSettingsModel {
    /// The pins, in pin order (as the popup lists them, F-27).
    public private(set) var pins: [PinRow] = []
    /// The snippets, by title (F-64).
    public internal(set) var snippets: [SnippetRow] = []

    @ObservationIgnored private let reader: any HistoryReading
    @ObservationIgnored let editor: any HistoryEditing
    @ObservationIgnored let logger = Log.logger(.settings)

    public init(reader: any HistoryReading, editor: any HistoryEditing) {
        self.reader = reader
        self.editor = editor
    }

    /// Follows the store's pins until the calling task is cancelled (the tab's `.task`).
    public func follow() async {
        do {
            for try await summaries in reader.summaryChanges(sort: .lastCopied) {
                apply(summaries)
            }
        } catch is CancellationError {
            return
        } catch {
            logger.error("pin observation failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Reads the pins once.
    public func refresh() async {
        do {
            try await apply(reader.summaries(sort: .lastCopied))
        } catch {
            logger.error("reading the pins failed: \(String(describing: error), privacy: .public)")
        }
    }

    func apply(_ summaries: [ClipSummary]) {
        pins = summaries
            .filter(\.isPinned)
            .map { PinRow(id: $0.id, title: $0.displayTitle, customTitle: $0.customTitle, key: $0.pinKey, preview: $0.title, kind: $0.kind)
            }
        snippets = summaries.filter { $0.collection == .snippet }.map { SnippetRow(id: $0.id, title: $0.displayTitle, kind: $0.kind) }
    }

    // MARK: Rename (F-29 AC1)

    /// Sets the pin's custom title; a blank title restores the captured one. The
    /// content (what is pasted) doesn't change.
    public func rename(_ id: ItemID, to title: String) async {
        do {
            try await editor.setCustomTitle(title, for: id)
            await refresh()
        } catch {
            logger.error("renaming pin \(id.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: Keys (F-28)

    /// The keys the pin's menu offers: None, its own key, and every allowed key no
    /// other pin uses (A, V, W, Z and digits are never allowed, F-28 AC2).
    public func keyOptions(for id: ItemID) -> [PinKey?] {
        let taken = Set(pins.filter { $0.id != id }.compactMap(\.key))
        return [nil] + PinKey.allowed.filter { !taken.contains($0) }
    }

    /// Sets the pin's key, or removes it (`nil` = None).
    public func setKey(_ key: PinKey?, for id: ItemID) async {
        do {
            try await editor.setPinKey(key, for: id)
            await refresh()
        } catch {
            logger.error("changing the key of pin \(id.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: Order (F-29 AC3)

    /// A drag in the list (`onMove`): the moved pins go to `destination`, an index in
    /// the list before the move. The new order is stored, so it survives a relaunch.
    public func move(fromOffsets source: IndexSet, toOffset destination: Int) async {
        guard let reordered = Self.reordered(pins, moving: source, to: destination) else { return }
        let moved = Set(source.map { pins[$0].id })
        pins = reordered
        do {
            for (index, row) in reordered.enumerated() where moved.contains(row.id) {
                try await editor.movePin(row.id, to: index)
            }
        } catch {
            logger.error("reordering the pins failed: \(String(describing: error), privacy: .public)")
        }
        await refresh()
    }

    /// `rows` with the rows at `source` moved to `destination` (`onMove` semantics:
    /// an index before the move); `nil` for offsets outside the list.
    static func reordered(_ rows: [PinRow], moving source: IndexSet, to destination: Int) -> [PinRow]? {
        guard !source.isEmpty, source.allSatisfy(rows.indices.contains), (0 ... rows.count).contains(destination) else { return nil }
        let moving = source.map { rows[$0] }
        var remaining = rows.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        remaining.insert(contentsOf: moving, at: destination - source.count(in: 0 ..< destination))
        return remaining
    }

    /// The menu's title for a key: "⌘K" (as the popup's row shows it), or "None".
    public static func title(of key: PinKey?) -> String {
        guard let key else {
            return String(localized: "None", comment: "Settings › Pins: a pin without a shortcut key (F-28).")
        }
        return "⌘\(key.rawValue)"
    }
}
