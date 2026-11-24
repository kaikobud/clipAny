import AppKit
import ClipHistory
import ClipHotkeys
import ClipMonitor
import ClipPermissions
import ClipPopupUI
import ClipShared
import Foundation
import KeyboardShortcuts
import os
@testable import ClipAnyApp

/// Stores shortcuts in memory and lets a test press a global hotkey.
@MainActor
final class FakeHotkeyRegistry: HotkeyRegistry {
    private var shortcuts: [HotkeyName: KeyboardShortcuts.Shortcut] = [:]
    private var keyDown: [HotkeyName: [@MainActor () -> Void]] = [:]
    private(set) var unregistered: [HotkeyName] = []

    init() {
        shortcuts[.togglePopup] = HotkeyName.togglePopup.defaultShortcut
    }

    func shortcut(for name: HotkeyName) -> KeyboardShortcuts.Shortcut? {
        shortcuts[name]
    }

    func setShortcut(_ shortcut: KeyboardShortcuts.Shortcut?, for name: HotkeyName) {
        shortcuts[name] = shortcut
    }

    func onKeyDown(for name: HotkeyName, action: @escaping @MainActor () -> Void) {
        keyDown[name, default: []].append(action)
    }

    func onKeyUp(for _: HotkeyName, action _: @escaping @MainActor () -> Void) {}

    func removeHandlers(for name: HotkeyName) {
        keyDown[name] = nil
    }

    func unregister(_ names: [HotkeyName]) {
        unregistered += names
    }

    func observeChanges(_: @escaping @MainActor (HotkeyName) -> Void) {}

    var hasHandlers: Bool {
        !(keyDown[.togglePopup] ?? []).isEmpty
    }

    /// Presses the hotkey.
    func press(_ name: HotkeyName) {
        for handler in keyDown[name] ?? [] {
            handler()
        }
    }
}

/// One 1440×900 display with a 25 pt menu bar.
@MainActor
final class FakeScreens: ScreenProviding {
    var mouse = CGPoint(x: 400, y: 600)

    func snapshot() -> [ScreenInfo] {
        [ScreenInfo(id: 1, frame: CGRect(x: 0, y: 0, width: 1440, height: 900), visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875))]
    }

    func mouseLocation() -> CGPoint {
        mouse
    }
}

@MainActor
final class NoFrontWindow: FrontWindowProviding {
    func frontWindowFrame(processID _: pid_t) -> CGRect? {
        nil
    }
}

/// A scriptable frontmost app; records re-activations.
@MainActor
final class FakeAppActivation: AppActivating {
    /// The app that was frontmost before the popup (none by default).
    var frontmostProcessID: pid_t?
    var isOwnAppActive = false
    private(set) var activated: [pid_t] = []

    var ownProcessID: pid_t {
        ProcessInfo.processInfo.processIdentifier
    }

    func activate(processID: pid_t) -> Bool {
        activated.append(processID)
        return true
    }
}

/// The real composition root over fakes: an in-memory store, `FakePasteboard`, a
/// fake hotkey registry, the never-prompting `SpyAccessibilityPermission`, a private
/// status bar and a manual polling clock (copies are recorded by `copy(_:)`).
@MainActor
final class EnvironmentHarness {
    let pasteboard = FakePasteboard()
    let accessibility: SpyAccessibilityPermission
    let registry = FakeHotkeyRegistry()
    let poster = FakeKeyEventPoster()
    let keyCodes = FakeKeyCodeResolver()
    let loginItem = FakeLoginItemController()
    let monitorClock = ManualClock()
    let explainerClock = ManualClock()
    /// Paces history cycling's modifier poll.
    let cyclingClock = ManualClock()
    /// The modifier keys "held" now, as history cycling's poll reads them.
    var heldModifiers: KeyModifiers = []
    let screens = FakeScreens()
    let apps = FakeAppActivation()
    /// Sleep and wake (EC-13), never on the system's centre.
    let workspaceNotifications = NotificationCenter()
    let suiteName = "test-\(UUID().uuidString)"
    private(set) var activations = 0
    private(set) var terminations = 0
    /// The answers to `applicationShouldTerminate` (F-44; no app ever quits), and the
    /// environment's milestones when it replied (what finished before the exit).
    private(set) var terminationReplies: [Bool] = []
    private(set) var milestonesAtReply: [AppEnvironment.Milestone] = []
    /// The answer to "Confirm before clearing" (F-43); no alert is ever shown.
    var confirmsClear = true
    /// The scopes the clear confirmation was asked about, in order.
    private(set) var clearConfirmations: [ClearScope] = []
    /// Erase and Reset, in order: "erase", "relaunch", "terminate" (the last two never performed).
    private(set) var steps: [String] = []
    /// Each file the erase zero-filled, and whether it held only zeros then.
    let zeroFills = ZeroFillRecorder()
    /// Runs when the data-directory erase starts, before any file is touched.
    var beforeErase: (@MainActor () async -> Void)?
    /// When set, the data-directory erase throws it instead of erasing.
    var eraseFailure: (any Error)?
    /// The store-open-failure alert (architecture §6): its answer and what it was shown.
    var storeFailureChoice: StoreFailureChoice = .quit
    private(set) var storeFailures: [StoreOpenFailure] = []
    var duringStoreFailureAlert: (@MainActor () -> Void)?
    private(set) var environment: AppEnvironment

