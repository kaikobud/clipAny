import Foundation

// Boundary protocols (architecture §3.1). They are implemented in one module and
// injected into another by the composition root, so that UI modules never depend
// on ClipHistory (architecture §2).

/// Recording side of the history store. `ClipHistory` implements it; `ClipMonitor` uses it.
public protocol ClipRecording: Sendable {
    /// Inserts or merges (F-37), then evicts per `policy` (F-35), in one transaction.
    func record(_ clip: NewClip, policy: RetentionPolicy) async throws -> RecordOutcome
    /// clipAny's own re-copy: updates the last-copied time only (EC-25, I-02).
    func touch(_ id: ItemID, at date: Date) async throws
    /// Removes a cleared secret with a scrubbing delete (F-42).
    func forget(_ id: ItemID) async throws
    /// Stores recognised text for an image item (F-18).
    func setOCRText(_ text: String, for id: ItemID) async throws
}

/// UI-facing reads.
public protocol HistoryReading: Sendable {
    /// Pins first (by pin order), then unpinned items in `sort` order.
    func summaries(sort: SortOrder) async throws -> [ClipSummary]
    /// The current summaries, then a new array after every change.
    func summaryChanges(sort: SortOrder) -> AsyncThrowingStream<[ClipSummary], any Error>
    func content(for id: ItemID) async throws -> ClipContent
    func searchDocuments() async throws -> [SearchDocument]
    /// 1-based position in the unpinned-first order (F-60, I-13); `nil` when out of range.
    func summary(at position: Int, sort: SortOrder) async throws -> ClipSummary?
    func databaseSizeBytes() async throws -> Int64
}

/// F-62: what an import did.
public struct HistoryImportSummary: Sendable, Equatable {
    /// New items.
    public let imported: Int
    /// Items already stored, or repeated in the file.
    public let skipped: Int

    public init(imported: Int, skipped: Int) {
        self.imported = imported
        self.skipped = skipped
    }
}

/// F-62: the history as a JSON export, and back.
public protocol HistoryTransferring: Sendable {
    func exportData() async throws -> Data
    /// All or nothing: a file that fails its check throws and changes nothing.
    @discardableResult
    func importData(_ data: Data) async throws -> HistoryImportSummary
}

/// UI-facing mutations.
public protocol HistoryEditing: Sendable {
    /// Scrubbing delete (NFR-13).
    func delete(_ ids: [ItemID]) async throws
    /// Returns the number of items removed.
    func clear(_ scope: ClearScope) async throws -> Int
    func setPinned(_ pinned: Bool, for id: ItemID, key: PinKey?) async throws
    /// F-26, F-28: pins the item with a random unused key (I-07), chosen by the store
    /// so two pins never share one. A pinned item keeps its key. Returns the key;
    /// `nil` = None (every allowed key is taken).
    @discardableResult
    func pin(_ id: ItemID) async throws -> PinKey?
    func setPinKey(_ key: PinKey?, for id: ItemID) async throws
    func setCustomTitle(_ title: String?, for id: ItemID) async throws
    /// F-67: a protected item is spared by the size limit and "Clear".
    func setProtected(_ protected: Bool, for id: ItemID) async throws
    /// F-63: the item's own time to live ends at `date`; `nil` = never.
    func setExpiry(_ date: Date?, for id: ItemID) async throws
    func movePin(_ id: ItemID, to index: Int) async throws
    /// F-29 AC2.
    func replaceText(_ text: String, for id: ItemID) async throws
    /// A text item typed by the user, as item 1, without eviction (seeding, tests).
    func insertManualText(_ text: String, at date: Date) async throws -> ItemID
    /// F-58: the text typed in the popup's search field as a new text item, through
    /// the same path as a copy (`ClipRecording.record`): an identical item is merged
    /// (F-37) and the history size limit evicts per `policy` (F-35), never the new item.
    func insertManualText(_ text: String, at date: Date, policy: RetentionPolicy) async throws -> RecordOutcome
    /// Evicts down to a (lowered) limit; returns the evicted ids (F-35 AC2).
    func applyRetention(_ policy: RetentionPolicy) async throws -> [ItemID]
    /// F-64: the item becomes a snippet: out of the history list, unpinned, never
    /// evicted or cleared; only an explicit delete removes it.
    func addToSnippets(_ id: ItemID) async throws
    /// F-64: `text` as a new snippet; an item with the same content becomes the snippet.
    @discardableResult
    func insertSnippet(_ text: String, at date: Date) async throws -> ItemID
}

/// An edit refused because another item already has that content (F-29 AC2: the
/// two are never merged). The store's error reports it; UI modules recognise it
/// without depending on the store.
public protocol DuplicateContentReporting: Error {
    /// The item that already has the content; `nil` for any other failure.
    var duplicateItem: ItemID? { get }
}

/// A copy that could not be stored because the disk is full (EC-34). The store's error
/// reports it; the monitor recognises it without depending on the store.
public protocol DiskFullReporting: Error {
    var isDiskFull: Bool { get }
}

/// Pasteboard writes. `ClipMonitor.PasteboardService` implements it.
public protocol PasteboardWriting: Sendable {
    /// Returns the pasteboard's new change count.
    func write(_ content: ClipContent, mode: PasteboardWriteMode) async -> Int
    /// Empties the pasteboard (F-45); returns the new change count.
    func clearContents() async -> Int
}

/// Accessibility trust (ADR-0014). `ClipPermissions` implements it.
@MainActor
public protocol AccessibilityPermissionProviding: AnyObject {
    /// `AXIsProcessTrusted()`: never prompts.
    var isTrusted: Bool { get }
    func requestSystemPrompt(reason: AccessibilityPromptReason)
}

/// Sparkle wrapper. `ClipUpdates` implements it.
@MainActor
public protocol UpdateControlling: AnyObject {
    var automaticallyChecksForUpdates: Bool { get set }
    var canCheckForUpdates: Bool { get }
    func checkForUpdates()
}
