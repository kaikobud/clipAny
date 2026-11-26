import AppKit
import ClipHistory
import ClipHotkeys
import ClipMenuBar
import ClipMonitor
import ClipPaster
import ClipPopupUI
import ClipSearch
import ClipSettings
import ClipSettingsUI
import ClipShared
import Foundation
import KeyboardShortcuts
import os

/// The composition root (ADR-0009, architecture §3.12): the only place that creates
/// concrete services and wires them together. Built without side effects; ``start()``
/// brings it up in the NFR-19 order:
///
/// 1. settings (in `init`), 2. the status item, 3. the global hotkeys, 4. a task that
/// opens the store, builds the search index and starts the clipboard monitor.
///
/// The popup works before step 4 finishes: its view model reads through
/// `HistoryGateway`, which waits for the store.
@MainActor
final class AppEnvironment {
    /// Start-up milestones, in the order they happened (NFR-19; tests).
    enum Milestone: Equatable {
        case statusItem, hotkeys, storeOpened, indexBuilt, monitorStarted, storeFailed
        /// "Clear history on quit" cleared the unpinned items (F-44).
        case clearedOnQuit
        /// Reset history after a failed open scrubbed the data directory (§6).
        case historyReset
    }

    let productName: String
    let settings: SettingsStore
    let accessibility: any AccessibilityPermissionProviding
    let settingsWindow: SettingsWindowController
    /// Sparkle (F-55), or an inert stand-in outside production.
    let updater: any UpdateControlling
    let maintenance = SettingsMaintenance()
    let history = HistoryGateway()
    let index = SearchIndex()
    let pasteboard: PasteboardService
    let paster: Paster
    let hotkeys: HotkeyService
    let popupCoordinator: PopupCoordinator
    let viewModel: PopupViewModel
    let popup: PopupController
    let capture: CaptureCoordinator
    /// Notifications on copy and select (F-59).
    let notifications: NotificationService
    /// The Shortcuts actions (F-60), reached through ``current``.
    let intents: IntentsService
    let lifecycle: LifecycleCoordinator
    let explainer: AccessibilityExplainerWindow
    /// Settings › Advanced › Erase all data (NFR-10).
    private(set) lazy var eraser = EraseAllDataService(
        stopAndClose: { [weak self] in await self?.stopAndCloseForErase() },
        dependencies: dependencies
    )
    private(set) var statusItem: StatusItemController?
    private(set) var store: HistoryStore?
    private(set) var monitor: ClipboardMonitor?
    private(set) var milestones: [Milestone] = []
    /// The NFR-19 launch intervals, ended by the status item and the first popup.
    var launch: LaunchSignposts?

    let dependencies: AppDependencies
    private var hotkeyTask: Task<Void, Never>?
    /// Opens the store, builds the index, starts the monitor (NFR-19).
    private(set) var startupTask: Task<Void, Never>?
    /// Expired items (F-63).
    var expirySweeper: ExpirySweeper?
    var expiryTask: Task<Void, Never>?
    private let logger = Log.logger(.app)

    init(productName: String, dependencies: AppDependencies) {
        self.productName = productName
        self.dependencies = dependencies
        settings = SettingsStore(defaults: dependencies.defaults)
        accessibility = dependencies.accessibility
        pasteboard = PasteboardService(factory: dependencies.pasteboard)
        paster = Self.makePaster(pasteboard: pasteboard, dependencies)
        let registry = dependencies.hotkeyRegistry
        hotkeys = HotkeyService(registry: registry)
        updater = dependencies.makeUpdater()
        let services = SettingsWindowServices(maintenance: maintenance, history: history, updater: updater)
        settingsWindow = Self.makeSettingsWindow(settings: settings, services: services, productName, dependencies)
        // Callbacks into this environment, bound once `self` exists.
        let link = EnvironmentLink()
        popupCoordinator = PopupCoordinator(
            settings: settings,
            history: history,
            cycling: Self.makeCycling(settings: settings, dependencies),
            paster: paster,
            pasteboard: pasteboard,
            settingsWindow: settingsWindow,
            ignoreNextCopy: { link.environment?.ignoreNextCopy() },
            terminate: dependencies.terminate,
            confirm: dependencies.confirmClear
        )
        viewModel = PopupViewModel(
            reader: history,
            editor: history,
            search: index,
            settings: settings,
            actions: popupCoordinator,
            clock: ContinuousClock(),
            signposts: dependencies.signposts,
            files: dependencies.files
        )
        capture = CaptureCoordinator(history: history, index: index, settings: settings, ocr: (dependencies.recognizer, history.removals))
        notifications = NotificationService(settings: settings, center: dependencies.notifications, history: history)
        intents = Self.makeIntents(link: link, history: history, index: index, settings: settings)
        popup = Self.makePopup(viewModel: viewModel, settings: settings, link: link, productName, dependencies)
        explainer = AccessibilityExplainerWindow(dependencies, productName: productName)
        lifecycle = Self.makeLifecycle(
            link: link,
            notificationCenter: dependencies.workspaceNotifications,
            replyToTerminate: dependencies.replyToTerminate
        )

        link.environment = self
        connectPopup()
        viewModel.searchIndexWillBuild()
    }

