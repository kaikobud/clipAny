import ClipShared
import Foundation

/// An in-memory `HistoryReading` + `HistoryEditing` for view-model tests
/// (architecture §11). Records every mutation and publishes the new summary list to
/// every `summaryChanges` stream, like the store's `ValueObservation`.
///
/// Order: pins first (by `pinOrder`), then unpinned items. The order given is taken
/// as "Last copied" (newest first); "First copied" reverses it, and "Number of
/// copies" sorts it by `copyCount`, descending (stable). Every requested sort is
/// recorded in ``requestedSorts``.
public actor FakeHistory: HistoryReading, HistoryEditing {
    public enum FakeError: Error, Equatable, DuplicateContentReporting {
        case notFound(ItemID)
        /// ``replaceText(_:for:)``: another item already has that text (F-29 AC2).
        case duplicateContent(ItemID)
        /// See ``failObservations(_:)``.
        case observationFailed

        public var duplicateItem: ItemID? {
            if case let .duplicateContent(id) = self {
                return id
            }
            return nil
        }
    }

    /// One `setPinned` call.
    public struct PinCall: Sendable, Equatable {
        public let pinned: Bool
        public let id: ItemID
        public let key: PinKey?

        public init(pinned: Bool, id: ItemID, key: PinKey?) {
            self.pinned = pinned
            self.id = id
            self.key = key
        }
    }

    private var items: [ClipSummary]
    private var contents: [ItemID: ClipContent] = [:]
    private var continuations: [UUID: (
        sort: ClipShared.SortOrder,
        continuation: AsyncThrowingStream<[ClipSummary], any Error>.Continuation
    )] = [:]
    private var nextID: Int64
    /// Chooses the key ``pin(_:)`` assigns from the keys in use.
    private let pinKeyChooser: @Sendable (Set<PinKey>) -> PinKey?

    public private(set) var deleted: [[ItemID]] = []
    public private(set) var pinCalls: [PinCall] = []
    public private(set) var clearCalls: [ClearScope] = []
    /// The sort of every `summaryChanges` subscription, in order.
    public private(set) var requestedSorts: [ClipShared.SortOrder] = []
    private var failingObservations = 0

    /// - Parameter pinKeyChooser: the key ``pin(_:)`` gives a new pin, from the keys in
    ///   use; by default a random unused allowed key (I-07), like the store.
    public init(
        _ summaries: [ClipSummary] = [],
        pinKeyChooser: @escaping @Sendable (Set<PinKey>) -> PinKey? = { used in
            PinKey.allowed.filter { !used.contains($0) }.randomElement()
        }
    ) {
        items = summaries
        nextID = (summaries.map(\.id.rawValue).max() ?? 0) + 1
        self.pinKeyChooser = pinKeyChooser
    }

    /// A text summary with `id` and `title`.
    public static func text(_ id: Int64, _ title: String, pinKey: PinKey? = nil, pinOrder: Int? = nil) -> ClipSummary {
        let date = Date(timeIntervalSince1970: 1_800_000_000 - Double(id))
        return ClipSummary(
            id: ItemID(id), kind: .text, title: title, isPinned: pinOrder != nil, pinKey: pinKey, pinOrder: pinOrder,
            firstCopiedAt: date, lastCopiedAt: date, byteSize: Int64(title.utf8.count)
        )
    }

    /// Replaces the history, as if copies arrived or were removed elsewhere (EC-30).
    public func setSummaries(_ summaries: [ClipSummary]) {
        items = summaries
        publish()
    }

    /// The next `count` `summaryChanges` streams fail at once, as a database error would
    /// make them.
    public func failObservations(_ count: Int) {
        failingObservations = count
    }

    /// Every open `summaryChanges` stream fails now.
    public func breakObservations() {
        for entry in continuations.values {
            entry.continuation.finish(throwing: FakeError.observationFailed)
        }
        continuations = [:]
    }

    public func setContent(_ content: ClipContent) {
        contents[content.id] = content
    }

    // MARK: HistoryReading

    public func summaries(sort: ClipShared.SortOrder) -> [ClipSummary] {
        ordered(by: sort)
    }

    public nonisolated func summaryChanges(sort: ClipShared.SortOrder) -> AsyncThrowingStream<[ClipSummary], any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: [ClipSummary].self, throwing: (any Error).self)
        let id = UUID()
        Task { await self.register(continuation, id: id, sort: sort) }
        continuation.onTermination = { _ in
            Task { await self.unregister(id) }
        }
        return stream
    }

    public func content(for id: ItemID) throws -> ClipContent {
        guard let content = contents[id] else { throw FakeError.notFound(id) }
        return content
    }

    public func searchDocuments() -> [SearchDocument] {
        ordered.map { SearchDocument(id: $0.id, title: $0.displayTitle, text: $0.title) }
    }

    public func summary(at position: Int, sort _: ClipShared.SortOrder) -> ClipSummary? {
        let history = items.filter { $0.collection == .history }
        let unpinnedFirst = history.filter { !$0.isPinned } + ordered.filter { $0.isPinned && $0.collection == .history }
        return unpinnedFirst.indices.contains(position - 1) ? unpinnedFirst[position - 1] : nil
    }

    public func databaseSizeBytes() -> Int64 {
        items.reduce(0) { $0 + $1.byteSize }
    }

    // MARK: HistoryEditing

    public func delete(_ ids: [ItemID]) {
        deleted.append(ids)
        items.removeAll { ids.contains($0.id) }
        publish()
    }

    public func clear(_ scope: ClearScope) -> Int {
        clearCalls.append(scope)
        let before = items.count
        items.removeAll { $0.collection == .history && (scope == .all || !($0.isPinned || $0.isProtected)) }
        publish()
        return before - items.count
    }

    public func setPinned(_ pinned: Bool, for id: ItemID, key: PinKey?) throws {
        pinCalls.append(PinCall(pinned: pinned, id: id, key: key))
        let order = pinned ? (items.compactMap(\.pinOrder).max() ?? -1) + 1 : nil
        try update(id) { $0.withPin(pinned, key: pinned ? key : nil, order: order) }
    }

    /// Recorded as a `setPinned(true, …)` call with the chosen key.
    @discardableResult
    public func pin(_ id: ItemID) throws -> PinKey? {
        guard let item = items.first(where: { $0.id == id }) else { throw FakeError.notFound(id) }
        guard !item.isPinned else { return item.pinKey }
        let key = pinKeyChooser(Set(items.compactMap(\.pinKey)))
        try setPinned(true, for: id, key: key)
        return key
    }

    public func setPinKey(_ key: PinKey?, for id: ItemID) throws {
        try update(id) { $0.withPin($0.isPinned, key: key, order: $0.pinOrder) }
    }

    public func setCustomTitle(_ title: String?, for id: ItemID) throws {
        try update(id) { $0.withCustomTitle(title) }
    }

    public func setProtected(_ protected: Bool, for id: ItemID) throws {
        try update(id) { $0.withProtection(protected) }
    }

    public func setExpiry(_ date: Date?, for id: ItemID) throws {
        try update(id) { $0.withExpiry(date) }
    }

    public func movePin(_ id: ItemID, to index: Int) throws {
        var pins = ordered.filter(\.isPinned)
        guard let from = pins.firstIndex(where: { $0.id == id }) else { throw FakeError.notFound(id) }
        let pin = pins.remove(at: from)
        pins.insert(pin, at: min(max(index, 0), pins.count))
        let orders = Dictionary(uniqueKeysWithValues: pins.enumerated().map { ($0.element.id, $0.offset) })
        items = items.map { $0.isPinned ? $0.withPin(true, key: $0.pinKey, order: orders[$0.id]) : $0 }
        publish()
    }

    /// Refused when another item already has `text` as its title (the fake's content).
    public func replaceText(_ text: String, for id: ItemID) throws {
        if let holder = items.first(where: { $0.id != id && $0.title == text }) {
            throw FakeError.duplicateContent(holder.id)
        }
        try update(id) { $0.withTitle(text) }
    }

    public func insertManualText(_ text: String, at _: Date) -> ItemID {
        let id = ItemID(nextID)
        nextID += 1
        items.insert(Self.text(id.rawValue, text), at: 0)
        publish()
        return id
    }

    /// Like the store's record path: merged into the item with the same title (moved
    /// to the top, copy count + 1), else inserted as item 1; then the unpinned surplus
    /// over the limit goes from the end, never that item.
    public func insertManualText(_ text: String, at date: Date, policy: RetentionPolicy) -> RecordOutcome {
        let id: ItemID
        let merged: Bool
        if let index = items.firstIndex(where: { $0.title == text }) {
            let item = items.remove(at: index)
            items.insert(item.withCopyCount(item.copyCount + 1), at: 0)
            id = item.id
            merged = true
        } else {
            id = insertManualText(text, at: date)
            merged = false
        }
        let unpinned = items.filter { !$0.isPinned && !$0.isProtected && $0.collection == .history && $0.id != id }
        let surplus = max(0, unpinned.count + 1 - max(policy.historyLimit, 0))
        let evicted = unpinned.suffix(surplus).map(\.id)
        items.removeAll { evicted.contains($0.id) }
        publish()
        return merged ? .merged(id, evicted: evicted) : .inserted(id, evicted: evicted)
    }

    /// F-64: unpinned, out of the history list.
    public func addToSnippets(_ id: ItemID) throws {
        try update(id) { $0.withPin(false, key: nil, order: nil).inCollection(.snippet) }
    }

    /// F-64: merged into an item with the same title, else a new item; either becomes the snippet.
    @discardableResult
    public func insertSnippet(_ text: String, at date: Date) throws -> ItemID {
        let id = items.first(where: { $0.title == text })?.id ?? insertManualText(text, at: date)
        try addToSnippets(id)
        return id
    }

    public func applyRetention(_ policy: RetentionPolicy) -> [ItemID] {
        let unpinned = items.filter { !$0.isPinned && !$0.isProtected && $0.collection == .history }
        guard unpinned.count > policy.historyLimit else { return [] }
        let evicted = unpinned.suffix(unpinned.count - policy.historyLimit).map(\.id)
        items.removeAll { evicted.contains($0.id) }
        publish()
        return evicted
    }

    // MARK: Internals

    private var ordered: [ClipSummary] {
        ordered(by: .lastCopied)
    }

    private func ordered(by sort: ClipShared.SortOrder) -> [ClipSummary] {
        let history = items.filter { $0.collection == .history }
        let pins = history.filter(\.isPinned).sorted { ($0.pinOrder ?? 0) < ($1.pinOrder ?? 0) }
        let unpinned = history.filter { !$0.isPinned }
        // F-64: after the history, by title, as the store lists them.
        let snippets = items.filter { $0.collection == .snippet }
            .sorted { $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending }
        switch sort {
        case .lastCopied:
            return pins + unpinned + snippets
        case .firstCopied:
            return pins + unpinned.reversed() + snippets
        case .copyCount:
            let byCount = unpinned.enumerated().sorted { lhs, rhs in
                lhs.element.copyCount != rhs.element.copyCount ? lhs.element.copyCount > rhs.element.copyCount : lhs.offset < rhs.offset
            }
            return pins + byCount.map(\.element) + snippets
        }
    }

    private func update(_ id: ItemID, _ change: (ClipSummary) -> ClipSummary) throws {
        guard let index = items.firstIndex(where: { $0.id == id }) else { throw FakeError.notFound(id) }
        items[index] = change(items[index])
        publish()
    }

    private func register(
        _ continuation: AsyncThrowingStream<[ClipSummary], any Error>.Continuation,
        id: UUID,
        sort: ClipShared.SortOrder
    ) {
        requestedSorts.append(sort)
        if failingObservations > 0 {
            failingObservations -= 1
            continuation.finish(throwing: FakeError.observationFailed)
            return
        }
        continuations[id] = (sort, continuation)
        continuation.yield(ordered(by: sort))
    }

    private func unregister(_ id: UUID) {
        continuations[id] = nil
    }

    private func publish() {
        for (sort, continuation) in continuations.values {
            continuation.yield(ordered(by: sort))
        }
    }
}

