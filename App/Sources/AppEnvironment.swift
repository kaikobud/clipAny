import ClipMenuBar
import ClipSettings
import Foundation

/// The composition root (ADR-0009, architecture §3.12).
///
/// Built up task by task; T-038 completes the service graph. So far: the app's
/// identity, the settings and the status item.
@MainActor
final class AppEnvironment {
    /// The user-visible app name (`CFBundleName`).
    let productName: String
    let settings: SettingsStore
    private(set) var statusItem: StatusItemController?

    init(bundle: Bundle, defaults: UserDefaults) {
        productName = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? ProcessInfo.processInfo.processName
        settings = SettingsStore(defaults: defaults)
    }

    /// Shows the status item (first, NFR-19).
    func installStatusItem(actions: any StatusItemActions) {
        statusItem = StatusItemController(settings: settings, actions: actions, productName: productName)
    }
}
