import ClipShared

/// What the monitor did with one pasteboard change (ADR-0011). Delivered through
/// `ClipboardMonitor.events` to the composition root (search index, notifications,
/// menu bar title, OCR).
///
/// Events carry ids, kinds, type identifiers and byte counts only, **never
/// clipboard content** (NFR-11, architecture §6).
public enum MonitorEvent: Sendable, Equatable {
    /// A new item was stored.
    case recorded(ItemID, kind: ItemKind)
    /// The copy matched an existing item, whose copy count went up (F-37).
    case merged(ItemID)
    /// clipAny's own write of this item: only its last-copied time moved (EC-25).
    case touched(ItemID)
    /// A cleared secret was removed (F-42).
    case forgotten(ItemID)
    /// The copy was not recorded.
    case skipped(SkipReason)
    /// The copy is above the maximum item size (F-66) and was not recorded.
    case tooLarge(bytes: Int64)
    /// The copy was above the maximum item size and its text was recorded cut to the
    /// limit ("Truncate", F-66).
    case truncated(bytes: Int64)
    /// The copy could not be stored: the disk is full (EC-34).
    case diskFull
    /// Items evicted by the size limit while recording (F-35).
    case evicted([ItemID])
    /// A copy was not read because macOS doesn't let clipAny read the clipboard, or
    /// the one-time explainer hasn't been continued yet (T-111).
    case accessBlocked(PasteboardAccess)
    /// The first copy read after a block: recording runs again (T-111).
    case accessRestored
}
