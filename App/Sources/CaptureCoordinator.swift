import ClipMenuBar
import ClipMonitor
import ClipPopupUI
import ClipSearch
import ClipSettings
import ClipShared
import Observation
import os

/// Consumes the monitor's events and keeps the rest of the app in step with capture
/// (architecture §3.12): the search index follows recorded, merged, forgotten and
/// evicted items; new images get OCR (F-18, `+OCR`); the monitor follows the capture
/// rules and the paused setting.
@MainActor
final class CaptureCoordinator {
    let history: any HistoryReading
    let index: any SearchServing
    private let settings: SettingsStore
    /// Recognises text in new images (F-18).
    let recognizer: any TextRecognizing
    /// Items removed through the UI: their OCR is cancelled.
    private let removals: AsyncStream<HistoryGateway.Removal>?
    /// Stores OCR text; the opened store, set by `start`.
    var recorder: (any ClipRecording)?
    /// Running OCR, by item.
    var ocrTasks: [ItemID: Task<Void, Never>] = [:]
    private var monitor: ClipboardMonitor?
    /// The one-time clipboard privacy explainer (T-111) while it exists.
    private(set) var pasteboardExplainer: PasteboardExplainerWindow?
    private var eventTask: Task<Void, Never>?
    private var rulesTask: Task<Void, Never>?
    private var removalTask: Task<Void, Never>?
    let logger = Log.logger(.app)
    /// F-48: receives the text of the copy now on the pasteboard (the status item).
    var recentCopyDidChange: (@MainActor (String?) -> Void)?
    /// F-59: an item was recorded or merged (never for a skipped copy).
    var itemRecorded: (@MainActor (ClipSummary) -> Void)?
    /// EC-34: a copy was not saved because the disk is full; once per run of failures.
    /// Also a copy over the maximum item size (F-66): once per copy, with the limit in MB.
    var copyNotice: (@MainActor (PopupNotice) -> Void)?
    /// EC-34: a copy was saved again after the disk-full notice.
    var copySavedAfterDiskFull: (@MainActor () -> Void)?
    private var hasReportedDiskFull = false
    /// The item whose text the menu bar shows (F-48).
    private(set) var recentCopyID: ItemID?
    /// Events handled so far (tests wait on it).
    private(set) var handledEventCount = 0

    /// - Parameter ocr: the recognizer for new images, and the UI's removals, which
    ///   cancel OCR of removed items (F-18).
    init(
        history: any HistoryReading,
        index: any SearchServing,
        settings: SettingsStore,
        ocr: (recognizer: any TextRecognizing, removals: AsyncStream<HistoryGateway.Removal>?) = (OCRService(), nil)
    ) {
        self.history = history
        self.index = index
        self.settings = settings
        recognizer = ocr.recognizer
        removals = ocr.removals
    }

    /// Starts following `monitor`: its events, the capture rules and "Pause recording".
    /// OCR text is stored through `recorder`.
    func start(monitor: ClipboardMonitor, recorder: any ClipRecording) {
        self.monitor = monitor
        self.recorder = recorder
        if let removals, removalTask == nil {
            removalTask = Task { [weak self] in
                for await removal in removals {
                    await self?.historyDidRemove(removal)
                }
            }
        }
        let events = monitor.events
        eventTask = Task { [weak self] in
            for await event in events {
                await self?.handle(event)
            }
        }
        let rules = settings.captureRulesStream()
        rulesTask = Task {
            for await rules in rules {
                await monitor.update(rules: rules)
            }
        }
        observePaused()
        prepareFirstRead(monitor)
    }

    func stop() {
        eventTask?.cancel()
        rulesTask?.cancel()
        removalTask?.cancel()
        eventTask = nil
        rulesTask = nil
        removalTask = nil
        cancelAllOCR()
    }

    func handle(_ event: MonitorEvent) async {
        switch event {
        case let .recorded(id, kind):
            copyWasSaved()
            await rebuildIndex()
            let summary = await updateRecentCopy(id)
            if let summary {
                itemRecorded?(summary)
            }
            if kind == .image {
                scheduleOCR(for: id, pixelSize: summary?.pixelSize)
            }
        case let .merged(id):
            copyWasSaved()
            await rebuildIndex()
            if let summary = await updateRecentCopy(id) {
                itemRecorded?(summary)
            }
        case let .touched(id):
            await updateRecentCopy(id)
        case let .forgotten(id):
            cancelOCR(for: [id])
            itemsRemoved([id])
            await index.remove([id])
        case let .evicted(ids):
            await itemsExpired(ids)
        case .diskFull, .tooLarge, .truncated:
            reportNotSaved(event)
        case .skipped, .accessBlocked, .accessRestored:
            // Nothing recorded (a private copy is never shown, NFR-11): the title stays.
            // A clipboard access change shows in the icon and the popup (T-111).
            accessChanged(event)
        }
        handledEventCount += 1
    }

