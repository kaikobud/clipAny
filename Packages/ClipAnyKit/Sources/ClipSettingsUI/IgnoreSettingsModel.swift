import ClipSettings
import ClipShared
import Foundation
import Observation

/// Settings › Ignore, P0 controls (F-38, F-39).
@MainActor
@Observable
public final class IgnoreSettingsModel {
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let resolver: AppBundleResolver

    public init(settings: SettingsStore, resolver: AppBundleResolver = AppBundleResolver()) {
        self.settings = settings
        self.resolver = resolver
    }

    // MARK: Apps (F-38)

    /// Ignored (or, in "only listed" mode, recorded) apps by bundle identifier.
    public var apps: [String] {
        settings.ignoredApps
    }

    public var appFilterMode: AppFilterMode {
        get { settings.appFilterMode }
        set { settings.appFilterMode = newValue }
    }

    /// Adds the apps at `urls`; returns the bundle identifiers added.
    @discardableResult
    public func addApps(at urls: [URL]) -> [String] {
        var current = settings.ignoredApps
        var added: [String] = []
        for url in urls {
            guard let identifier = resolver.bundleIdentifier(ofAppAt: url), !current.contains(identifier) else { continue }
            current.append(identifier)
            added.append(identifier)
        }
        if !added.isEmpty {
            settings.ignoredApps = current
        }
        return added
    }

    public func removeApps(_ identifiers: Set<String>) {
        settings.ignoredApps = settings.ignoredApps.filter { !identifiers.contains($0) }
    }

    public func displayName(forBundleIdentifier identifier: String) -> String {
        resolver.displayName(forBundleIdentifier: identifier)
    }

    // MARK: Pasteboard types (F-39)

    /// The privacy markers: always ignored, shown read-only (F-39 AC2, NFR-11).
    public var builtInTypes: [String] {
        CaptureRules.alwaysIgnoredTypes.sorted()
    }

    /// The user's list, starting with the documented defaults (requirements §5).
    public var editableTypes: [String] {
        settings.ignoredTypes
    }

    /// Adds a type identifier (F-39 AC3). Rejects blanks, duplicates and the
    /// built-in markers; returns whether it was added.
    @discardableResult
    public func addType(_ raw: String) -> Bool {
        let type = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !type.isEmpty, !CaptureRules.alwaysIgnoredTypes.contains(type), !settings.ignoredTypes.contains(type) else {
            return false
        }
        settings.ignoredTypes += [type]
        return true
    }

    /// Removes editable types; the built-in markers can't be removed.
    public func removeTypes(_ types: Set<String>) {
        settings.ignoredTypes = settings.ignoredTypes.filter { !types.contains($0) }
    }
}