    /// - Parameters:
    ///   - dataPaths: an on-disk history there (a temporary directory) instead of one
    ///     in memory.
    ///   - recognizer: OCR (F-18); the real on-device `OCRService` by default.
    ///   - notifications: the notification centre (F-59); none by default, never the system's.
    ///   - updater: the updater (F-55); an inert one by default, never Sparkle's.
    ///   - signposts: the popup's, search's and capture's signposts (architecture §6).
    ///   - configure: last changes to the dependencies (e.g. DEBUG launch options).
    init(
        trusted: Bool = false,
        openStore: (@Sendable () async throws -> HistoryStore)? = nil,
        dataPaths: AppPaths? = nil,
        recognizer: (any TextRecognizing)? = nil,
        notifications: (any NotificationDelivering)? = nil,
        updater: (any UpdateControlling)? = nil,
        signposts: PerfSignposter = PerfSignposter(),
        configure: (inout AppDependencies) -> Void = { _ in }
    ) {
        accessibility = SpyAccessibilityPermission(trusted: trusted)
        let link = HarnessLink()
        let pasteboard = pasteboard
        let zeroFills = zeroFills
        let defaultOpenStore: @Sendable () async throws -> HistoryStore = if let dataPaths {
            { try await HistoryStore.openOnDisk(paths: dataPaths) }
        } else {
            { try HistoryStore.inMemory() }
        }
        let providedPaths: (@Sendable () throws -> AppPaths)? = dataPaths.map { paths in { @Sendable in paths } }
        var dependencies = AppDependencies(
            defaults: UserDefaults(suiteName: suiteName) ?? UserDefaults(),
            defaultsDomain: suiteName,
            openStore: openStore ?? defaultOpenStore,
            dataPaths: providedPaths,
            pasteboard: { pasteboard },
            accessibility: accessibility,
            hotkeyRegistry: registry,
            startsHotkeys: true,
            keyPoster: poster,
            keyCodes: keyCodes,
            loginItem: loginItem,
            statusBar: NSStatusBar(),
            screens: screens,
            frontWindows: NoFrontWindow(),
            appActivation: apps,
            frontmost: FrontmostAppTracker(notificationCenter: NotificationCenter(), initial: nil),
            monitorClock: monitorClock,
            pasteClock: ContinuousClock(),
            explainerClock: explainerClock,
            activateApp: { link.harness?.activations += 1 },
            terminate: {
                link.harness?.terminations += 1
                link.harness?.steps.append("terminate")
            },
            confirmClear: { scope in link.harness?.confirmClear(scope) ?? false }
        )
        dependencies.currentModifiers = { link.harness?.heldModifiers ?? [] }
        dependencies.workspaceNotifications = workspaceNotifications
        dependencies.replyToTerminate = { shouldTerminate in link.harness?.recordTerminationReply(shouldTerminate) }
        dependencies.cyclingClock = cyclingClock
        dependencies.signposts = signposts
        Self.override(&dependencies, recognizer: recognizer, notifications: notifications, updater: updater)
        Self.recordErasesAndFailures(in: &dependencies, link: link, zeroFills: zeroFills)
        configure(&dependencies)
        environment = AppEnvironment(productName: "clipAny", dependencies: dependencies)
        link.harness = self
    }

    /// The optional replacements: OCR, the notification centre and the updater.
    private static func override(
        _ dependencies: inout AppDependencies,
        recognizer: (any TextRecognizing)?,
        notifications: (any NotificationDelivering)?,
        updater: (any UpdateControlling)?
    ) {
        if let recognizer {
            dependencies.recognizer = recognizer
        }
        if let notifications {
            dependencies.notifications = notifications
        }
        if let updater {
            dependencies.makeUpdater = { updater }
        }
    }

    /// Erase all data and the store-open-failure alert, recorded instead of performed
    /// (only the data-directory scrub really runs, on the temporary directory).
    private static func recordErasesAndFailures(in dependencies: inout AppDependencies, link: HarnessLink, zeroFills: ZeroFillRecorder) {
        dependencies.eraseDataDirectory = { paths in
            guard let harness = link.harness else { return }
            harness.steps.append("erase")
            await harness.beforeErase?()
            if let failure = harness.eraseFailure {
                throw failure
            }
            try await HistoryStore.eraseOnDisk(paths: paths, afterZeroFill: zeroFills.record)
        }
        dependencies.relaunch = { link.harness?.steps.append("relaunch") }
        dependencies.chooseAfterStoreFailure = { failure, _ in
            link.harness?.storeFailures.append(failure)
            link.harness?.duringStoreFailureAlert?()
            return link.harness?.storeFailureChoice ?? .quit
        }
    }

