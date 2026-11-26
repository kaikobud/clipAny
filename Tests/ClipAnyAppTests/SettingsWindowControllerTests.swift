import AppKit
import ClipHotkeys
import ClipSettings
import ClipSettingsUI
import ClipShared
import Foundation
import KeyboardShortcuts
import Testing

/// Never trusted; prompts are only counted.
@MainActor
private final class StubAccessibility: AccessibilityPermissionProviding {
    var isTrusted: Bool {
        false
    }

    func requestSystemPrompt(reason _: AccessibilityPromptReason) {}
}

@MainActor
private final class NoConflicts: ShortcutConflictChecking {
    func conflicts(for _: KeyboardShortcuts.Shortcut) -> [ShortcutConflict] {
        []
    }
}

@MainActor
private final class NoMaintenance: SettingsMaintenanceActions {
    func applyRetention(_: RetentionPolicy) async {}
    func exportHistory(to _: URL) async throws {}
    func importHistory(from _: URL) async throws -> HistoryImportSummary {
        HistoryImportSummary(imported: 0, skipped: 0)
    }

    func databaseSizeBytes() async -> Int64? {
        nil
    }

    func eraseAllData() async throws {}
}

@MainActor
private final class StubLoginItem: LoginItemControlling {
    private(set) var refreshCount = 0
    private(set) var changes = 0
    var status: LoginItemStatus {
        .disabled
    }

    func setEnabled(_: Bool) throws {
        changes += 1
    }

    func refresh() {
        refreshCount += 1
    }

    func openSystemSettings() {}
}

/// The Settings window inside the app (ADR-0009, F-33).
@MainActor
@Suite(.serialized)
struct SettingsWindowControllerTests {
    private let suiteName = "test-\(UUID().uuidString)"
    private let maintenance = NoMaintenance()
    private let loginItem = StubLoginItem()

    private func makeController(activate: @escaping @MainActor () -> Void = { NSApp.activate() }) -> SettingsWindowController {
        SettingsWindowController(
            settings: SettingsStore(defaults: UserDefaults(suiteName: suiteName) ?? UserDefaults()),
            accessibility: StubAccessibility(),
            conflicts: NoConflicts(),
            loginItem: loginItem,
            maintenance: maintenance,
            history: FakeHistory(),
            productName: "clipAny",
            activate: activate
        )
    }

    /// Waits, with real sleeps so the run loop handles window-server events, until
    /// `condition` holds or 2 s pass.
    private func waitForWindowServer(_ condition: () -> Bool) async {
        for _ in 0 ..< 200 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    /// F-33 AC1: `show()` asks macOS to activate clipAny, then orders the window front
    /// and makes it key. macOS 14's cooperative activation grants the request only when
    /// clipAny received the user's last input (a menu click, ⌘, in the popup); a test
    /// host in the background is refused. Key focus is asserted whenever activation is
    /// granted; `SettingsUITests` covers the user path end to end.
    @Test func testShowActivatesAndFocusesWindow() async {
        var activations = 0
        let controller = makeController {
            activations += 1
            NSApp.activate()
        }
        defer {
            controller.close()
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }
        #expect(!controller.isVisible)

        controller.show(tab: .general)

        #expect(activations == 1)
        #expect(controller.isVisible)
        #expect(controller.window.canBecomeKey)
        #expect(loginItem.changes == 0, "showing Settings never registers the login item (F-54 default off)")
        #expect(controller.selectedTab == .general)
        #expect(controller.window.title.contains("clipAny"))
        #expect(controller.window.styleMask.contains(.closable))
        // Key focus follows activation, which needs an unlocked GUI session and macOS's consent.
        await waitForWindowServer { NSApp.isActive && controller.window.isKeyWindow }
        if InteractiveSession.canBecomeKey, NSApp.isActive {
            #expect(controller.window.isKeyWindow)
        }
    }

    /// NFR-14: ⌘W closes Settings (an accessory app has no File menu); ⌥⌘W and a bare
    /// "w" don't.
    @Test func testCommandWClosesSettings() throws {
        let controller = makeController(activate: {})
        defer {
            controller.close()
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }
        controller.show()
        func press(_ modifiers: NSEvent.ModifierFlags) throws -> Bool {
            let event = try #require(NSEvent.keyEvent(
                with: .keyDown,
                location: .zero,
                modifierFlags: modifiers,
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: controller.window.windowNumber,
                context: nil,
                characters: "w",
                charactersIgnoringModifiers: "w",
                isARepeat: false,
                keyCode: 13
            ))
            return controller.window.performKeyEquivalent(with: event)
        }
        #expect(try !press([]))
        #expect(try !press([.command, .option]))
        #expect(controller.isVisible)
        #expect(try press(.command))
        #expect(!controller.isVisible)
    }

    @Test func testShowSelectsRequestedTabAndReusesWindow() {
        let controller = makeController()
        defer {
            controller.close()
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        }
        controller.show(tab: .advanced)
        let window = controller.window
        #expect(controller.selectedTab == .advanced)
        controller.close()
        controller.show()
        #expect(controller.window === window)
        #expect(controller.selectedTab == .advanced)
    }
}
