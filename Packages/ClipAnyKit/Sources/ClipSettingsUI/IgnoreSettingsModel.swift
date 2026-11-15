import ClipSettings
import ClipShared
import Foundation
import Observation

/// Settings › Ignore: apps (F-38), pasteboard types (F-39), other devices (F-61)
/// and regular expressions (F-40).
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

    // MARK: Other devices (F-61)

    /// "Ignore copies from other devices": while on, the capture rules ignore the
    /// Universal Clipboard marker type `com.apple.is-remote-clipboard`. Off by
    /// default, so such copies are recorded with the source "Other device" (EC-20).
    public var ignoreRemoteDevices: Bool {
        get { settings.ignoreRemoteDevices }
        set { settings.ignoreRemoteDevices = newValue }
    }

    // MARK: Regular expressions (F-40)

    /// One entry of the list, flagged when the monitor can't use it (F-40 AC2).
    public struct RegexEntry: Identifiable, Equatable, Sendable {
        public let pattern: String
        public let isValid: Bool

        public var id: String {
            pattern
        }
    }

    /// The patterns in list order. Invalid ones stay listed, flagged, and are skipped
    /// at runtime (e.g. a pattern stored by an older version).
    public var regexes: [RegexEntry] {
        settings.ignoredRegexes.map { RegexEntry(pattern: $0, isValid: BoundedRegex.isValid($0)) }
    }

    /// The inline error for a pattern being typed: `nil` when it is valid (or still
    /// empty), else why it can't be added (F-40 AC2).
    public func regexError(for pattern: String) -> String? {
        guard !pattern.isEmpty else { return nil }
        if pattern.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return String(
                localized: "A pattern of only spaces would ignore almost everything.",
                comment: "Settings › Ignore: inline error for a blank regular expression (F-40)."
            )
        }
        if BoundedRegex.isValid(pattern) {
            return nil
        }
        return String(
            localized: "Not a valid regular expression.",
            comment: "Settings › Ignore: inline error for an invalid regular expression (F-40 AC2)."
        )
    }

    /// Adds a valid, new pattern as typed (spaces are part of a pattern); returns
    /// whether it was added. Invalid patterns are refused with ``regexError(for:)``.
    @discardableResult
    public func addRegex(_ pattern: String) -> Bool {
        guard !pattern.isEmpty, regexError(for: pattern) == nil, !settings.ignoredRegexes.contains(pattern) else { return false }
        settings.ignoredRegexes += [pattern]
        return true
    }

    public func removeRegexes(_ patterns: Set<String>) {
        settings.ignoredRegexes = settings.ignoredRegexes.filter { !patterns.contains($0) }
    }
}
