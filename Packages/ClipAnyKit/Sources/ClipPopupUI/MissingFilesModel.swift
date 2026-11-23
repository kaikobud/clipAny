import ClipShared
import Foundation
import Observation
import os

/// How many of a file item's files are gone (EC-03).
public struct MissingFiles: Sendable, Equatable {
    public let missing: Int
    public let total: Int

    public init(missing: Int, total: Int) {
        self.missing = missing
        self.total = total
    }

    /// "Missing", or "1 of 3 missing" for an item with several files; `nil` when every
    /// file is there.
    public var badge: String? {
        guard missing > 0 else { return nil }
        guard missing < total else {
            return String(
                localized: "Missing",
                comment: "Badge of a row whose copied file was moved or deleted (EC-03). Also read by VoiceOver."
            )
        }
        return String(
            localized: "\(missing) of \(total) missing",
            comment: "Badge of a row with several copied files, some moved or deleted (EC-03). The arguments are numbers."
        )
    }
}

/// The "missing" badges of the rows on screen (EC-03).
///
/// Only file rows that are visible in the open popup are checked, one after the other
/// and once per opening, off the main thread (``FileAvailability``). Nothing here runs
/// for text or image rows, or while the popup is closed, so typing, scrolling and
/// opening never wait for a file system (NFR-01, NFR-02, NFR-03).
@MainActor
@Observable
public final class MissingFilesModel {
    /// What is known of each checked item. Kept until the next check, so a badge
    /// doesn't flicker when the popup opens again.
    public private(set) var states: [ItemID: MissingFiles] = [:]

    @ObservationIgnored private let reader: any HistoryReading
    @ObservationIgnored private let files: FileAvailability
    @ObservationIgnored private var visible: Set<ItemID> = []
    @ObservationIgnored private var checked: Set<ItemID> = []
    @ObservationIgnored private var waiting: [ItemID] = []
    @ObservationIgnored private var isOpen = false
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let logger = Log.logger(.popup)

    public init(reader: any HistoryReading, files: FileAvailability = FileAvailability()) {
        self.reader = reader
        self.files = files
    }

    /// What is known of `summary`'s files. Other kinds read nothing observable, so a
    /// finished check never redraws them.
    func state(of summary: ClipSummary) -> MissingFiles? {
        summary.kind == .file ? states[summary.id] : nil
    }

    /// A row was drawn (the list is lazy, so it is on screen or about to be).
    public func rowDidAppear(_ summary: ClipSummary) {
        guard summary.kind == .file else { return }
        visible.insert(summary.id)
        check(summary.id)
    }

    public func rowDidDisappear(_ summary: ClipSummary) {
        guard summary.kind == .file else { return }
        visible.remove(summary.id)
        waiting.removeAll { $0 == summary.id }
    }

    /// The rows on screen are checked again: files come and go while the popup is closed.
    public func popupDidOpen() {
        isOpen = true
        checked = []
        for id in visible.sorted(by: { $0.rawValue > $1.rawValue }) {
            check(id)
        }
    }

    public func popupDidClose() {
        isOpen = false
        waiting = []
        task?.cancel()
        task = nil
    }

    /// Drops what is known of items no longer in the history.
    public func prune(keeping ids: Set<ItemID>) {
        visible.formIntersection(ids)
        guard states.keys.contains(where: { !ids.contains($0) }) else { return }
        states = states.filter { ids.contains($0.key) }
    }

    private func check(_ id: ItemID) {
        guard isOpen, !checked.contains(id), !waiting.contains(id) else { return }
        waiting.append(id)
        guard task == nil else { return }
        task = Task(priority: .utility) { [weak self] in
            while let self, !Task.isCancelled, let next = takeNext() {
                await update(next)
            }
            guard let self, !Task.isCancelled else { return }
            task = nil
        }
    }

    private func takeNext() -> ItemID? {
        guard !waiting.isEmpty else { return nil }
        let id = waiting.removeFirst()
        checked.insert(id)
        return id
    }

    private func update(_ id: ItemID) async {
        do {
            let urls = try await reader.content(for: id).fileURLs
            let missing = await files.missing(among: urls)
            guard !Task.isCancelled else { return }
            let state = MissingFiles(missing: urls.count(where: missing.contains), total: urls.count)
            if states[id] != state {
                states[id] = state
            }
        } catch {
            logger
                .error("checking the files of item \(id.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Waits for the running checks (tests).
    func waitForChecks() async {
        await task?.value
    }
}
