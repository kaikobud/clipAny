import ClipShared
import Foundation
import os

/// Pasteboard reads and writes for the monitor and the paster (ADR-0011).
public protocol PasteboardAccessing: PasteboardWriting {
    /// The current change count: one cheap IPC call, no content read.
    func changeCount() async -> Int
    /// Reads every type of every item in one pass (privacy markers first, no data).
    func snapshot(limits: SnapshotLimits) async -> SnapshotResult
    /// Whether `changeCount` resulted from one of clipAny's own recent writes (EC-25).
    func isSelfWrite(changeCount: Int) async -> Bool
    /// The own write that produced `changeCount`, with the item it wrote, if any.
    func selfWrite(changeCount: Int) async -> SelfWrite?
    /// Whether macOS lets clipAny read the pasteboard (T-111); reads no content.
    func access() async -> PasteboardAccess
}

/// The only owner of the system pasteboard (ADR-0011, architecture §5).
///
/// The `RawPasteboard` adapter is created by a `@Sendable` factory *inside* this
/// actor on first use, so the non-Sendable `NSPasteboard` never crosses an isolation
/// boundary. Reads and writes are serialized on the actor's executor, off the main
/// thread (NFR-05). Only `Sendable` values leave.
public actor PasteboardService: PasteboardAccessing {
    /// How many own writes are remembered (ADR-0011: a ring of 8).
    static let selfWriteCapacity = 8
    /// Types never read: promised (lazily produced) files and dynamic, undeclared types.
    static let skippedTypes: Set<String> = ["com.apple.pasteboard.promised-file-url"]
    static let skippedTypePrefixes = ["dyn."]
    /// Read attempts before a moving change count gives `.unstable` (EC-32).
    static let maxReadAttempts = 2

    private let factory: @Sendable () -> any RawPasteboard
    private var adapter: (any RawPasteboard)?
    private var selfWrites: [SelfWrite] = []
    let logger = Log.logger(.monitor)

    public init(factory: @escaping @Sendable () -> any RawPasteboard) {
        self.factory = factory
    }

    /// The adapter, created in this actor's isolation on first use.
    var pasteboard: any RawPasteboard {
        if let adapter {
            return adapter
        }
        let created = factory()
        adapter = created
        return created
    }

    // MARK: Reads

    public func changeCount() -> Int {
        pasteboard.changeCount
    }

    /// Reads all types of all items in one pass. A privacy marker on any item gives
    /// `.skippedPrivate` with no data read (NFR-11). If the change count moves while
    /// reading, the pass is retried once; a second move gives `.unstable` (EC-32).
    public func snapshot(limits: SnapshotLimits = .unlimited) -> SnapshotResult {
        for attempt in 1 ... Self.maxReadAttempts {
            let before = pasteboard.changeCount
            let typeLists = pasteboard.itemTypeLists
            let allTypes = Set(typeLists.joined()).union(pasteboard.types ?? [])
            // NFR-11: markers are checked from the types, before any data read.
            if let skip = privacySkip(types: allTypes) {
                return skip
            }
            if allTypes.isEmpty {
                if pasteboard.changeCount == before {
                    return .empty
                }
                continue
            }
            switch readItems(typeLists, limits: limits) {
            case let .tooLarge(bytes):
                guard limits.truncatesText, let limit = limits.maxTotalBytes,
                      let text = truncatedText(typeLists, allTypes, limit: limit)
                else {
                    return .tooLarge(bytes: bytes)
                }
                if pasteboard.changeCount == before {
                    let item = [TypedData(type: PasteboardType.plainText, data: text)]
                    return .truncated(
                        PasteboardSnapshot(changeCount: before, items: [item], types: [PasteboardType.plainText]),
                        bytes: bytes
                    )
                }
                logger.info("change count moved during read attempt \(attempt, privacy: .public)")
            case let .items(items):
                if pasteboard.changeCount == before {
                    return .snapshot(PasteboardSnapshot(changeCount: before, items: items, types: allTypes))
                }
                logger.info("change count moved during read attempt \(attempt, privacy: .public)")
            }
        }
        logger.notice("pasteboard unstable after \(Self.maxReadAttempts, privacy: .public) read attempts; skipped")
        return .unstable
    }

    private enum ReadOutcome {
        case items([[TypedData]])
        case tooLarge(Int64)
    }

    private func readItems(_ typeLists: [[String]], limits: SnapshotLimits) -> ReadOutcome {
        var total: Int64 = 0
        var items: [[TypedData]] = []
        for (index, types) in typeLists.enumerated() {
            var item: [TypedData] = []
            for type in types where Self.shouldRead(type) {
                guard let data = pasteboard.data(itemIndex: index, type: type) else { continue }
                total += Int64(data.count)
                if let limit = limits.maxTotalBytes, total > limit {
                    return .tooLarge(total)
                }
                item.append(TypedData(type: type, data: data))
            }
            items.append(item)
        }
        return .items(items)
    }

    /// F-66 truncate mode (I-14): the first item's plain text cut to `limit` bytes, on a
    /// character boundary. `nil` (skip) when the copy holds an image or a file, or no plain text.
    private func truncatedText(_ typeLists: [[String]], _ allTypes: Set<String>, limit: Int64) -> Data? {
        let nonText = Set(PasteboardType.imagePreference + [PasteboardType.fileURL, PasteboardType.legacyFilenames])
        guard allTypes.isDisjoint(with: nonText), typeLists.first?.contains(PasteboardType.plainText) == true,
              let data = pasteboard.data(itemIndex: 0, type: PasteboardType.plainText)
        else { return nil }
        return Self.utf8Prefix(data, maxBytes: Int(clamping: limit))
    }

    /// At most `maxBytes` of UTF-8 `data`, never cutting a character in two.
    static func utf8Prefix(_ data: Data, maxBytes: Int) -> Data {
        guard data.count > maxBytes else { return data }
        var end = data.startIndex + max(maxBytes, 0)
        // A continuation byte (10xxxxxx) at the cut belongs to the character before it.
        while end > data.startIndex, data[end] & 0b1100_0000 == 0b1000_0000 {
            end -= 1
        }
        return data[data.startIndex ..< end]
    }

    static func shouldRead(_ type: String) -> Bool {
        !skippedTypes.contains(type) && !skippedTypePrefixes.contains { type.hasPrefix($0) }
    }

    // MARK: Access (T-111)

    /// macOS's clipboard access state; one cheap call, no content read, no alert.
    public func access() -> PasteboardAccess {
        pasteboard.access
    }

    // MARK: Writes

    public func write(_ content: ClipContent, mode: PasteboardWriteMode) -> Int {
        let items = Self.pasteboardItems(for: content, mode: mode)
        let count = pasteboard.write(items)
        remember(SelfWrite(changeCount: count, itemID: content.id))
        logger.debug("wrote item \(content.id.rawValue, privacy: .public) (\(items.count, privacy: .public) pasteboard items)")
        return count
    }

    public func clearContents() -> Int {
        let count = pasteboard.clearContents()
        remember(SelfWrite(changeCount: count, itemID: nil))
        return count
    }

    public func isSelfWrite(changeCount: Int) -> Bool {
        selfWrite(changeCount: changeCount) != nil
    }

    public func selfWrite(changeCount: Int) -> SelfWrite? {
        selfWrites.last { $0.changeCount == changeCount }
    }

    private func remember(_ write: SelfWrite) {
        selfWrites.append(write)
        if selfWrites.count > Self.selfWriteCapacity {
            selfWrites.removeFirst(selfWrites.count - Self.selfWriteCapacity)
        }
    }

    /// The pasteboard items for `content`, grouped by item index in stored order.
    ///
    /// `.plainTextKeepingFiles` (F-23) keeps only plain text and file URLs, so file
    /// items still paste as files (AC2). Rich text without a plain representation
    /// gets its derived plain text. Content with nothing textual (an image) is written
    /// in full rather than emptying the pasteboard. A colour item gives its hex (F-06).
    static func pasteboardItems(for content: ClipContent, mode: PasteboardWriteMode) -> [[TypedData]] {
        let full = groupedItems(content.representations)
        guard mode == .plainTextKeepingFiles else { return full }
        if content.kind == .color, let hex = content.nativeColorHex {
            return [[TypedData(type: PasteboardType.plainText, data: Data(hex.utf8))]]
        }
        let kept: Set<String> = [PasteboardType.plainText, PasteboardType.fileURL]
        var plain = full.map { item in item.filter { kept.contains($0.type) } }
        if plain.joined().isEmpty, let text = content.plainText {
            plain = [[TypedData(type: PasteboardType.plainText, data: Data(text.utf8))]]
        }
        plain.removeAll(where: \.isEmpty)
        return plain.isEmpty ? full : plain
    }

    private static func groupedItems(_ representations: [Representation]) -> [[TypedData]] {
        let indices = Set(representations.map(\.pasteboardItemIndex)).sorted()
        return indices.map { index in
            representations
                .filter { $0.pasteboardItemIndex == index }
                .map { TypedData(type: $0.type, data: $0.data) }
        }
    }
}