private extension ClipSummary {
    func withPin(_ isPinned: Bool, key: PinKey?, order: Int?) -> ClipSummary {
        copy(title: title, customTitle: customTitle, isPinned: isPinned, pinKey: key, pinOrder: order)
    }

    func withTitle(_ title: String) -> ClipSummary {
        copy(title: title, customTitle: customTitle, isPinned: isPinned, pinKey: pinKey, pinOrder: pinOrder)
    }

    func withCustomTitle(_ customTitle: String?) -> ClipSummary {
        copy(title: title, customTitle: customTitle, isPinned: isPinned, pinKey: pinKey, pinOrder: pinOrder)
    }

    func withCopyCount(_ copyCount: Int) -> ClipSummary {
        copy(title: title, customTitle: customTitle, isPinned: isPinned, pinKey: pinKey, pinOrder: pinOrder, copyCount: copyCount)
    }

    func withExpiry(_ date: Date?) -> ClipSummary {
        copy(title: title, customTitle: customTitle, isPinned: isPinned, pinKey: pinKey, pinOrder: pinOrder, expiresAt: .some(date))
    }

    func withProtection(_ isProtected: Bool) -> ClipSummary {
        ClipSummary(
            id: id, kind: kind, title: title, customTitle: customTitle, isPinned: isPinned, pinKey: pinKey, pinOrder: pinOrder,
            copyCount: copyCount, firstCopiedAt: firstCopiedAt, lastCopiedAt: lastCopiedAt, source: source,
            thumbnailPNG: thumbnailPNG, pixelSize: pixelSize, byteSize: byteSize, colorHex: colorHex, fileCount: fileCount,
            isProtected: isProtected, collection: collection, expiresAt: expiresAt, hasMoreLines: hasMoreLines
        )
    }

