import ClipSettings
import Foundation
import Observation

/// Settings › Advanced, P0 controls (F-01, F-41, F-43, NFR-10).
@MainActor
@Observable
public final class AdvancedSettingsModel {
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let maintenance: any SettingsMaintenanceActions

    /// The Erase all data confirmation is shown.
    public var isConfirmingErase = false
    /// Erase all data is running.
    public private(set) var isErasing = false
    /// Why the last Erase all data failed, with what to do next; `nil` otherwise.
    public private(set) var eraseFailure: String?

    public init(settings: SettingsStore, maintenance: any SettingsMaintenanceActions) {
        self.settings = settings
        self.maintenance = maintenance
    }

    /// "Pause recording": the same setting as the menu bar ⌥-click (F-41).
    public var paused: Bool {
        get { settings.paused }
        set { settings.paused = newValue }
    }

    /// F-43 AC3. On by default.
    public var confirmBeforeClearing: Bool {
        get { settings.confirmBeforeClearing }
        set { settings.confirmBeforeClearing = newValue }
    }

    /// "Clear history on quit" (F-44): off by default. Pins are kept.
    public var clearOnQuit: Bool {
        get { settings.clearOnQuit }
        set { settings.clearOnQuit = newValue }
    }

    /// "Clear system clipboard when clearing history" (F-45): off by default.
    public var clearSystemClipboardOnClear: Bool {
        get { settings.clearSystemClipboardOnClear }
        set { settings.clearSystemClipboardOnClear = newValue }
    }

    /// The clipboard check interval in ms, clamped to 100…2,000 (F-01, NFR-05).
    public var checkIntervalMs: Int {
        get { settings.checkIntervalMs }
        set { settings.checkIntervalMs = newValue }
    }

    public var checkIntervalRange: ClosedRange<Int> {
        SettingsDefaults.checkIntervalMsRange
    }

    // MARK: Erase all data (NFR-10)

    /// "Erase All Data…": asks for confirmation first.
    public func requestErase() {
        eraseFailure = nil
        isConfirmingErase = true
    }

    /// The confirmation's Cancel: nothing changes.
    public func cancelErase() {
        isConfirmingErase = false
    }

    /// The confirmation's Erase: erases everything; on success the app relaunches.
    public func confirmErase() async {
        isConfirmingErase = false
        guard !isErasing else { return }
        isErasing = true
        defer { isErasing = false }
        do {
            try await maintenance.eraseAllData()
        } catch {
            eraseFailure = Self.message(for: error)
        }
    }

    /// The error's description and recovery suggestion, for the inline message (§6).
    static func message(for error: any Error) -> String {
        let localized = error as? any LocalizedError
        let description = localized?.errorDescription ?? error.localizedDescription
        return [description, localized?.recoverySuggestion].compactMap(\.self).joined(separator: " ")
    }
}
