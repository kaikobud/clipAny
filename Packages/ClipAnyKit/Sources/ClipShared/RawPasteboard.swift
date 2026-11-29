import Foundation

/// The minimal pasteboard surface `ClipMonitor.PasteboardService` drives (ADR-0011).
///
/// `SystemPasteboard` (ClipMonitor) adapts `NSPasteboard`; `FakePasteboard`
/// (ClipTestSupport) scripts it in tests. The protocol lives in ClipShared, not in
/// ClipMonitor as architecture §3.4 sketches, because ClipTestSupport may depend on
/// ClipShared only (ADR-0002) — the same module-graph reason as `CaptureRules`.
///
/// **Not `Sendable`:** an implementation is confined to the one `PasteboardService`
/// actor that creates it from a `@Sendable` factory, and never crosses an isolation
/// boundary. Only `Sendable` snapshots leave that actor (architecture §5).
public protocol RawPasteboard: AnyObject {
    /// Increments whenever the pasteboard's owner changes.
    var changeCount: Int { get }
    /// Every type on the pasteboard (all items), without reading any data.
    var types: [String]? { get }
    /// The types of each pasteboard item, in item order, without reading any data.
    var itemTypeLists: [[String]] { get }
    /// The bytes of one type of one item. This is the only call that reads content.
    func data(itemIndex: Int, type: String) -> Data?
    /// Replaces the contents with one pasteboard item per entry; returns the new change count.
    func write(_ items: [[TypedData]]) -> Int
    /// Empties the pasteboard; returns the new change count.
    func clearContents() -> Int
    /// Whether macOS lets clipAny read this pasteboard (T-111). Reads no content and
    /// shows no alert.
    var access: PasteboardAccess { get }
}

public extension RawPasteboard {
    /// Pasteboards without macOS's access control.
    var access: PasteboardAccess {
        .unrestricted
    }
}
