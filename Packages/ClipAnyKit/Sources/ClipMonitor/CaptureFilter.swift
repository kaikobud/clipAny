import ClipShared

/// Why a copy was not recorded. Carries type identifiers at most, never content,
/// so it is safe to log and to forward in a `MonitorEvent`.
public enum SkipReason: Sendable, Equatable {
    /// A privacy marker type (NFR-11, F-39 AC1, EC-05–EC-07). No data was read.
    case privacyMarker(String)
}

/// Whether a copy is recorded.
public enum CaptureDecision: Sendable, Equatable {
    case record
    case skip(SkipReason)
}

/// The capture rules as a pure function (architecture §3.4).
public struct CaptureFilter: Sendable {
    /// The privacy markers in a fixed order, so the reported marker is deterministic.
    static let privacyMarkers = CaptureRules.alwaysIgnoredTypes.sorted()

    public init() {}

    /// The first privacy marker among `types`, if any. The markers are not settings:
    /// they come from `CaptureRules.alwaysIgnoredTypes`, so no rule set can drop them.
    public static func privacyMarker(in types: Set<String>) -> String? {
        privacyMarkers.first { types.contains($0) }
    }

    /// Stage 1: privacy markers.
    func markerStage(types: Set<String>) -> CaptureDecision? {
        Self.privacyMarker(in: types).map { .skip(.privacyMarker($0)) }
    }
}
