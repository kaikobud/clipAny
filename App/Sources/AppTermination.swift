import AppKit

/// Starts quitting the app (T-117, D-1).
///
/// `applicationShouldTerminate` answers `.terminateLater` and finishes the history
/// in a main-actor task (`LifecycleCoordinator`, ADR-0001). AppKit waits for that
/// reply in a nested event loop. When `NSApp.terminate` was called from inside a
/// main-actor job (a popup footer button, Erase all data, the failed-open alert), that
/// loop runs inside the job, the main queue isn't drained again, the reply never
/// comes and the app hangs. So every in-app quit starts `terminate` from the run loop
/// instead, as the menu's Quit already does through AppKit's event dispatch.
enum AppTermination {
    /// Schedules `terminate` for the next turn of the main run loop and returns.
    @MainActor
    static func request(
        schedule: @MainActor (@escaping @MainActor @Sendable () -> Void) -> Void = { runOnNextRunLoopTurn($0) },
        terminate: @escaping @MainActor @Sendable () -> Void = { NSApp.terminate(nil) }
    ) {
        schedule(terminate)
    }

    /// Runs `body` from the main run loop (common modes), outside the current job.
    @MainActor
    static func runOnNextRunLoopTurn(_ body: @escaping @MainActor @Sendable () -> Void) {
        RunLoop.main.perform {
            MainActor.assumeIsolated { body() }
        }
    }
}
