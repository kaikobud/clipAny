import ClipHotkeys
import ClipMenuBar
import ClipPermissions
import ClipSettings
import ClipSettingsUI
import Foundation
import KeyboardShortcuts

/// The composition root (ADR-0009, architecture §3.12).
///
/// Built up task by task; T-038 completes the service graph. So far: the app's
/// identity, the settings, the status item and the Settings window.
@MainActor
final class AppEnvironment {
    /// The user-visible app name (`CFBundleName`).
    let productName: String
    let settings: SettingsStore
    private(set) var statusItem: StatusItemController?
    let settingsWindow: SettingsWindowController
    let maintenance = SettingsMaintenance()

    init(bundle: Bundle, defaults: UserDefaults) {
        productName = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? ProcessInfo.processInfo.processName
        settings = SettingsStore(defaults: defaults)
        settingsWindow = SettingsWindowController(
            settings: settings,
            accessibility: AccessibilityPermission(),
            conflicts: ShortcutConflictDetector(ownShortcuts: {
                // clipAny's own registrations are not conflicts (Carbon reports them as taken).
                Set(HotkeyName.global.compactMap { KeyboardShortcuts.getShortcut(for: $0.keyboardShortcutsName) })
            }),
            loginItem: SystemLoginItemController(),
            maintenance: maintenance,
            productName: productName
        )
    }

    /// Shows the status item (first, NFR-19).
    func installStatusItem(actions: any StatusItemActions) {
        statusItem = StatusItemController(settings: settings, actions: actions, productName: productName)
    }
}