    /// Connects the popup's callbacks, and Settings' Erase all data (NFR-10).
    private func connectPopup() {
        let eraser = eraser
        maintenance.onEraseAllData = { try await eraser.eraseAllData() }
        popupCoordinator.popup = popup
        popup.closesOnResignKey = dependencies.closesPopupOnFocusLoss
        popup.onOpenCommitted = { [weak self] in self?.launch?.popupCommitted() }
        // A paste refused for lack of trust shows the explanation (ADR-0014 §4, F-22 AC2, EC-29).
        let explainer = explainer
        popupCoordinator.onNeedsAccessibility = { explainer.show() }
        #if DEBUG
            explainer.model.debugPromptCount = dependencies.debugPromptCount
        #endif
        // F-59: only items really recorded or selected notify.
        let notifications = notifications
        capture.itemRecorded = { summary in notifications.itemRecorded(summary) }
        // EC-34: say it in the popup, and as a notification if those are on.
        capture.copyNotice = { [weak viewModel] notice in
            viewModel?.show(notice)
            notifications.copyNotSaved(notice)
        }
        capture.copySavedAfterDiskFull = { [weak viewModel] in viewModel?.copyWasSaved() }
        popupCoordinator.onItemSelected = { id in notifications.itemSelected(id) }
        // After a clear, no cleared text may stay searchable (F-43).
        let capture = capture
        popupCoordinator.onHistoryCleared = { await capture.rebuildIndex() }
        // History cycling (F-09): the panel's modifier changes and, during a hold,
        // the hotkey's key; the poll's findings come back through `onDecision`.
        let coordinator = popupCoordinator
        popup.onModifiersChanged = { [weak coordinator] modifiers in coordinator?.popupModifiersChanged(modifiers) }
        popup.keyInterceptor = { [weak coordinator] press in coordinator?.popupKeyDown(press) ?? false }
        coordinator.cycling.onDecision = { [weak coordinator] decision in coordinator?.apply(decision) }
        let paster = paster
        let cycling = coordinator.cycling
        popup.onVisibilityChange = { isOpen in
            guard isOpen else {
                cycling.popupDidClose()
                return
            }
            // Reopening within the paste delay abandons the paste (architecture §5).
            paster.cancelPendingPaste()
        }
    }

    /// History cycling (F-09) on the popup hotkey's current shortcut.
    private static func makeCycling(settings: SettingsStore, _ dependencies: AppDependencies) -> CyclingController {
        let registry = dependencies.hotkeyRegistry
        return CyclingController(
            settings: settings,
            hotkey: { registry.shortcut(for: .togglePopup).map(LocalShortcut.init) },
            currentModifiers: dependencies.currentModifiers,
            clock: dependencies.cyclingClock
        )
    }

    // MARK: Start-up (NFR-19)

    func start() {
        guard statusItem == nil else { return }
        statusItem = StatusItemController(
            settings: settings,
            actions: popupCoordinator,
            statusBar: dependencies.statusBar,
            productName: productName
        )
        milestones.append(.statusItem)
        launch?.statusItemShown()
        dependencies.launchValue?("historySize", settings.historySize)
        // F-48: the menu bar shows the current copy's text.
        let statusItem = statusItem
        capture.recentCopyDidChange = { [weak statusItem] text in statusItem?.setRecentCopy(text) }

        if dependencies.startsHotkeys {
            hotkeys.start()
        }
        let events = hotkeys.events
        hotkeyTask = Task { [weak self] in
            for await event in events {
                self?.popupCoordinator.handle(event)
            }
        }
        milestones.append(.hotkeys)

        dependencies.frontmost.start()
        lifecycle.start()
        notifications.start()
        viewModel.start()
        if dependencies.opensPopupOnLaunch {
            openPopupOnLaunch(mark: dependencies.launchMark, value: dependencies.launchValue)
        }
        startupTask = Task { [weak self] in
            await self?.openHistory()
        }
    }

    /// Opens the store, builds the index and starts the monitor.
    private func openHistory() async {
        guard let store = await openStoreOrRecover() else { return }
        self.store = store
        await seed(store)
        await startExpiry(of: store)
        history.attach(store)
        maintenance.attach(store) { [capture] in await capture.rebuildIndex() }
        milestones.append(.storeOpened)

        await capture.rebuildIndex()
        viewModel.searchIndexDidBuild()
        milestones.append(.indexBuilt)

        let monitor = ClipboardMonitor(
            pasteboard: pasteboard,
            recorder: store,
            frontmost: dependencies.frontmost,
            clock: dependencies.monitorClock,
            rules: settings.captureRules,
            signposts: dependencies.signposts
        )
        self.monitor = monitor
        capture.start(monitor: monitor, recorder: store)
        await monitor.setPaused(settings.paused)
        await monitor.start()
        milestones.append(.monitorStarted)
        logger.info("history ready")

        if dependencies.opensPopupWhenReady {
            // Let the first summaries reach the view model.
            try? await Task.sleep(for: .milliseconds(200))
            popup.open(from: .hotkey)
            #if DEBUG
                markPopupCommit(mark: dependencies.launchMark, value: dependencies.launchValue)
            #endif
        }
    }

