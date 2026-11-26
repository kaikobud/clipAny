import ClipHotkeys
import ClipSettings
import ClipShared
import Foundation
import KeyboardShortcuts
@testable import ClipSettingsUI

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

/// Records the store work Settings asks for.
@MainActor
final class SpyMaintenance: SettingsMaintenanceActions {
    private(set) var retentionPolicies: [RetentionPolicy] = []
    var databaseSize: Int64? = 1_048_576

    func applyRetention(_ policy: RetentionPolicy) async {
        retentionPolicies.append(policy)
    }

    func databaseSizeBytes() async -> Int64? {
        databaseSize
    }

    private(set) var eraseCount = 0
    /// Thrown by `eraseAllData()` when set.
    var eraseError: (any Error)?

    func eraseAllData() async throws {
        eraseCount += 1
        if let eraseError {
            throw eraseError
        }
    }

    private(set) var exports: [URL] = []
    private(set) var imports: [URL] = []
    /// Thrown by export and import when set.
    var transferError: (any Error)?
    var importSummary = HistoryImportSummary(imported: 12, skipped: 0)

    func exportHistory(to url: URL) async throws {
        exports.append(url)
        if let transferError {
            throw transferError
        }
    }

    func importHistory(from url: URL) async throws -> HistoryImportSummary {
        imports.append(url)
        if let transferError {
            throw transferError
        }
        return importSummary
    }
}
