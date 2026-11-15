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
    }

    let productName: String
    let settings: SettingsStore
    let accessibility: any AccessibilityPermissionProviding
    let settingsWindow: SettingsWindowController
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
    let lifecycle: LifecycleCoordinator
    let explainer: AccessibilityExplainerWindow
    private(set) var statusItem: StatusItemController?
    private(set) var store: HistoryStore?
    private(set) var monitor: ClipboardMonitor?
    private(set) var milestones: [Milestone] = []

    private let dependencies: AppDependencies
    private var hotkeyTask: Task<Void, Never>?
    private var startupTask: Task<Void, Never>?
    private let logger = Log.logger(.app)

    init(productName: String, dependencies: AppDependencies) {
        self.productName = productName
        self.dependencies = dependencies
        settings = SettingsStore(defaults: dependencies.defaults)
        accessibility = dependencies.accessibility
        let pasteboardFactory = dependencies.pasteboard
        pasteboard = PasteboardService(factory: pasteboardFactory)
        paster = Paster(
            pasteboard: pasteboard,
            accessibility: dependencies.accessibility,
            poster: dependencies.keyPoster,
            keyCodes: dependencies.keyCodes,
            clock: dependencies.pasteClock
        )
        let registry = dependencies.hotkeyRegistry
        hotkeys = HotkeyService(registry: registry)
        settingsWindow = Self.makeSettingsWindow(settings: settings, maintenance: maintenance, productName: productName, dependencies)
        // Callbacks into this environment, bound once `self` exists.
        let link = EnvironmentLink()
        popupCoordinator = PopupCoordinator(
            settings: settings,
            history: history,
            paster: paster,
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
            clock: ContinuousClock()
        )
        capture = CaptureCoordinator(history: history, index: index, settings: settings)
        popup = PopupController(
            viewModel: viewModel,
            settings: settings,
            screens: dependencies.screens,
            windows: dependencies.frontWindows,
            tracker: PreviousAppTracker(apps: dependencies.appActivation),
            productName: productName,
            statusItemFrame: { link.environment?.statusItem?.anchorFrame },
            bindings: { LocalBindings.current(registry: registry, pinKeys: $0) }
        )
        explainer = AccessibilityExplainerWindow(dependencies, productName: productName)
        lifecycle = LifecycleCoordinator(willSleep: { link.environment?.systemWillSleep() }, didWake: { link.environment?.systemDidWake() })

        link.environment = self
        connectPopup()
    }

    private func connectPopup() {
        popupCoordinator.popup = popup
        // A paste refused for lack of trust shows the explanation (ADR-0014 §4, F-22 AC2, EC-29).
        let explainer = explainer
        popupCoordinator.onNeedsAccessibility = { explainer.show() }
        #if DEBUG
            explainer.model.debugPromptCount = dependencies.debugPromptCount
        #endif
        // After a clear, no cleared text may stay searchable (F-43).
        let capture = capture
        popupCoordinator.onHistoryCleared = { await capture.rebuildIndex() }
        let paster = paster
        popup.onVisibilityChange = { isOpen in
            // Reopening within the paste delay abandons the paste (architecture §5).
            guard isOpen else { return }
            paster.cancelPendingPaste()
        }
    }

    private static func makeSettingsWindow(
        settings: SettingsStore,
        maintenance: SettingsMaintenance,
        productName: String,
        _ dependencies: AppDependencies
    ) -> SettingsWindowController {
        let registry = dependencies.hotkeyRegistry
        return SettingsWindowController(
            settings: settings,
            accessibility: dependencies.accessibility,
            conflicts: ShortcutConflictDetector(ownShortcuts: {
                // clipAny's own registrations are not conflicts (Carbon reports them as taken).
                Set(HotkeyName.global.compactMap { registry.shortcut(for: $0) })
            }),
            loginItem: dependencies.loginItem,
            maintenance: maintenance,
            productName: productName,
            activate: dependencies.activateApp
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
        viewModel.start()
        startupTask = Task { [weak self] in
            await self?.openHistory()
        }
    }

    /// Opens the store, builds the index and starts the monitor.
    private func openHistory() async {
        let store: HistoryStore
        do {
            store = try await dependencies.openStore()
        } catch {
            logger.error("opening the history failed: \(String(describing: error), privacy: .public)")
            milestones.append(.storeFailed)
            presentStoreFailure()
            return
        }
        self.store = store
        await seed(store)
        history.attach(store)
        maintenance.attach(store)
        milestones.append(.storeOpened)

        await capture.rebuildIndex()
        milestones.append(.indexBuilt)

        let monitor = ClipboardMonitor(
            pasteboard: pasteboard,
            recorder: store,
            frontmost: dependencies.frontmost,
            clock: dependencies.monitorClock,
            rules: settings.captureRules
        )
        self.monitor = monitor
        capture.start(monitor: monitor)
        await monitor.setPaused(settings.paused)
        await monitor.start()
        milestones.append(.monitorStarted)
        logger.info("history ready")

        if dependencies.opensPopupWhenReady {
            // Let the first summaries reach the view model.
            try? await Task.sleep(for: .milliseconds(200))
            popup.open(from: .hotkey)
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

    private func presentStoreFailure() {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = String(
            localized: "\(productName) couldn’t open its history.",
            comment: "Alert title. The argument is the app name."
        )
        alert.informativeText = String(
            localized: "Your history wasn’t changed. Quit, then open the app again.",
            comment: "Alert detail when the history database can't be opened."
        )
        alert.addButton(withTitle: String(
            localized: "Quit \(productName)",
            comment: "Menu bar menu item that quits the app. The argument is the app name."
        ))
        NSApp.activate()
        alert.runModal()
        dependencies.terminate()
    }

    // MARK: Sleep, wake, quit

    /// F-41 AC2: the monitor exists only after the store opens.
    private func ignoreNextCopy() {
        guard let monitor else { return }
        Task { await monitor.ignoreNextCopy() }
    }

    private func systemWillSleep() {
        guard let monitor else { return }
        Task { await monitor.pause() }
    }

    /// EC-13: poll at once, and reload the list from the store (NFR-18).
    private func systemDidWake() {
        viewModel.stop()
        viewModel.start()
        guard let monitor else { return }
        Task { await monitor.resume() }
    }

    /// Stops capture and truncates the WAL (ADR-0001) before quitting.
    func shutdown() async {
        hotkeys.stop()
        hotkeyTask?.cancel()
        lifecycle.stop()
        dependencies.frontmost.stop()
        capture.stop()
        viewModel.stop()
        await monitor?.stop()
        do {
            try await store?.checkpointTruncate()
        } catch {
            logger.error("checkpoint on quit failed: \(String(describing: error), privacy: .public)")
        }
    }
}

/// A weak reference to the environment for callbacks created before `init` finishes.
@MainActor
private final class EnvironmentLink {
    weak var environment: AppEnvironment?
}
