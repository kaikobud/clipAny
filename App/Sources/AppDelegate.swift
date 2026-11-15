import AppKit

/// The application delegate. It owns the composition root (ADR-0009).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Accessibility identifiers used by UI tests.
    enum Identifier {
        static let statusItemButton = NSUserInterfaceItemIdentifier("statusItemButton")
        static let quitMenuItem = NSUserInterfaceItemIdentifier("quitMenuItem")
    }

    private(set) var environment: AppEnvironment?

    /// Temporary status item with a Quit menu. Replaced by `ClipMenuBar`'s
    /// `StatusItemController` in T-034.
    private(set) var statusItem: NSStatusItem?

    #if DEBUG
        /// The popup UI tests' stand-in composition (until T-038).
        private var uiTestHarness: UITestHarness?
    #endif

    func applicationDidFinishLaunching(_: Notification) {
        let environment = AppEnvironment(bundle: .main)
        self.environment = environment
        statusItem = Self.makeTemporaryStatusItem(productName: environment.productName)
        #if DEBUG
            let options = UITestLaunchOptions.current
            if options.isEnabled {
                let harness = UITestHarness(options: options)
                uiTestHarness = harness
                harness.start(productName: environment.productName)
            }
        #endif
    }

    static func makeTemporaryStatusItem(productName: String) -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(named: "MenuBarIcon")
            image?.isTemplate = true
            button.image = image
            button.identifier = Identifier.statusItemButton
            button.setAccessibilityLabel(productName)
        }

        let quitTitle = String(
            localized: "Quit \(productName)",
            comment: "Menu bar menu item that quits the app. The argument is the app name."
        )
        let quitItem = NSMenuItem(title: quitTitle, action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quitItem.identifier = Identifier.quitMenuItem

        let menu = NSMenu()
        menu.addItem(quitItem)
        item.menu = menu
        return item
    }
}
