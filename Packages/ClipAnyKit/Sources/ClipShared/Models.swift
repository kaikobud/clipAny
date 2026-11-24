import Foundation

// Domain value types shared by every module (architecture §3.1). All are `Sendable`
// values; none carries AppKit or database objects across a boundary.

/// The database id of a history item.
public struct ItemID: Hashable, Sendable, Codable, Comparable, CustomStringConvertible {
    public let rawValue: Int64

    public init(_ rawValue: Int64) {
        self.rawValue = rawValue
    }

    public static func < (lhs: ItemID, rhs: ItemID) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    public var description: String {
        "#\(rawValue)"
    }
}

/// What an item holds. Raw values are stored in the database (`item.kind`).
public enum ItemKind: String, Sendable, Codable, CaseIterable {
    case text, richText, image, file, color
}

/// Where a copy came from. `isRemoteDevice` marks Universal Clipboard copies,
/// shown as "Other device" (EC-20).
public struct AppIdentity: Hashable, Sendable, Codable {
    public let bundleID: String?
    public let name: String
    public let isRemoteDevice: Bool

    public init(bundleID: String?, name: String, isRemoteDevice: Bool = false) {
        self.bundleID = bundleID
        self.name = name
        self.isRemoteDevice = isRemoteDevice
    }
}

/// One pasteboard type and its bytes.
public struct TypedData: Sendable, Equatable {
    public let type: String
    public let data: Data

    public init(type: String, data: Data) {
        self.type = type
        self.data = data
    }
}

/// One stored representation: a type of one `NSPasteboardItem` (by index, EC-03).
public struct Representation: Sendable, Equatable {
    public let pasteboardItemIndex: Int
    public let type: String
    public let data: Data

    public init(pasteboardItemIndex: Int, type: String, data: Data) {
        self.pasteboardItemIndex = pasteboardItemIndex
        self.type = type
        self.data = data
    }
}

/// Pixel dimensions of an image item.
public struct PixelSize: Hashable, Sendable, Codable {
    public let width: Int
    public let height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }
}

/// A capture, ready to be recorded (built by `ClipMonitor`, stored by `ClipHistory`).
public struct NewClip: Sendable, Equatable {
    /// The cap on ``searchText`` (NFR-06).
    public static let searchTextLimit = 100_000

    public var kind: ItemKind
    public var title: String
    /// The copied text has lines that ``title`` doesn't show (F-50 AC2).
    public var hasMoreLines: Bool
    /// At most ``searchTextLimit`` characters.
    public var searchText: String
    public var contentHash: ContentHash
    public var representations: [Representation]
    public var source: AppIdentity?
    public var thumbnailPNG: Data?
    public var pixelSize: PixelSize?
    public var colorHex: String?
    public var fileCount: Int
    public var byteSize: Int64
    public var capturedAt: Date

    public init(
        kind: ItemKind,
        title: String,
        hasMoreLines: Bool = false,
        searchText: String,
        contentHash: ContentHash,
        representations: [Representation],
        source: AppIdentity? = nil,
        thumbnailPNG: Data? = nil,
        pixelSize: PixelSize? = nil,
        colorHex: String? = nil,
        fileCount: Int = 0,
        byteSize: Int64? = nil,
        capturedAt: Date
    ) {
        self.kind = kind
        self.title = title
        self.hasMoreLines = hasMoreLines
        self.searchText = searchText
        self.contentHash = contentHash
        self.representations = representations
        self.source = source
        self.thumbnailPNG = thumbnailPNG
        self.pixelSize = pixelSize
        self.colorHex = colorHex
        self.fileCount = fileCount
        self.byteSize = byteSize ?? representations.reduce(0) { $0 + Int64($1.data.count) }
        self.capturedAt = capturedAt
    }
}

/// Snippets (F-64) are kept apart from the history: never evicted or cleared.
public enum ItemCollection: String, Sendable, Codable {
    case history, snippet
}

/// What the list shows for one item. Carries no representation bytes (F-03 lazy, NFR-04).
public struct ClipSummary: Sendable, Equatable, Identifiable {
    public let id: ItemID
    public let kind: ItemKind
    public let title: String
    public let customTitle: String?
    public let isPinned: Bool
    public let pinKey: PinKey?
    public let pinOrder: Int?
    public let copyCount: Int
    public let firstCopiedAt: Date
    public let lastCopiedAt: Date
    public let source: AppIdentity?
    public let thumbnailPNG: Data?
    public let pixelSize: PixelSize?
    public let byteSize: Int64
    public let colorHex: String?
    public let fileCount: Int
    // Schema v2 (T-091, architecture §4.2).
    public let isProtected: Bool
    public let collection: ItemCollection
    public let expiresAt: Date?
    /// The captured text has lines that ``title`` doesn't show (F-50 AC2).
    public let hasMoreLines: Bool

