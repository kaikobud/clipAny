import AppKit
import Testing
@testable import ClipAnyApp

/// F-01 AC2 baseline: the app runs as a menu bar agent (no Dock icon) with one
/// status item whose menu can quit the app.
@MainActor
struct AppLaunchTests {
    @Test func testActivationPolicyIsAccessory() {
        #expect(NSApp.activationPolicy() == .accessory)
    }

    @Test func testDelegateCreatesStatusItemWithTemplateImageAndQuitItem() throws {
        let delegate = try #require(NSApp.delegate as? AppDelegate)
        let statusItem = try #require(delegate.statusItem)
        let button = try #require(statusItem.button)
        #expect(button.image?.isTemplate == true)
        #expect(button.accessibilityLabel() == delegate.environment?.productName)

        let items = try #require(statusItem.menu).items
        #expect(items.count == 1)
        let quit = try #require(items.first)
        #expect(quit.action == #selector(NSApplication.terminate(_:)))
        #expect(quit.keyEquivalent == "q")
        #expect(quit.title.contains(delegate.environment?.productName ?? "\u{0}"))
    }
}
