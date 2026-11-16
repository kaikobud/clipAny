import AppKit
import ClipShared
import os

/// The application delegate. It builds and owns the composition root (ADR-0009).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var environment: AppEnvironment?
    private let logger = Log.logger(.app)
    #if DEBUG
        /// UI-test mode: the test's requests to show the popup or Settings again.
        private var uiTestRequests: UITestRequests?
    #endif

    func applicationDidFinishLaunching(_: Notification) {
        let productName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? ProcessInfo.processInfo.processName
        let environment = AppEnvironment(productName: productName, dependencies: makeDependencies())
        self.environment = environment
        environment.start()
        #if DEBUG
            let options = UITestLaunchOptions.current
            if options.isEnabled, let token = options.pasteboardName {
                uiTestRequests = UITestRequests(token: token, environment: environment)
            }
            if options.opensSettings {
                environment.settingsWindow.show()
            }
        #endif
    }

    /// F-46 AC2: opening clipAny again shows Settings.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        environment?.settingsWindow.show()
        return false
    }

    /// Stops capture and checkpoints the store before quitting (ADR-0001).
    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        guard let environment else { return .terminateNow }
        Task {
            await environment.shutdown()
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    private func makeDependencies() -> AppDependencies {
        #if DEBUG
            if let debug = DebugLaunchConfiguration.current() {
                return debug.dependencies()
            }
        #endif
        let config = AppConfig.current
        return .production(defaults: .standard, defaultsDomain: config.bundleIdentifier, config: config)
    }
}