    private func recordTerminationReply(_ shouldTerminate: Bool) {
        terminationReplies.append(shouldTerminate)
        milestonesAtReply = environment.milestones
    }

    private func confirmClear(_ scope: ClearScope) -> Bool {
        clearConfirmations.append(scope)
        return confirmsClear
    }

    /// Starts and waits for the store, index, monitor and (unless it failed) the list.
    func start() async {
        launch()
        await environment.waitUntilReady()
        if environment.store != nil {
            await waitUntil { !self.environment.viewModel.isLoading }
        }
    }

    /// Starts without waiting. The fixture's status item (on a private status bar) is
    /// relabelled, so it is never mistaken for the app's own item.
    func launch() {
        environment.start()
        environment.statusItem?.statusItem?.button?.identifier = Self.fixtureStatusItemIdentifier
    }

    static let fixtureStatusItemIdentifier = NSUserInterfaceItemIdentifier("fixtureStatusItemButton")

    /// Another app copies `text`; the monitor's next poll records it.
    func copy(_ text: String) async {
        let handled = environment.capture.handledEventCount
        _ = pasteboard.copyText(text)
        await environment.monitor?.tick()
        await waitUntil { self.environment.capture.handledEventCount > handled }
        await waitUntil { self.titles.contains(text) }
    }

    /// Another app copies the image `png`; the monitor's next poll records it.
    /// Returns the image item's id.
    func copyImage(_ png: Data) async -> ItemID? {
        let handled = environment.capture.handledEventCount
        _ = pasteboard.copy([[TypedData(type: PasteboardType.png, data: png)]])
        await environment.monitor?.tick()
        await waitUntil { self.environment.capture.handledEventCount > handled }
        let summaries = try? await environment.history.summaries(sort: .lastCopied)
        return summaries?.first { $0.kind == .image }?.id
    }

    func poll() async {
        await environment.monitor?.tick()
    }

    var titles: [String] {
        environment.viewModel.rows.map(\.title)
    }

    var popup: PopupController {
        environment.popup
    }

    /// Opens the popup as the hotkey does and waits for the list.
    func openPopup() async {
        environment.popup.open(from: .hotkey)
        await waitUntil { !self.environment.viewModel.rows.isEmpty }
    }

    /// Sends a key-down to the popup panel, as AppKit would; `typed` is what it types with the modifiers.
    @discardableResult
    func pressKey(_ keyCode: UInt16, _ characters: String, modifiers: NSEvent.ModifierFlags = [], types typed: String? = nil) -> Bool {
        guard let event = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: environment.popup.panel.windowNumber,
            context: nil,
            characters: typed ?? characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        ) else { return false }
        return environment.popup.panel.keyDownHandler?(event) ?? false
    }

    /// The selected row's title.
    var selectedTitle: String? {
        let viewModel = environment.viewModel
        return viewModel.rows.first { $0.id == viewModel.selection }?.title
    }

    /// Changes the held modifier keys and sends the panel the `flagsChanged` AppKit would.
    @discardableResult
    func holdModifiers(_ modifiers: NSEvent.ModifierFlags) -> Bool {
        heldModifiers = KeyModifiers(modifiers)
        guard let event = NSEvent.keyEvent(
            with: .flagsChanged,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: environment.popup.panel.windowNumber,
            context: nil,
            characters: "",
            charactersIgnoringModifiers: "",
            isARepeat: false,
            keyCode: 56
        ) else { return false }
        environment.popup.panel.sendEvent(event)
        return true
    }

    /// Waits (up to 3 s) for `condition`, letting the main actor and other tasks run.
    func waitUntil(_ condition: @MainActor () -> Bool) async {
        for _ in 0 ..< 300 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    func tearDown() async {
        environment.explainer.close()
        environment.popup.close(reason: .other)
        environment.settingsWindow.close()
        environment.statusItem?.remove()
        await environment.shutdown()
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }
}

/// Records the files a scrub zero-filled and whether each held only zeros at that
/// point (the `afterZeroFill` seam of `HistoryStore.eraseOnDisk`).
final class ZeroFillRecorder: Sendable {
    struct Entry: Sendable, Equatable {
        let name: String
        let allZero: Bool
    }

    private let state = OSAllocatedUnfairLock<[Entry]>(initialState: [])

    func record(_ url: URL) {
        let allZero = (try? Data(contentsOf: url))?.allSatisfy { $0 == 0 } ?? false
        state.withLock { $0.append(Entry(name: url.lastPathComponent, allZero: allZero)) }
    }

    var entries: [Entry] {
        state.withLock { $0 }
    }
}

@MainActor
private final class HarnessLink {
    weak var harness: EnvironmentHarness?
}
