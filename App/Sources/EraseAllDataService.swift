import AppKit
import ClipShared
import Foundation
import os

/// Why Erase all data failed (architecture §6). Shown inline in Settings › Advanced.
enum EraseError: Error, Sendable, Equatable, LocalizedError {
    /// The data directory couldn't be scrubbed or removed.
    case scrubFailed(String)

    var errorDescription: String? {
        String(localized: "The data couldn’t be erased.", comment: "Settings › Advanced: Erase all data failed.")
    }

    var recoverySuggestion: String? {
        String(
            localized: "Quit and reopen the app, then try again.",
            comment: "Settings › Advanced: what to do after Erase all data failed."
        )
    }
}

/// Erase all data (NFR-10, architecture §7), in this order:
///
/// 1. stop the clipboard monitor and the hotkeys, and close the store (checkpointed);
/// 2. scrub the data directory: every file zero-filled, then unlinked, then the
///    directory removed (the same path as Reset history);
/// 3. remove the app's preferences domain;
/// 4. start a new instance of the app (it starts with the defaults), then quit.
///
/// Every step that touches the outside world is injected, so tests run it against a
/// temporary directory, a throwaway defaults suite and recording fakes.
@MainActor
final class EraseAllDataService {
    private let stopAndClose: @MainActor () async -> Void
    private let dataPaths: (@Sendable () throws -> AppPaths)?
    private let eraseDataDirectory: @MainActor (AppPaths) async throws -> Void
    private let defaults: UserDefaults
    private let defaultsDomain: String
    private let relaunch: @MainActor () async -> Void
    private let terminate: @MainActor () -> Void
    private let logger = Log.logger(.app)

    /// Over the composition root's data paths, defaults, eraser, relauncher and terminator.
    convenience init(stopAndClose: @escaping @MainActor () async -> Void, dependencies: AppDependencies) {
        self.init(
            stopAndClose: stopAndClose,
            dataPaths: dependencies.dataPaths,
            eraseDataDirectory: dependencies.eraseDataDirectory,
            defaults: dependencies.defaults,
            defaultsDomain: dependencies.defaultsDomain,
            relaunch: dependencies.relaunch,
            terminate: dependencies.terminate
        )
    }

    init(
        stopAndClose: @escaping @MainActor () async -> Void,
        dataPaths: (@Sendable () throws -> AppPaths)?,
        eraseDataDirectory: @escaping @MainActor (AppPaths) async throws -> Void,
        defaults: UserDefaults,
        defaultsDomain: String,
        relaunch: @escaping @MainActor () async -> Void,
        terminate: @escaping @MainActor () -> Void
    ) {
        self.stopAndClose = stopAndClose
        self.dataPaths = dataPaths
        self.eraseDataDirectory = eraseDataDirectory
        self.defaults = defaults
        self.defaultsDomain = defaultsDomain
        self.relaunch = relaunch
        self.terminate = terminate
    }

    /// Runs the whole erase. On a scrub failure it stops before touching the
    /// preferences and doesn't relaunch; capture stays stopped.
    func eraseAllData() async throws(EraseError) {
        logger.notice("erase all data: stopping capture and closing the history")
        await stopAndClose()
        if let dataPaths {
            do {
                try await eraseDataDirectory(dataPaths())
            } catch {
                logger.error("erase all data: scrubbing failed: \(String(describing: error), privacy: .public)")
                throw .scrubFailed(String(describing: error))
            }
        }
        defaults.removePersistentDomain(forName: defaultsDomain)
        logger.notice("erase all data: data and preferences removed; relaunching")
        await relaunch()
        terminate()
    }
}

/// Starts a fresh instance of the running app (after Erase all data, NFR-10).
enum AppRelauncher {
    /// A new instance even though this one is still running.
    static func configuration() -> NSWorkspace.OpenConfiguration {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = false
        return configuration
    }

    static func relaunch() async {
        do {
            _ = try await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration())
        } catch {
            Log.logger(.app).error("relaunch failed: \(String(describing: error), privacy: .public)")
        }
    }
}
