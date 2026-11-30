import AppKit
import ClipHistory
import ClipHotkeys
import ClipMonitor
import ClipPaster
import ClipPermissions
import ClipPopupUI
import ClipSettings
import ClipShared
import ClipUpdates
import Foundation

/// Everything the composition root needs from the outside world (architecture
/// §3.12). `production` uses the real system services; tests and the DEBUG UI-test
/// mode replace the ones that would touch the user's data, clipboard, hotkeys or
/// permissions.
@MainActor
struct AppDependencies {
    var defaults: UserDefaults
    /// The preferences domain behind `defaults`, removed by Erase all data (NFR-10).
    var defaultsDomain: String
    /// Opens the history store (off the main actor).
    var openStore: @Sendable () async throws -> HistoryStore
    /// The data directory behind `openStore` (NFR-09); `nil` for a history in memory.
    var dataPaths: (@Sendable () throws -> AppPaths)?
    /// The pasteboard adapter, created inside `PasteboardService`.
    var pasteboard: @Sendable () -> any RawPasteboard
    /// The plain text on that same pasteboard, read on the main actor for ⌘V in the
    /// popup's search field (F-17). Nothing by default; every configuration sets it.
    var pasteboardText: @MainActor () -> String? = { nil }
    var accessibility: any AccessibilityPermissionProviding
    var hotkeyRegistry: any HotkeyRegistry
    /// `false` keeps the global hotkeys unregistered (UI tests and the test host).
    var startsHotkeys: Bool
    var keyPoster: any KeyEventPosting
    var keyCodes: any KeyCodeResolving
    var loginItem: any LoginItemControlling
    var statusBar: NSStatusBar
    var screens: any ScreenProviding
    var frontWindows: any FrontWindowProviding
    var appActivation: any AppActivating
    var frontmost: FrontmostAppTracker
    /// Where sleep and wake are announced (EC-13): the workspace's centre in the
    /// product; tests post simulated notifications on their own centre.
    var workspaceNotifications: NotificationCenter = NSWorkspace.shared.notificationCenter
    /// The monitor's polling clock.
    var monitorClock: any Clock<Duration>
    /// The paster's post-delay clock.
    var pasteClock: any Clock<Duration>
    /// Which copied files are gone (EC-03); the file system by default.
    var files = FileAvailability()
    /// Recognises text in image items (F-18): Vision on the device by default.
    var recognizer: any TextRecognizing = OCRService()
    /// The modifier keys held now (history cycling's poll, F-09). `NSEvent.modifierFlags`
    /// reads the current state; it needs no permission and no event monitor (NFR-12).
    var currentModifiers: @MainActor () -> KeyModifiers = { KeyModifiers(NSEvent.modifierFlags) }
    /// Paces history cycling's modifier poll (only during a hold).
    var cyclingClock: any Clock<Duration> = ContinuousClock()
    /// Paces the expiry sweeps (F-63), and the date they compare with.
    var expiryClock: any Clock<Duration> = ContinuousClock()
    var now: @Sendable () -> Date = { Date() }
    /// The explanation sheet's trust-polling clock.
    var explainerClock: any Clock<Duration> = ContinuousClock()
    /// Activates clipAny for the Settings window.
    var activateApp: @MainActor () -> Void
    var terminate: @MainActor () -> Void
    /// "Increase contrast" (NFR-14); the DEBUG high-contrast appearances turn it on.
    var increaseContrast: @MainActor () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast }
    /// Answers `applicationShouldTerminate` after the quit work (F-44). Tests record it.
    var replyToTerminate: @MainActor (Bool) -> Void = { NSApp.reply(toApplicationShouldTerminate: $0) }
    /// Asks before clearing the history (F-43); tests answer without an alert.
    var confirmClear: @MainActor (ClearScope) -> Bool = PopupCoordinator.confirmWithAlert
    /// Scrubs and removes the data directory: Erase all data and Reset history.
    var eraseDataDirectory: @MainActor (AppPaths) async throws -> Void = { try await HistoryStore.eraseOnDisk(paths: $0) }
    /// Starts a new instance of the app after Erase all data. Test modes never relaunch.
    var relaunch: @MainActor () async -> Void = {}
    /// Asks Reset history or Quit when the history can't be opened (architecture §6).
    var chooseAfterStoreFailure: @MainActor (StoreOpenFailure, _ productName: String) -> StoreFailureChoice = StoreFailureAlert.choose
    /// DEBUG UI tests: items put in the history before the index is built.
    var seed: [String] = []
    /// DEBUG UI tests: open the popup once the history is loaded.
    var opensPopupWhenReady = false
    /// DEBUG UI tests (NFR-19): open the popup at launch, as a hotkey pressed as soon
    /// as the hotkeys exist would (`-ClipAnyOpenPopupOnLaunch`).
    var opensPopupOnLaunch = false
    /// DEBUG UI tests (NFR-19): records a named launch milestone or number
    /// (`LaunchSignpostLog`). `nil` everywhere else.
    var launchMark: (@MainActor (String) -> Void)?
    var launchValue: (@MainActor (String, Int) -> Void)?
    /// Whether the popup closes when key focus moves to another app (ADR-0006).
    /// Only DEBUG UI-test mode turns it off.
    var closesPopupOnFocusLoss = true
    /// Notifications on copy and select (F-59): none unless `production` sets the
    /// system's, so tests and test modes never reach `UNUserNotificationCenter`.
    var notifications: any NotificationDelivering = NoNotifications()
    /// Creates the updater (F-55). Inert (never starts or checks) unless
    /// `production` sets Sparkle's, so tests and test modes never reach the network.
    var makeUpdater: @MainActor () -> any UpdateControlling = { InertUpdateController() }
    /// DEBUG fake Accessibility: the spy's prompt count, shown to UI tests.
    var debugPromptCount: (@MainActor () -> Int)?
    /// The performance signposts (architecture §6) of the popup, search and capture.
    /// Tests and the performance tests pass one with an observer.
    var signposts = PerfSignposter()

    static func production(defaults: UserDefaults, defaultsDomain: String, config: AppConfig) -> AppDependencies {
        let dataPaths: @Sendable () throws -> AppPaths = { try AppPaths.production(config: config) }
        var dependencies = AppDependencies(
            defaults: defaults,
            defaultsDomain: defaultsDomain,
            openStore: { try await HistoryStore.openOnDisk(paths: dataPaths()) },
            dataPaths: dataPaths,
            pasteboard: { SystemPasteboard.general() },
            accessibility: AccessibilityPermission(),
            hotkeyRegistry: KeyboardShortcutsRegistry(),
            startsHotkeys: true,
            keyPoster: CGEventKeyPoster(),
            keyCodes: KeyCodeResolver(),
            loginItem: SystemLoginItemController(),
            statusBar: .system,
            screens: SystemScreenProvider(),
            frontWindows: FrontWindowProvider(),
            appActivation: WorkspaceAppActivation(),
            frontmost: FrontmostAppTracker(),
            monitorClock: ContinuousClock(),
            pasteClock: ContinuousClock(),
            activateApp: { NSApp.activate() },
            // From the run loop: a quit started inside a main-actor job hangs (T-117).
            terminate: { AppTermination.request() }
        )
        dependencies.relaunch = { await AppRelauncher.relaunch() }
        dependencies.notifications = NotificationPermission()
        // Starts only with the release feed and key in place (UpdateConfiguration).
        dependencies.makeUpdater = { SparkleUpdateController() }
        dependencies.pasteboardText = { NSPasteboard.general.string(forType: .string) }
        return dependencies
    }
}