    public init(
        id: ItemID,
        kind: ItemKind,
        title: String,
        customTitle: String? = nil,
        isPinned: Bool = false,
        pinKey: PinKey? = nil,
        pinOrder: Int? = nil,
        copyCount: Int = 1,
        firstCopiedAt: Date,
        lastCopiedAt: Date,
        source: AppIdentity? = nil,
        thumbnailPNG: Data? = nil,
        pixelSize: PixelSize? = nil,
        byteSize: Int64,
        colorHex: String? = nil,
        fileCount: Int = 0,
        isProtected: Bool = false,
        collection: ItemCollection = .history,
        expiresAt: Date? = nil,
        hasMoreLines: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.customTitle = customTitle
        self.isPinned = isPinned
        self.pinKey = pinKey
        self.pinOrder = pinOrder
        self.copyCount = copyCount
        self.firstCopiedAt = firstCopiedAt
        self.lastCopiedAt = lastCopiedAt
        self.source = source
        self.thumbnailPNG = thumbnailPNG
        self.pixelSize = pixelSize
        self.byteSize = byteSize
        self.colorHex = colorHex
        self.fileCount = fileCount
        self.isProtected = isProtected
        self.collection = collection
        self.expiresAt = expiresAt
        self.hasMoreLines = hasMoreLines
    }

    /// The title the row shows: the custom title (F-29) if set, else the captured one.
    public var displayTitle: String {
        customTitle ?? title
    }
}

/// An item's full content, loaded on demand (F-03 lazy). See `ClipContent+Derived.swift`.
public struct ClipContent: Sendable, Equatable {
    public let id: ItemID
    public let kind: ItemKind
    public let representations: [Representation]
    /// The text recognised in an image item (F-18), once OCR has run.
    public let ocrText: String?

    public init(id: ItemID, kind: ItemKind, representations: [Representation], ocrText: String? = nil) {
        self.id = id
        self.kind = kind
        self.representations = representations
        self.ocrText = ocrText
    }
}

/// What the search index sees for one item.
public struct SearchDocument: Sendable, Equatable {
    public let id: ItemID
    public let title: String
    public let text: String
    public let ocrText: String?

    public init(id: ItemID, title: String, text: String, ocrText: String? = nil) {
        self.id = id
        self.title = title
        self.text = text
        self.ocrText = ocrText
    }
}

/// F-36. Raw values are stored in preferences.
public enum SortOrder: String, Sendable, Codable, CaseIterable {
    case lastCopied, firstCopied, copyCount
}

/// F-27. Raw values are stored in preferences.
public enum PinPlacement: String, Sendable, Codable, CaseIterable {
    case top, bottom
}

/// F-43: "Clear" keeps pins and protected items (F-67); "Clear all" removes both. Neither
/// removes snippets (F-64).
public enum ClearScope: Sendable, Equatable {
    case unpinned, all
}

/// The size limit and the sort that decides what is evicted first (F-35, F-36 AC2).
public struct RetentionPolicy: Sendable, Equatable {
    public var historyLimit: Int
    public var sort: SortOrder

    public init(historyLimit: Int, sort: SortOrder) {
        self.historyLimit = historyLimit
        self.sort = sort
    }
}

/// The result of `ClipRecording.record`.
public enum RecordOutcome: Sendable, Equatable {
    case inserted(ItemID, evicted: [ItemID])
    case merged(ItemID, evicted: [ItemID])

    public var id: ItemID {
        switch self {
        case let .inserted(id, _), let .merged(id, _): id
        }
    }

    public var evicted: [ItemID] {
        switch self {
        case let .inserted(_, evicted), let .merged(_, evicted): evicted
        }
    }
}

/// Everything read from the pasteboard in one pass (ADR-0011).
public struct PasteboardSnapshot: Sendable, Equatable {
    public let changeCount: Int
    /// One entry per `NSPasteboardItem`, each with its types in their original order.
    public let items: [[TypedData]]
    public let types: Set<String>

    public init(changeCount: Int, items: [[TypedData]], types: Set<String>? = nil) {
        self.changeCount = changeCount
        self.items = items
        self.types = types ?? Set(items.flatMap { $0.map(\.type) })
    }
}

/// ↩ / ⌥↩ / ⌥⇧↩ (and the matching clicks).
public enum SelectGesture: Sendable, Equatable {
    case primary, alternate, plain
}

/// What selecting an item does once the role swap (F-24) is resolved.
public enum PasteAction: Sendable, Equatable {
    case copy, paste, pastePlain
}

/// How `PasteboardWriting.write` puts content on the pasteboard (F-23 AC2).
public enum PasteboardWriteMode: Sendable, Equatable {
    case full, plainTextKeepingFiles
}

/// The two user actions that may show the system Accessibility prompt (ADR-0014).
public enum AccessibilityPromptReason: Sendable, Equatable {
    case userEnabledAutoPaste, userClickedGrantAccess
}
