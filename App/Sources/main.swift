import AppKit

// Minimal entry point so the app target links and can host tests (T-003).
// T-004 adds the AppDelegate and the menu bar agent behaviour.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    app.run()
}
