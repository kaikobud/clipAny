import AppKit
import KeyboardShortcuts
@testable import ClipHotkeys

/// An in-memory `HotkeyRegistry` that behaves like KeyboardShortcuts 2.x:
/// - global names start with their library default; local names with nothing;
/// - storing a shortcut unregisters the old one and **registers** the new one,
///   handler or not (the library's `userDefaultsSet`);
/// - attaching a handler registers the name's shortcut; `unregister` removes the
///   registration but keeps the stored value;
/// - a press reaches the handlers of every name whose current shortcut matches,
///   only while that shortcut is registered (Carbon).
@MainActor
final class FakeHotkeyRegistry: HotkeyRegistry {
    private(set) var stored: [HotkeyName: KeyboardShortcuts.Shortcut] = [:]
    private(set) var registered: Set<KeyboardShortcuts.Shortcut> = []
    private var keyDown: [HotkeyName: [@MainActor () -> Void]] = [:]
    private var keyUp: [HotkeyName: [@MainActor () -> Void]] = [:]
    private var changeHandlers: [@MainActor (HotkeyName) -> Void] = []

    init() {
        for name in HotkeyName.allCases {
            if let shortcut = name.libraryDefault {
                setShortcut(shortcut, for: name)
            }
        }
    }

    /// Names with at least one handler.
    var namesWithHandlers: Set<HotkeyName> {
        Set(keyDown.filter { !$0.value.isEmpty }.keys).union(keyUp.filter { !$0.value.isEmpty }.keys)
    }

    func shortcut(for name: HotkeyName) -> KeyboardShortcuts.Shortcut? {
        stored[name]
    }

    func setShortcut(_ shortcut: KeyboardShortcuts.Shortcut?, for name: HotkeyName) {
        if let old = stored[name] {
            registered.remove(old)
        }
        stored[name] = shortcut
        if let shortcut {
            registered.insert(shortcut)
        }
    }

    func onKeyDown(for name: HotkeyName, action: @escaping @MainActor () -> Void) {
        keyDown[name, default: []].append(action)
        registerIfStored(name)
    }

    func onKeyUp(for name: HotkeyName, action: @escaping @MainActor () -> Void) {
        keyUp[name, default: []].append(action)
        registerIfStored(name)
    }

    func removeHandlers(for name: HotkeyName) {
        keyDown[name] = nil
        keyUp[name] = nil
        if let shortcut = stored[name] {
            registered.remove(shortcut)
        }
    }

    func unregister(_ names: [HotkeyName]) {
        for name in names {
            if let shortcut = stored[name] {
                registered.remove(shortcut)
            }
        }
    }

    func observeChanges(_ handler: @escaping @MainActor (HotkeyName) -> Void) {
        changeHandlers.append(handler)
    }

    // MARK: Simulation

    /// The Settings recorder stores a shortcut (and the library notifies observers).
    func recorderStores(_ shortcut: KeyboardShortcuts.Shortcut?, for name: HotkeyName) {
        setShortcut(shortcut, for: name)
        for handler in changeHandlers {
            handler(name)
        }
    }

    /// Presses and releases `shortcut`. Returns whether Carbon delivered it.
    @discardableResult
    func press(_ shortcut: KeyboardShortcuts.Shortcut) -> Bool {
        guard registered.contains(shortcut) else { return false }
        let names = HotkeyName.allCases.filter { stored[$0] == shortcut }
        for name in names {
            keyDown[name]?.forEach { $0() }
        }
        for name in names {
            keyUp[name]?.forEach { $0() }
        }
        return true
    }

    private func registerIfStored(_ name: HotkeyName) {
        if let shortcut = stored[name] {
            registered.insert(shortcut)
        }
    }
}
