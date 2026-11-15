import AppKit
import Carbon.HIToolbox
import ClipShared
import KeyboardShortcuts
import Testing
@testable import ClipHotkeys

private let commandSpace = KeyboardShortcuts.Shortcut(.space, modifiers: [.command])
private let spotlight = SymbolicHotkey(id: 64, keyCode: kVK_Space, carbonModifiers: cmdKey)

@MainActor
struct ShortcutConflictDetectorTests {
    private var usLayout: KeyboardLayout? {
        KeyboardLayout.installed(inputSourceID: "com.apple.keylayout.US")
    }

    private func detector(
        symbolic: [SymbolicHotkey] = [],
        menu: NSMenu? = nil,
        probe: @escaping @MainActor (KeyboardShortcuts.Shortcut) -> HotkeyProbeResult = { _ in .available },
        own: Set<KeyboardShortcuts.Shortcut> = []
    ) -> ShortcutConflictDetector {
        let layout = usLayout
        return ShortcutConflictDetector(
            symbolicHotkeys: { symbolic },
            mainMenu: { menu },
            probe: probe,
            ownShortcuts: { own },
            layout: { layout }
        )
    }

    /// F-08 AC4: ⌘Space names the Spotlight shortcut.
    @Test func testDetectsSpotlightConflictByName() throws {
        let conflicts = detector(symbolic: [spotlight]).conflicts(for: commandSpace)

        #expect(conflicts == [ShortcutConflict(kind: .system, localizedName: "Spotlight: Show Spotlight search")])
        let message = try #require(conflicts.first?.message)
        #expect(message.contains("Spotlight: Show Spotlight search"))
    }

    @Test func testUnknownSymbolicIDUsesGenericName() {
        let unknown = SymbolicHotkey(id: 9999, keyCode: kVK_ANSI_K, carbonModifiers: cmdKey | optionKey)
        let unnamed = SymbolicHotkey(id: nil, keyCode: kVK_ANSI_K, carbonModifiers: cmdKey | optionKey)
        let shortcut = KeyboardShortcuts.Shortcut(.k, modifiers: [.command, .option])

        let conflicts = detector(symbolic: [unknown, unnamed]).conflicts(for: shortcut)

        // Both resolve to the same generic name, reported once.
        #expect(conflicts == [ShortcutConflict(kind: .system, localizedName: "a macOS system shortcut")])
    }

    /// EC-26: Carbon reports the hotkey as taken by another app.
    @Test func testRegistrationFailureReported() throws {
        var probed: [KeyboardShortcuts.Shortcut] = []
        let shortcut = KeyboardShortcuts.Shortcut(.j, modifiers: [.command, .control])
        let detector = detector(probe: { shortcut in
            probed.append(shortcut)
            return .taken
        })

        let conflicts = detector.conflicts(for: shortcut)

        #expect(probed == [shortcut])
        #expect(conflicts.map(\.kind) == [.registrationFailed])
        let message = try #require(conflicts.first?.message)
        #expect(message.contains("System Settings › Keyboard › Keyboard Shortcuts"))
    }

    /// clipAny's own registered shortcut is not probed (Carbon would call it taken).
    @Test func testOwnShortcutNotProbed() {
        var probes = 0
        let own = KeyboardShortcuts.Shortcut(.c, modifiers: [.command, .shift])
        let detector = detector(probe: { _ in
            probes += 1
            return .taken
        }, own: [own])

        #expect(detector.conflicts(for: own).isEmpty)
        #expect(probes == 0)
    }

