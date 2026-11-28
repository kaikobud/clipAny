import ClipShared

/// Why a copy was not recorded. Carries type identifiers at most, never content,
/// so it is safe to log and to forward in a `MonitorEvent`.
public enum SkipReason: Sendable, Equatable {
    /// A privacy marker type (NFR-11, F-39 AC1, EC-05–EC-07). No data was read.
    case privacyMarker(String)
    /// The source app is on the ignore list (F-38 AC1).
    case ignoredApp
    /// "Only record listed apps" is on and the source app isn't listed (F-38 AC3).
    case appNotListed
    /// The copy carries a user-ignored type (F-39 AC3).
    case ignoredType(String)
    /// The user doesn't save this kind of content: Text, Images or Files is
    /// unchecked (F-07).
    case contentType(ItemKind)
    /// Recording is paused (F-41 AC1).
    case paused
    /// "Ignore next copy" consumed this copy (F-41 AC2).
    case ignoreNext
    /// Empty or whitespace-only text (F-02 AC2, EC-17).
    case emptyText
    /// The text matches an "Ignore by regular expression" entry (F-40 AC1).
    case ignoredRegex
    /// The pasteboard kept changing while it was read (EC-32).
    case unstable
    /// Nothing in the copy is a kind clipAny stores.
    case unsupported
}

/// Whether a copy is recorded.
public enum CaptureDecision: Sendable, Equatable {
    case record
    case skip(SkipReason)
}

/// The capture rules as a pure function (architecture §3.4).
///
/// ``evaluate(types:source:rules:runtime:)`` runs the stages in order: privacy
/// markers → app filter → custom types → content-type filter → paused / ignore next.
/// ``evaluate(text:rules:)`` is the text stage, run on the built clip's text.
public struct CaptureFilter: Sendable {
    /// The privacy markers in a fixed order, so the reported marker is deterministic.
    static let privacyMarkers = CaptureRules.alwaysIgnoredTypes.sorted()

    public init() {}

    /// The first privacy marker among `types`, if any. The markers are not settings:
    /// they come from `CaptureRules.alwaysIgnoredTypes`, so no rule set can drop them.
    public static func privacyMarker(in types: Set<String>) -> String? {
        privacyMarkers.first { types.contains($0) }
    }

    public func evaluate(
        types: Set<String>,
        source: AppIdentity?,
        rules: CaptureRules,
        runtime: RuntimeCaptureState
    ) -> CaptureDecision {
        let ruleDecision = markerStage(types: types)
            ?? appStage(source: source, rules: rules)
            ?? typeStage(types: types, rules: rules)
            ?? contentTypeStage(types: types, rules: rules)
        if let ruleDecision {
            return ruleDecision
        }
        if runtime.isPaused {
            return .skip(.paused)
        }
        if runtime.ignoreNext {
            return .skip(.ignoreNext)
        }
        return .record
    }

    /// The text stage, compiling `rules.ignoredRegexes` for this one call. The
    /// monitor compiles them once per rules update and calls
    /// ``evaluate(text:ignoring:)`` instead.
    public func evaluate(text: String?, rules: CaptureRules) -> CaptureDecision {
        evaluate(text: text, ignoring: RegexIgnoreStage(patterns: rules.ignoredRegexes))
    }

    /// The text stage: empty or whitespace-only text is not recorded (F-02 AC2,
    /// EC-17), nor text matching an ignore pattern (F-40; invalid patterns were
    /// dropped when `regexes` was compiled). `nil` (no text, e.g. an image) passes.
    public func evaluate(text: String?, ignoring regexes: RegexIgnoreStage) -> CaptureDecision {
        guard let text else { return .record }
        if text.allSatisfy(\.isWhitespace) {
            return .skip(.emptyText)
        }
        if regexes.matches(text) {
            return .skip(.ignoredRegex)
        }
        return .record
    }

    /// Stage 1: privacy markers.
    func markerStage(types: Set<String>) -> CaptureDecision? {
        Self.privacyMarker(in: types).map { .skip(.privacyMarker($0)) }
    }

    /// Stage 2: the app filter (F-38). An unknown source passes "ignore listed" and
    /// fails "only listed".
    func appStage(source: AppIdentity?, rules: CaptureRules) -> CaptureDecision? {
        let listed = source?.bundleID.map(rules.ignoredApps.contains) ?? false
        switch rules.appFilterMode {
        case .ignoreListed: return listed ? .skip(.ignoredApp) : nil
        case .onlyListed: return listed ? nil : .skip(.appNotListed)
        }
    }

    /// Stage 3: user-ignored types (F-39 AC3). The markers were handled in stage 1.
    func typeStage(types: Set<String>, rules: CaptureRules) -> CaptureDecision? {
        types.intersection(rules.ignoredTypes).min().map { .skip(.ignoredType($0)) }
    }

    /// Stage 4: the saved content types (F-07). The kind is decided from the types
    /// with the builder's own classifier (file > image > colour > rich text > text), so a
    /// file copy that also carries an icon and the file names as text is a file.
    /// Content of no stored kind passes; the builder reports it as unsupported.
    func contentTypeStage(types: Set<String>, rules: CaptureRules) -> CaptureDecision? {
        guard let kind = KindClassifier.kind(ofTypes: types) else { return nil }
        let saved = switch kind {
        // A native colour (F-06 AC3) follows Text: F-07 has no colour checkbox.
        case .text, .richText, .color: rules.saveText
        case .image: rules.saveImages
        case .file: rules.saveFiles
        }
        return saved ? nil : .skip(.contentType(kind))
    }
}
