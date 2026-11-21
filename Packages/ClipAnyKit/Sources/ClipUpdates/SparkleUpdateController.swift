import ClipShared
import Foundation
import os
import Sparkle

/// Sparkle 2's standard updater (F-55, NFR-17, architecture §3.11): signed (EdDSA)
/// updates from an HTTPS appcast, checked every 24 h while "Check for updates
/// automatically" is on, and on "Check now". It is the app's only network client
/// (NFR-08). Sparkle schedules checks only while `automaticallyChecksForUpdates` is
/// on; this controller never checks on its own.
///
/// The updater starts only when asked to (`startingUpdater`) and only with the
/// release configuration in place (``UpdateConfiguration/isConfigured``). Tests and
/// the DEBUG test modes never create this type; they use ``InertUpdateController``.
@MainActor
public final class SparkleUpdateController: UpdateControlling {
    private let controller: SPUStandardUpdaterController
    private let logger = Log.logger(.updates)

    /// Whether the updater was started (it checks only then).
    public private(set) var isStarted = false

    public init(startingUpdater: Bool = true, configuration: UpdateConfiguration = UpdateConfiguration(bundle: .main)) {
        controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
        guard startingUpdater else { return }
        guard configuration.isConfigured else {
            logger.notice("updates not configured (placeholder feed or key): the updater stays stopped")
            return
        }
        controller.startUpdater()
        isStarted = true
    }

    /// "Check for updates automatically" (F-55): Sparkle's own setting, stored in the
    /// app's preferences. Off means no scheduled check (F-55 AC2, NFR-08).
    public var automaticallyChecksForUpdates: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set { controller.updater.automaticallyChecksForUpdates = newValue }
    }

    /// "Check now" is possible (a started updater that isn't checking already).
    public var canCheckForUpdates: Bool {
        isStarted && controller.updater.canCheckForUpdates
    }

    /// "Check now" (F-55 AC1): Sparkle's user-initiated check, with its own UI.
    public func checkForUpdates() {
        guard canCheckForUpdates else { return }
        controller.checkForUpdates(nil)
    }
}

/// An updater that never starts, schedules or checks: the default outside the
/// production composition, and what tests, the test host and UI-test mode use, so
/// no test can reach Sparkle or the network. It keeps the toggle's value in memory.
@MainActor
public final class InertUpdateController: UpdateControlling {
    public var automaticallyChecksForUpdates: Bool
    /// Never: there is nothing to check with.
    public let canCheckForUpdates = false

    public init(automaticallyChecksForUpdates: Bool = false) {
        self.automaticallyChecksForUpdates = automaticallyChecksForUpdates
    }

    public func checkForUpdates() {}
}
