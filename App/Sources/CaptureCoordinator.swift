import ClipMonitor
import ClipSearch
import ClipSettings
import ClipShared
import Observation
import os

/// Consumes the monitor's events and keeps the rest of the app in step with capture
/// (architecture §3.12): the search index follows recorded, merged, forgotten and
/// evicted items; the monitor follows the capture rules and the paused setting.
@MainActor
final class CaptureCoordinator {
    private let history: any HistoryReading
    private let index: any SearchServing
    private let settings: SettingsStore
    private var monitor: ClipboardMonitor?
    private var eventTask: Task<Void, Never>?
    private var rulesTask: Task<Void, Never>?
    private let logger = Log.logger(.app)
    /// Events handled so far (tests wait on it).
    private(set) var handledEventCount = 0

    init(history: any HistoryReading, index: any SearchServing, settings: SettingsStore) {
        self.history = history
        self.index = index
        self.settings = settings
    }

    /// Starts following `monitor`: its events, the capture rules and "Pause recording".
    func start(monitor: ClipboardMonitor) {
        self.monitor = monitor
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
        eventTask = nil
        rulesTask = nil
    }

    func handle(_ event: MonitorEvent) async {
        switch event {
        case .recorded, .merged:
            await rebuildIndex()
        case let .forgotten(id):
            await index.remove([id])
        case let .evicted(ids):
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
