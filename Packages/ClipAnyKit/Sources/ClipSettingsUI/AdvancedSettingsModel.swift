import ClipSettings
import Observation

/// Settings › Advanced, P0 controls (F-01, F-41, F-43).
@MainActor
@Observable
public final class AdvancedSettingsModel {
    @ObservationIgnored private let settings: SettingsStore

    public init(settings: SettingsStore) {
        self.settings = settings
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

    /// The clipboard check interval in ms, clamped to 100…2,000 (F-01, NFR-05).
    public var checkIntervalMs: Int {
        get { settings.checkIntervalMs }
        set { settings.checkIntervalMs = newValue }
    }

    public var checkIntervalRange: ClosedRange<Int> {
        SettingsDefaults.checkIntervalMsRange
    }
}
