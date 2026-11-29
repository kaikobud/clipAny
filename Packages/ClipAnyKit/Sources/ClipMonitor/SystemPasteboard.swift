import AppKit
import ClipShared

/// `RawPasteboard` over an `NSPasteboard` (ADR-0011).
///
/// Created only inside `PasteboardService` (from its factory) and used only there:
/// `NSPasteboard` and `NSPasteboardItem` are not `Sendable` and never leave that actor.
public final class SystemPasteboard: RawPasteboard {
    private let pasteboard: NSPasteboard
    /// A UI test's fixed clipboard access state (T-111); `nil` everywhere else.
    private let fixedAccess: PasteboardAccess?
    /// `pasteboardItems` for one change count, so that one snapshot pass asks the
    /// pasteboard server for the item list once.
    private var cachedItems: (changeCount: Int, items: [NSPasteboardItem])?

    /// - Parameter fixedAccess: DEBUG UI tests only: the access state to report.
    public init(_ pasteboard: NSPasteboard, fixedAccess: PasteboardAccess? = nil) {
        self.pasteboard = pasteboard
        self.fixedAccess = fixedAccess
    }

    /// The general pasteboard reports macOS's state (macOS 15.4+; reading it shows no
    /// alert and reads no content). A named pasteboard has no access control.
    public var access: PasteboardAccess {
        if let fixedAccess {
            return fixedAccess
        }
        guard pasteboard.name == .general else { return .unrestricted }
        if #available(macOS 15.4, *) {
            return Self.access(fromBehavior: pasteboard.accessBehavior.rawValue)
        }
        return Self.access(fromBehavior: nil)
    }

    /// clipAny's state for `NSPasteboard.AccessBehavior`'s raw value (`nil`: before
    /// macOS 15.4). An unknown future value blocks: no read rather than an alert per copy.
    static func access(fromBehavior rawValue: Int?) -> PasteboardAccess {
        guard let rawValue else { return .unrestricted }
        return switch rawValue {
        case 0: .notYetAsked
        case 2: .unrestricted
        case 3: .deny
        default: .ask
        }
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
