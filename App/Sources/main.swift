import AppKit

// AppKit entry point (ADR-0009). `NSApplication.delegate` is weak, so the
// delegate is kept alive explicitly for the lifetime of the run loop.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory) // belt and braces with LSUIElement = YES
    withExtendedLifetime(delegate) {
        app.run()
    }
}
