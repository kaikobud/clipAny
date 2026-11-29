import ClipShared
import Foundation
import Observation

/// Typed settings over an injected `UserDefaults` (ADR-0013, architecture §3.2).
///
/// - One property per requirements §5 row that clipAny stores itself.
/// - Ranged values are clamped on write and on read (F-35 AC3).
/// - Observable: properties are computed over `UserDefaults` and report access and
///   mutation to an `ObservationRegistrar` by hand, so clamping happens in the setter.
/// - Non-main consumers get `CaptureRules` snapshots through ``captureRulesStream()``.
@MainActor
public final class SettingsStore: Observable {
    let defaults: UserDefaults
    let registrar = ObservationRegistrar()
    /// Bumped by ``resetToDefaults()``; every getter observes it.
    var generation = 0
    var ruleContinuations: [UUID: AsyncStream<CaptureRules>.Continuation] = [:]
    var publishedRules: CaptureRules?
    private var currentPasteboardAccess = PasteboardAccess.unrestricted

    /// Whether macOS lets clipAny read the clipboard (T-111). Runtime state, never
    /// stored: the capture coordinator sets it; the icon and the popup follow it.
    public var pasteboardAccess: PasteboardAccess {
        get {
            registrar.access(self, keyPath: \.pasteboardAccess)
            return currentPasteboardAccess
        }
        set {
            guard newValue != currentPasteboardAccess else { return }
            registrar.withMutation(of: self, keyPath: \.pasteboardAccess) { currentPasteboardAccess = newValue }
        }
    }

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    // MARK: Reset

    /// Removes every stored setting, so each one reads its default again (NFR-10 support).
    public func resetToDefaults() {
        registrar.withMutation(of: self, keyPath: \.generation) {
            for key in SettingsKey.allCases {
                defaults.removeObject(forKey: key.rawValue)
            }
            generation += 1
        }
        publishRulesIfChanged()
    }

    // MARK: Storage helpers

    func observe(_ keyPath: KeyPath<SettingsStore, some Any>) {
        registrar.access(self, keyPath: keyPath)
        registrar.access(self, keyPath: \.generation)
    }

    func bool(_ keyPath: KeyPath<SettingsStore, Bool>, _ key: SettingsKey, _ fallback: Bool) -> Bool {
        observe(keyPath)
        return (defaults.object(forKey: key.rawValue) as? NSNumber)?.boolValue ?? fallback
    }

    func int(_ keyPath: KeyPath<SettingsStore, Int>, _ key: SettingsKey, _ fallback: Int) -> Int {
        observe(keyPath)
        guard let number = defaults.object(forKey: key.rawValue) as? NSNumber else { return fallback }
        return SettingsDefaults.clamp(number.intValue, for: key)
    }

    func choice<Value: RawRepresentable>(
        _ keyPath: KeyPath<SettingsStore, Value>,
        _ key: SettingsKey,
        _ fallback: Value
    ) -> Value where Value.RawValue == String {
        observe(keyPath)
        guard let raw = defaults.string(forKey: key.rawValue) else { return fallback }
        return Value(rawValue: raw) ?? fallback
    }

    func strings(_ keyPath: KeyPath<SettingsStore, [String]>, _ key: SettingsKey, _ fallback: [String]) -> [String] {
        observe(keyPath)
        guard let data = defaults.data(forKey: key.rawValue) else { return fallback }
        return (try? JSONDecoder().decode([String].self, from: data)) ?? fallback
    }

    func writeStrings(_ keyPath: KeyPath<SettingsStore, [String]>, _ key: SettingsKey, _ value: [String]) {
        write(keyPath, key, try? JSONEncoder().encode(value))
    }

    /// Stores `value` (a property-list value), or removes the key when `nil`.
    func write(_ keyPath: KeyPath<SettingsStore, some Any>, _ key: SettingsKey, _ value: Any?) {
        registrar.willSet(self, keyPath: keyPath)
        if let value {
            defaults.set(value, forKey: key.rawValue)
        } else {
            defaults.removeObject(forKey: key.rawValue)
        }
        registrar.didSet(self, keyPath: keyPath)
        publishRulesIfChanged()
    }

    func publishRulesIfChanged() {
        guard !ruleContinuations.isEmpty else { return }
        let rules = captureRules
        guard rules != publishedRules else { return }
        publishedRules = rules
        for continuation in ruleContinuations.values {
            continuation.yield(rules)
        }
    }
}
