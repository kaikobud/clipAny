import ClipShared
import Observation

/// Settings › General › Updates (F-55): "Check for updates automatically" binds to
/// the updater's own `automaticallyChecksForUpdates` (Sparkle stores it), and
/// "Check now" asks the updater for one user-initiated check. Nothing here checks on
/// its own: with the toggle off, the only check is the one "Check now" starts
/// (F-55 AC2, NFR-08).
@MainActor
@Observable
public final class UpdateSettingsModel {
    /// The updater's value, mirrored so the view redraws when it changes.
    public private(set) var automaticChecks: Bool
    /// "Check now" is available (Sparkle is running and not checking already).
    public private(set) var canCheckForUpdates: Bool

    @ObservationIgnored private let updater: any UpdateControlling

    public init(updater: any UpdateControlling) {
        self.updater = updater
        automaticChecks = updater.automaticallyChecksForUpdates
        canCheckForUpdates = updater.canCheckForUpdates
    }

    /// "Check for updates automatically".
    public var automaticallyChecksForUpdates: Bool {
        get { automaticChecks }
        set {
            updater.automaticallyChecksForUpdates = newValue
            automaticChecks = updater.automaticallyChecksForUpdates
        }
    }

    /// "Check now" (F-55 AC1).
    public func checkNow() {
        updater.checkForUpdates()
        refresh()
    }

    /// Re-reads the updater (when Settings becomes key).
    public func refresh() {
        automaticChecks = updater.automaticallyChecksForUpdates
        canCheckForUpdates = updater.canCheckForUpdates
    }
}
