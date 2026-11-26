import ClipShared

/// The outcome of one `PasteboardAccessing.snapshot(limits:)` pass (ADR-0011).
///
/// Only `.snapshot` and `.truncated` carry content. Every other case carries no
/// clipboard bytes, so it is safe to log and to forward as an event.
public enum SnapshotResult: Sendable, Equatable {
    /// Everything was read in one stable pass.
    case snapshot(PasteboardSnapshot)
    /// A privacy marker type was present; no data was read (NFR-11, EC-05–EC-07).
    case skippedPrivate(marker: String)
    /// The copy is larger than `SnapshotLimits.maxTotalBytes` (F-66); reading stopped.
    case tooLarge(bytes: Int64)
    /// A text copy over the limit with `SnapshotLimits.truncatesText` (F-66, I-14): its
    /// plain text alone, cut to the limit. `bytes` were read before the limit was passed.
    case truncated(PasteboardSnapshot, bytes: Int64)
    /// The change count moved during both read attempts (EC-32).
    case unstable
    /// The pasteboard holds no types at all (e.g. cleared, F-42).
    case empty
}

/// Bounds for one snapshot.
public struct SnapshotLimits: Sendable, Equatable {
    /// Reading stops with `.tooLarge` once the bytes read exceed this; `nil` = no limit.
    public var maxTotalBytes: Int64?
    /// "Truncate" (F-66, I-14): a copy of text only keeps its plain text, cut to the
    /// limit, instead of being skipped. Images and files over the limit are still skipped.
    public var truncatesText: Bool

    public init(maxTotalBytes: Int64? = nil, truncatesText: Bool = false) {
        self.maxTotalBytes = maxTotalBytes
        self.truncatesText = truncatesText
    }

    public static let unlimited = SnapshotLimits()
}

/// A change clipAny made itself (EC-25), remembered by `PasteboardService`.
public struct SelfWrite: Sendable, Equatable {
    public let changeCount: Int
    /// The item whose content was written; `nil` for `clearContents()` (F-45).
    public let itemID: ItemID?

    public init(changeCount: Int, itemID: ItemID?) {
        self.changeCount = changeCount
        self.itemID = itemID
    }
}
