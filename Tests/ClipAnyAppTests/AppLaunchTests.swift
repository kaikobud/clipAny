import AppKit
import ClipMenuBar
import ClipSettings
import Testing
@testable import ClipAnyApp

/// F-01 AC2 baseline: the app runs as a menu bar agent (no Dock icon) with one
/// status item whose menu can quit the app.
@MainActor
struct AppLaunchTests {
    @Test func testActivationPolicyIsAccessory() {
        #expect(NSApp.activationPolicy() == .accessory)
    }

    /// The status item (`StatusItemController` since T-034): a template glyph from
    /// the asset catalog, labelled with the app name, with Settings and Quit in its
    /// right-click menu.
    @Test func testDelegateCreatesStatusItemWithTemplateImageAndQuitItem() throws {
        let delegate = try #require(NSApp.delegate as? AppDelegate)
        let controller = try #require(delegate.environment?.statusItem)
        let button = try #require(controller.statusItem?.button)
        #expect(button.image?.isTemplate == true)
        #expect(button.accessibilityLabel() == delegate.environment?.productName)

        let items = controller.menu.items.filter { !$0.isSeparatorItem }
        // Clear History, Clear All History (T-040), Settings…, Quit.
        #expect(items.map(\.identifier) == [
            StatusItemController.Identifier.clearMenuItem,
            StatusItemController.Identifier.clearAllMenuItem,
            StatusItemController.Identifier.settingsMenuItem,
            StatusItemController.Identifier.quitMenuItem,
        ])
        let quit = try #require(items.last)
        #expect(quit.identifier == StatusItemController.Identifier.quitMenuItem)
        #expect(quit.keyEquivalent == "q")
        #expect(quit.title.contains(delegate.environment?.productName ?? "\u{0}"))
    }

    /// F-01 AC2 in-process: exactly one status bar window belongs to the app.
    @Test func testExactlyOneStatusItemWindow() {
        /// macOS 26+ (MenuBarAgent) keeps extra internal status-bar windows, so count the
        /// windows that host clipAny's own status-item button.
        func containsOwnButton(_ view: NSView) -> Bool {
            view.identifier == StatusItemController.Identifier.button || view.subviews.contains(where: containsOwnButton)
        }
        let ownStatusWindows = NSApp.windows.filter { window in
            window.contentView.map(containsOwnButton) ?? false
        }
        #expect(ownStatusWindows.count == 1)
    }

    /// Every icon style resolves to a template image from the app's asset catalog (F-47 AC2).
    @Test func testEveryIconStyleHasATemplateAsset() throws {
        for style in MenuBarIconStyle.allCases {
            let asset = try #require(NSImage(named: style.assetName), "missing asset \(style.assetName)")
            #expect(asset.isTemplate, "\(style.assetName) must render as a template")
        }
    }
}