    /// EC-34, F-66 AC1: the notice, once for each copy over the maximum item size (the
    /// monitor reports each copy once) and once per run of disk-full failures.
    private func reportNotSaved(_ event: MonitorEvent) {
        switch event {
        case .diskFull: reportDiskFull()
        case .tooLarge: copyNotice?(.copyTooLarge(limitMB: settings.maxItemSizeMB))
        case .truncated: copyNotice?(.copyTruncated(limitMB: settings.maxItemSizeMB))
        default: break
        }
    }

    private func reportDiskFull() {
        guard !hasReportedDiskFull else { return }
        hasReportedDiskFull = true
        copyNotice?(.diskFull)
    }

    private func copyWasSaved() {
        guard hasReportedDiskFull else { return }
        hasReportedDiskFull = false
        copySavedAfterDiskFull?()
    }

    /// F-48: the menu bar shows item `id`'s text (none for images, files, colours).
    /// Returns the item's summary, `nil` if it can't be read.
    @discardableResult
    private func updateRecentCopy(_ id: ItemID) async -> ClipSummary? {
        let summary: ClipSummary?
        do {
            summary = try await history.summaries(sort: .lastCopied).first { $0.id == id }
        } catch {
            logger.error("reading the recent copy failed: \(String(describing: error), privacy: .public)")
            return nil
        }
        recentCopyID = id
        recentCopyDidChange?(RecentCopyTitle.text(for: summary))
        return summary
    }

    /// Items evicted or expired (F-63): nothing of them stays in use or searchable.
    func itemsExpired(_ ids: [ItemID]) async {
        cancelOCR(for: ids)
        itemsRemoved(ids)
        await index.remove(Set(ids))
    }

    /// Items gone from the history: the menu bar stops showing a removed one's text.
    func itemsRemoved(_ ids: [ItemID]) {
        guard let current = recentCopyID, ids.contains(current) else { return }
        recentCopyID = nil
        recentCopyDidChange?(nil)
    }

    /// Rebuilds the search index from the store's search documents.
    func rebuildIndex() async {
        do {
            try await index.replaceAll(history.searchDocuments())
        } catch {
            logger.error("search index rebuild failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// F-41: the monitor follows `settings.paused` (menu bar ⌥-click and Settings › Advanced).
    private func observePaused() {
        let paused = withObservationTracking {
            settings.paused
        } onChange: { [weak self] in
            Task { @MainActor in self?.observePaused() }
        }
        let monitor = monitor
        Task { await monitor?.setPaused(paused) }
    }
}

// MARK: Clipboard privacy (T-111)

extension CaptureCoordinator {
    /// The first read in macOS's "Default" state waits for the one-time explainer; once
    /// it was continued (on any launch), reading starts at once.
    private func prepareFirstRead(_ monitor: ClipboardMonitor) {
        let shown = settings.pasteboardExplainerShown
        monitor.firstRead.set(shown)
        guard !shown else { return }
        Task { [weak self] in
            guard await monitor.pasteboardAccess() == .notYetAsked else { return }
            self?.showPasteboardExplainer()
        }
    }

    /// macOS's clipboard access as the monitor met it on a copy: the icon and the popup
    /// follow `settings.pasteboardAccess`; "Default" without the explainer shows it.
    func accessChanged(_ event: MonitorEvent) {
        switch event {
        case let .accessBlocked(access):
            settings.pasteboardAccess = access
            if access == .notYetAsked {
                showPasteboardExplainer()
            }
        case .accessRestored:
            settings.pasteboardAccess = .unrestricted
        default:
            break
        }
    }

    func showPasteboardExplainer() {
        guard !settings.pasteboardExplainerShown else { return }
        let explainer = pasteboardExplainer ?? PasteboardExplainerWindow { [weak self] in
            self?.pasteboardExplainerContinued()
        }
        pasteboardExplainer = explainer
        explainer.show()
    }

    /// "Continue": never shown again, and the next copy is read (macOS asks once then).
    private func pasteboardExplainerContinued() {
        settings.pasteboardExplainerShown = true
        monitor?.firstRead.set(true)
    }
}
