import AppKit
import ClipMenuBar
import ClipShared
import os

/// The application delegate. It owns the composition root (ADR-0009).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var environment: AppEnvironment?
    private let logger = Log.logger(.app)

    #if DEBUG
        /// The popup UI tests' stand-in composition (until T-038).
        private var uiTestHarness: UITestHarness?
    #endif

    func applicationDidFinishLaunching(_: Notification) {
        let environment = AppEnvironment(bundle: .main, defaults: .standard)
        self.environment = environment
        environment.installStatusItem(actions: self)
        #if DEBUG
            let options = UITestLaunchOptions.current
            if options.isEnabled {
                let harness = UITestHarness(options: options)
                uiTestHarness = harness
                harness.start(productName: environment.productName)
            }
        #endif
    }
}

/// Interim status item actions; T-038 moves them to PopupCoordinator.
extension AppDelegate: StatusItemActions {
    func statusItemPrimaryClick(anchor _: CGRect) {
        // TODO(T-038): open the popup anchored below the icon.
        logger.debug("status item clicked")
    }

    func statusItemOptionClick() {
        environment?.settings.paused.toggle()
    }

    func statusItemOptionShiftClick() {
        // TODO(T-038): forward "ignore next copy" to the monitor.
        logger.debug("status item ⌥⇧-clicked")
    }

    func openSettings() {
        // TODO(T-038): show the Settings window.
        logger.debug("Settings requested")
    }

    func quit() {
        NSApp.terminate(nil)
    }
}
