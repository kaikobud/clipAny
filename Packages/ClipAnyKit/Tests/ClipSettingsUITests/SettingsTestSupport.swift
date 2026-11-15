import ClipHotkeys
import ClipSettings
import Foundation
import KeyboardShortcuts

/// Returns scripted conflicts and records what was checked.
@MainActor
final class FakeConflictChecker: ShortcutConflictChecking {
    var conflictsByShortcut: [KeyboardShortcuts.Shortcut: [ShortcutConflict]] = [:]
    private(set) var checked: [KeyboardShortcuts.Shortcut] = []

    func conflicts(for shortcut: KeyboardShortcuts.Shortcut) -> [ShortcutConflict] {
        checked.append(shortcut)
        return conflictsByShortcut[shortcut] ?? []
    }
}

/// A `SettingsStore` over a throwaway suite, so tests never touch `.standard`.
@MainActor
final class TestSettings {
    let suiteName = "test-\(UUID().uuidString)"
    let store: SettingsStore

    init() {
        store = SettingsStore(defaults: UserDefaults(suiteName: suiteName) ?? UserDefaults())
    }

    deinit {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
    }
}