    /// Waits until start-up has finished (tests).
    func waitUntilReady() async {
        await startupTask?.value
    }

    /// DEBUG UI tests: items 1…n in the given order.
    private func seed(_ store: HistoryStore) async {
        let start = Date().addingTimeInterval(-Double(dependencies.seed.count))
        for (offset, text) in dependencies.seed.reversed().enumerated() {
            do {
                _ = try await store.insertManualText(text, at: start.addingTimeInterval(Double(offset)))
            } catch {
                logger.error("seeding failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    // MARK: Sleep, wake, quit

    /// F-41 AC2: the monitor exists only after the store opens.
    private func ignoreNextCopy() {
        guard let monitor else { return }
        Task { await monitor.ignoreNextCopy() }
    }

    func systemWillSleep() {
        guard let monitor else { return }
        Task { await monitor.pause() }
    }

    /// EC-13: poll at once, and reload the list from the store (NFR-18).
    func systemDidWake() {
        viewModel.stop()
        viewModel.start()
        Task { [expirySweeper] in await expirySweeper?.reschedule() }
        guard let monitor else { return }
        Task { await monitor.resume() }
    }

    /// Stops capture and truncates the WAL (ADR-0001) before quitting.
    func shutdown() async {
        hotkeys.stop()
        hotkeyTask?.cancel()
        lifecycle.stop()
        notifications.stop()
        dependencies.frontmost.stop()
        capture.stop()
        viewModel.stop()
        await stopExpiry()
        await monitor?.stop()
        do {
            try await store?.checkpointTruncate()
        } catch {
            logger.error("checkpoint on quit failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Records a milestone (start-up, quit).
    func reach(_ milestone: Milestone) {
        milestones.append(milestone)
    }
}

// MARK: - Store-open failure and Erase all data

extension AppEnvironment {
    /// Opens the store. When that fails (architecture §6) the user chooses:
    /// - **Reset history**: the data directory is scrubbed through the same path as
    ///   Erase all data, then a new, empty history is opened (offered once per launch,
    ///   never for a history from a newer clipAny, §4.6);
    /// - **Quit**: nothing is changed.
    private func openStoreOrRecover() async -> HistoryStore? {
        var alreadyReset = false
        while true {
            do {
                let store = try await dependencies.openStore()
                popup.canOpen = true
                return store
            } catch {
                logger.error("opening the history failed: \(String(describing: error), privacy: .public)")
                milestones.append(.storeFailed)
                // Nothing is loading any more: the popup and its loading state must
                // not stay behind the alert, or open over it.
                popup.close(reason: .openingOwnWindow)
                popup.canOpen = false
                let failure = StoreOpenFailure(error: error, hasDataDirectory: dependencies.dataPaths != nil, alreadyReset: alreadyReset)
                let choice = dependencies.chooseAfterStoreFailure(failure, productName)
                guard choice == .resetHistory, failure.canReset, let dataPaths = dependencies.dataPaths else {
                    dependencies.terminate()
                    return nil
                }
                alreadyReset = true
                do {
                    try await dependencies.eraseDataDirectory(dataPaths())
                    milestones.append(.historyReset)
                    logger.notice("history reset after a failed open")
                } catch {
                    // The next attempt fails again and offers Quit only.
                    logger.error("resetting the history failed: \(String(describing: error), privacy: .public)")
                }
            }
        }
    }

    /// Erase all data, steps 1 and 2 (NFR-10): waits for start-up, closes the popup,
    /// stops the hotkeys, the monitor and every observer, then closes the store
    /// (which checkpoints it). Afterwards nothing writes to the data directory.
    func stopAndCloseForErase() async {
        await startupTask?.value
        popup.close(reason: .other)
        explainer.close()
        hotkeys.stop()
        hotkeyTask?.cancel()
        hotkeyTask = nil
        lifecycle.stop()
        notifications.stop()
        dependencies.frontmost.stop()
        capture.stop()
        viewModel.stop()
        await stopExpiry()
        await monitor?.stop()
        guard let store else { return }
        self.store = nil
        do {
            try await store.close()
        } catch {
            // The files are scrubbed next either way.
            logger.error("closing the history before erasing failed: \(String(describing: error), privacy: .public)")
        }
    }
}

/// A weak reference to the environment for callbacks created before `init` finishes.
@MainActor
final class EnvironmentLink {
    weak var environment: AppEnvironment?
}