    /// EC-16: ⌥C types "ç" on a US layout; with ⌘ or ⌃ there is no warning.
    @Test func testOptionOnlyCharacterWarning() throws {
        try #require(usLayout != nil)
        let detector = detector()

        #expect(detector.conflicts(for: KeyboardShortcuts.Shortcut(.c, modifiers: [.option]))
            == [ShortcutConflict(kind: .optionOnlyCharacter, localizedName: "ç")])
        #expect(detector.conflicts(for: KeyboardShortcuts.Shortcut(.c, modifiers: [.option, .shift]))
            == [ShortcutConflict(kind: .optionOnlyCharacter, localizedName: "Ç")])
        #expect(detector.conflicts(for: KeyboardShortcuts.Shortcut(.c, modifiers: [.option, .command])).isEmpty)
        #expect(detector.conflicts(for: KeyboardShortcuts.Shortcut(.c, modifiers: [.option, .control])).isEmpty)
        // ⌥⌫ (the delete default) types nothing visible.
        #expect(detector.conflicts(for: KeyboardShortcuts.Shortcut(.delete, modifiers: [.option])).isEmpty)
    }

    @Test func testNoConflictForUnusedShortcut() {
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Settings…", action: nil, keyEquivalent: ","))
        let detector = detector(symbolic: [spotlight], menu: menu)

        #expect(detector.conflicts(for: KeyboardShortcuts.Shortcut(.k, modifiers: [.command, .option, .shift])).isEmpty)
    }

    @Test func testDisabledSymbolicHotkeyIgnored() {
        let disabled = SymbolicHotkey(id: 64, keyCode: kVK_Space, carbonModifiers: cmdKey, isEnabled: false)
        #expect(detector(symbolic: [disabled]).conflicts(for: commandSpace).isEmpty)
    }

    /// (b) clipAny's own menu commands, also in submenus and with an uppercase (⇧) key.
    @Test func testAppMenuConflict() throws {
        try #require(usLayout != nil)
        let main = NSMenu()
        let appItem = NSMenuItem(title: "clipAny", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        submenu.addItem(NSMenuItem(title: "Settings…", action: nil, keyEquivalent: ","))
        submenu.addItem(NSMenuItem(title: "Clear All", action: nil, keyEquivalent: "K"))
        appItem.submenu = submenu
        main.addItem(appItem)
        let detector = detector(menu: main)

        #expect(detector.conflicts(for: KeyboardShortcuts.Shortcut(.comma, modifiers: [.command]))
            == [ShortcutConflict(kind: .app, localizedName: "Settings…")])
        #expect(detector.conflicts(for: KeyboardShortcuts.Shortcut(.k, modifiers: [.command, .shift]))
            == [ShortcutConflict(kind: .app, localizedName: "Clear All")])
        #expect(detector.conflicts(for: KeyboardShortcuts.Shortcut(.k, modifiers: [.command])).isEmpty)
    }

    /// The live source: `CopySymbolicHotKeys` entries named from the preferences or
    /// the known defaults; disabled entries dropped.
    @Test func testSystemSourceMergesPreferenceIDs() {
        let commandFlag = 1 << 20, shiftFlag = 1 << 17
        let preferences: [String: Any] = [
            "64": ["enabled": true, "value": ["parameters": [32, 49, commandFlag], "type": "standard"]],
            "999": ["enabled": true, "value": ["parameters": [65535, 0, commandFlag | shiftFlag], "type": "standard"]],
            "12": ["enabled": false, "value": ["parameters": [65535, 1, commandFlag], "type": "standard"]],
            "bad": ["enabled": true],
        ]
        let copied: [[String: Any]] = [
            ["kHISymbolicHotKeyCode": 49, "kHISymbolicHotKeyModifiers": cmdKey, "kHISymbolicHotKeyEnabled": true],
            ["kHISymbolicHotKeyCode": 0, "kHISymbolicHotKeyModifiers": cmdKey | shiftKey, "kHISymbolicHotKeyEnabled": true],
            ["kHISymbolicHotKeyCode": kVK_ANSI_4, "kHISymbolicHotKeyModifiers": cmdKey | shiftKey, "kHISymbolicHotKeyEnabled": true],
            ["kHISymbolicHotKeyCode": 7, "kHISymbolicHotKeyModifiers": controlKey, "kHISymbolicHotKeyEnabled": true],
            ["kHISymbolicHotKeyCode": 8, "kHISymbolicHotKeyModifiers": controlKey, "kHISymbolicHotKeyEnabled": false],
        ]

        let merged = SystemSymbolicHotkeys.merge(copied: copied, preferences: preferences)

        #expect(merged.map(\.id) == [64, 999, 30, nil])
        #expect(merged.map(\.keyCode) == [49, 0, kVK_ANSI_4, 7])
        #expect(SystemSymbolicHotkeys.carbonModifiers(eventFlags: commandFlag | shiftFlag | (1 << 19) | (1 << 18))
            == cmdKey | shiftKey | optionKey | controlKey)
        #expect(SymbolicHotkeyNames.name(for: 30) == "Screenshots: Save picture of selected area as a file")
    }

    /// The live sources run without crashing (their contents depend on the host).
    @Test func testLiveSourcesAreReadable() {
        _ = SystemSymbolicHotkeys.enabled()
        let messages = [ShortcutConflict.Kind.system, .app, .registrationFailed, .optionOnlyCharacter]
            .map { ShortcutConflict(kind: $0, localizedName: "X").message }
        #expect(messages.allSatisfy { $0.contains("X") })
    }
}