    func inCollection(_ collection: ItemCollection) -> ClipSummary {
        ClipSummary(
            id: id, kind: kind, title: title, customTitle: customTitle, isPinned: isPinned, pinKey: pinKey, pinOrder: pinOrder,
            copyCount: copyCount, firstCopiedAt: firstCopiedAt, lastCopiedAt: lastCopiedAt, source: source,
            thumbnailPNG: thumbnailPNG, pixelSize: pixelSize, byteSize: byteSize, colorHex: colorHex, fileCount: fileCount,
            isProtected: isProtected, collection: collection, expiresAt: expiresAt, hasMoreLines: hasMoreLines
        )
    }

    private func copy(
        title: String,
        customTitle: String?,
        isPinned: Bool,
        pinKey: PinKey?,
        pinOrder: Int?,
        copyCount: Int? = nil,
        expiresAt: Date?? = nil
    ) -> ClipSummary {
        ClipSummary(
            id: id, kind: kind, title: title, customTitle: customTitle, isPinned: isPinned, pinKey: pinKey, pinOrder: pinOrder,
            copyCount: copyCount ?? self.copyCount, firstCopiedAt: firstCopiedAt, lastCopiedAt: lastCopiedAt, source: source,
            thumbnailPNG: thumbnailPNG, pixelSize: pixelSize, byteSize: byteSize, colorHex: colorHex, fileCount: fileCount,
            isProtected: isProtected, collection: collection, expiresAt: expiresAt ?? self.expiresAt,
            hasMoreLines: hasMoreLines
        )
    }
}
