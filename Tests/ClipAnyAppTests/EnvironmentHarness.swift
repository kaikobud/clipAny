import AppKit
import ClipHistory
import ClipHotkeys
import ClipMonitor
import ClipPopupUI
import ClipShared
import Foundation
import KeyboardShortcuts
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
    let screens = FakeScreens()
    let apps = FakeAppActivation()
    let suiteName = "test-\(UUID().uuidString)"
    private(set) var activations = 0
    private(set) var terminations = 0
    /// The answer to "Confirm before clearing" (F-43); no alert is ever shown.
    var confirmsClear = true
    /// The scopes the clear confirmation was asked about, in order.
    private(set) var clearConfirmations: [ClearScope] = []
    private(set) var environment: AppEnvironment

    init(
        trusted: Bool = false,
        openStore: (@Sendable () async throws -> HistoryStore)? = nil
    ) {
        accessibility = SpyAccessibilityPermission(trusted: trusted)
        let link = HarnessLink()
        let pasteboard = pasteboard
        let dependencies = AppDependencies(
            defaults: UserDefaults(suiteName: suiteName) ?? UserDefaults(),
            openStore: openStore ?? { try HistoryStore.inMemory() },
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
            terminate: { link.harness?.terminations += 1 },
            confirmClear: { scope in link.harness?.confirmClear(scope) ?? false }
        )
        environment = AppEnvironment(productName: "clipAny", dependencies: dependencies)
        link.harness = self
    }

    private func confirmClear(_ scope: ClearScope) -> Bool {
        clearConfirmations.append(scope)
        return confirmsClear
    }

    /// Starts the environment and waits for the store, index and monitor.
    func start() async {
        launch()
        await environment.waitUntilReady()
    }

    /// Starts the environment without waiting. The fixture's status item (on a private
    /// status bar) is relabelled, so it is never mistaken for the app's own item.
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

    /// One monitor poll, e.g. to see clipAny's own write.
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

    /// Sends a key-down to the popup panel, as AppKit would.
    @discardableResult
    func pressKey(_ keyCode: UInt16, _ characters: String, modifiers: NSEvent.ModifierFlags = []) -> Bool {
        guard let event = NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: modifiers,
            timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: environment.popup.panel.windowNumber,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        ) else { return false }
        return environment.popup.panel.keyDownHandler?(event) ?? false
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

@MainActor
private final class HarnessLink {
    weak var harness: EnvironmentHarness?
}
