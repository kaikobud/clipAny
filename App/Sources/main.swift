import AppKit
import ClipShared

// AppKit entry point (ADR-0009). `NSApplication.delegate` is weak, so the
// delegate is kept alive explicitly for the lifetime of the run loop.
MainActor.assumeIsolated {
    // NFR-19: the launch intervals start here, before AppKit is set up.
    let launch = LaunchSignposts(signposts: launchSignposter())
    let app = NSApplication.shared
    let delegate = AppDelegate(launch: launch)
    app.delegate = delegate
    app.setActivationPolicy(.accessory) // belt and braces with LSUIElement = YES
    withExtendedLifetime(delegate) {
        app.run()
    }
}

/// The launch intervals' signposter. DEBUG UI-test mode can also log them to a file
/// (`LaunchSignpostLog`, NFR-19).
@MainActor
private func launchSignposter() -> PerfSignposter {
    #if DEBUG
        if let log = LaunchSignpostLog.current() {
            log.start()
            return log.signposter()
        }
    #endif
    return PerfSignposter()
}
