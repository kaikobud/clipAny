import AppKit
import ClipShared

/// `RawPasteboard` over an `NSPasteboard` (ADR-0011).
///
/// Created only inside `PasteboardService` (from its factory) and used only there:
/// `NSPasteboard` and `NSPasteboardItem` are not `Sendable` and never leave that actor.
public final class SystemPasteboard: RawPasteboard {
    private let pasteboard: NSPasteboard
    /// `pasteboardItems` for one change count, so that one snapshot pass asks the
    /// pasteboard server for the item list once.
    private var cachedItems: (changeCount: Int, items: [NSPasteboardItem])?

    public init(_ pasteboard: NSPasteboard) {
        self.pasteboard = pasteboard
    }

    /// The general (system) pasteboard. Call this inside the actor's factory.
    public static func general() -> SystemPasteboard {
        SystemPasteboard(.general)
    }

    public var changeCount: Int {
        pasteboard.changeCount
    }

    public var types: [String]? {
        pasteboard.types?.map(\.rawValue)
    }

    public var itemTypeLists: [[String]] {
        items().map { $0.types.map(\.rawValue) }
    }

    public func data(itemIndex: Int, type: String) -> Data? {
        let items = items()
        guard items.indices.contains(itemIndex) else { return nil }
        return items[itemIndex].data(forType: NSPasteboard.PasteboardType(type))
    }

    public func write(_ items: [[TypedData]]) -> Int {
        pasteboard.clearContents()
        let objects = items.map { entry in
            let item = NSPasteboardItem()
            for typed in entry {
                item.setData(typed.data, forType: NSPasteboard.PasteboardType(typed.type))
            }
            return item
        }
        if !objects.isEmpty {
            pasteboard.writeObjects(objects)
        }
        cachedItems = nil
        return pasteboard.changeCount
    }

    public func clearContents() -> Int {
        cachedItems = nil
        return pasteboard.clearContents()
    }

    private func items() -> [NSPasteboardItem] {
        let count = pasteboard.changeCount
        if let cachedItems, cachedItems.changeCount == count {
            return cachedItems.items
        }
        let items = pasteboard.pasteboardItems ?? []
        cachedItems = (count, items)
        return items
    }
}
