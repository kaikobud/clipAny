import AppKit
import ClipHistory
import ClipHotkeys
import ClipMonitor
import ClipPaster
import ClipPermissions
import ClipPopupUI
import ClipSettings
import ClipShared
import Foundation

/// Everything the composition root needs from the outside world (architecture
/// §3.12). `production` uses the real system services; tests and the DEBUG UI-test
/// mode replace the ones that would touch the user's data, clipboard, hotkeys or
/// permissions.
@MainActor
struct AppDependencies {
    var defaults: UserDefaults
    /// Opens the history store (off the main actor).
    var openStore: @Sendable () async throws -> HistoryStore
    /// The pasteboard adapter, created inside `PasteboardService`.
    var pasteboard: @Sendable () -> any RawPasteboard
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
    /// The monitor's polling clock.
    var monitorClock: any Clock<Duration>
    /// The paster's post-delay clock.
    var pasteClock: any Clock<Duration>
    /// The explanation sheet's trust-polling clock.
    var explainerClock: any Clock<Duration> = ContinuousClock()
    /// Activates clipAny for the Settings window.
    var activateApp: @MainActor () -> Void
    var terminate: @MainActor () -> Void
    /// Asks before clearing the history (F-43); tests answer without an alert.
    var confirmClear: @MainActor (ClearScope) -> Bool = PopupCoordinator.confirmWithAlert
    /// DEBUG UI tests: items put in the history before the index is built.
    var seed: [String] = []
    /// DEBUG UI tests: open the popup once the history is loaded.
    var opensPopupWhenReady = false
    /// DEBUG fake Accessibility: the spy's prompt count, shown to UI tests.
    var debugPromptCount: (@MainActor () -> Int)?

    static func production(defaults: UserDefaults, config: AppConfig) -> AppDependencies {
        AppDependencies(
            defaults: defaults,
            openStore: {
                let paths = try AppPaths.production(config: config)
                return try await HistoryStore.openOnDisk(paths: paths)
            },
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
            terminate: { NSApp.terminate(nil) }
        )
    }
}
