import AppKit
import ClipShared
import os

/// The application delegate. It builds and owns the composition root (ADR-0009).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Built at launch; tests hand one in to call the delegate methods.
    var environment: AppEnvironment?
    /// The launch intervals begun at process start (NFR-19).
    private let launch: LaunchSignposts?
    private let logger = Log.logger(.app)
    #if DEBUG
        /// UI-test mode: the test's requests to show the popup or Settings again.
        private var uiTestRequests: UITestRequests?
    #endif

    init(launch: LaunchSignposts? = nil) {
        self.launch = launch
        super.init()
    }

    func applicationDidFinishLaunching(_: Notification) {
        let productName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? ProcessInfo.processInfo.processName
        let environment = AppEnvironment(productName: productName, dependencies: makeDependencies())
        self.environment = environment
        // The App Intents' only way to the composition root (F-60).
        AppEnvironment.current = environment
        environment.launch = launch
        environment.start()
        #if DEBUG
            let options = UITestLaunchOptions.current
            if options.isEnabled, let appearance = options.appearance {
                NSApp.appearance = NSAppearance(named: appearance.name)
            }
            if options.isEnabled, let token = options.pasteboardName {
                uiTestRequests = UITestRequests(token: token, environment: environment)
            }
            if options.opensSettings {
                environment.settingsWindow.show()
            }
            if options.opensAbout {
                AboutPanel.show()
            }
        #endif
    }

    /// F-46 AC2: opening clipAny again (e.g. from Finder while it runs, the way back
    /// when the menu bar icon is hidden) shows Settings.
    func applicationShouldHandleReopen(_: NSApplication, hasVisibleWindows _: Bool) -> Bool {
        environment?.settingsWindow.show()
        return false
    }

    /// Clears on quit if asked (F-44), stops capture and checkpoints the store, then
    /// lets the app exit (`LifecycleCoordinator`, ADR-0001).
    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        environment?.lifecycle.shouldTerminate() ?? .terminateNow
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
