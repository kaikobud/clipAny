import ClipMonitor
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
    private var eventTask: Task<Void, Never>?
    private var rulesTask: Task<Void, Never>?
    private var removalTask: Task<Void, Never>?
    let logger = Log.logger(.app)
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
            await rebuildIndex()
            if kind == .image {
                scheduleOCR(for: id)
            }
        case .merged:
            await rebuildIndex()
        case let .forgotten(id):
            cancelOCR(for: [id])
            await index.remove([id])
        case let .evicted(ids):
            cancelOCR(for: ids)
            await index.remove(Set(ids))
        case .touched, .skipped, .tooLarge:
            break
        }
        handledEventCount += 1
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
