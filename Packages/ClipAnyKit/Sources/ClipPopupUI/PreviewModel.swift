import AppKit
import ClipSearch
import ClipSettings
import ClipShared
import Foundation
import Observation
import os

/// What the preview shows of an item's content (F-31). Built off the main actor.
public enum PreviewBody: Sendable, Equatable {
    /// Plain text (also HTML, as its plain text: I-05, EC-04), at most
    /// ``PreviewModel/textLimit`` bytes; `truncated` when there was more (EC-01).
    case text(String, truncated: Bool)
    /// RTF, rendered with its formatting.
    case richText(AttributedString)
    /// An image, downsampled for the panel (PNG bytes, NFR-04).
    case image(Data)
    /// Nothing to show (e.g. the content couldn't be read).
    case unavailable
}

/// The preview's metadata grid (F-31 AC1, AC2).
public struct PreviewMetadata: Sendable, Equatable {
    public let source: String?
    /// The source app's bundle identifier, for its icon (F-32).
    public let sourceBundleID: String?
    public let firstCopied: Date
    public let lastCopied: Date
    public let copyCount: Int
    public let pixelSize: PixelSize?
    public let byteSize: Int64
    /// When the item's own time to live ends (F-63).
    public let expires: Date?

    public init(summary: ClipSummary) {
        source = summary.source?.name
        sourceBundleID = summary.source?.bundleID
        firstCopied = summary.firstCopiedAt
        lastCopied = summary.lastCopiedAt
        copyCount = summary.copyCount
        pixelSize = summary.pixelSize
        byteSize = summary.byteSize
        expires = summary.expiresAt
    }

    /// "1920 × 1080" for an image, else `nil` (F-31 AC2).
    public var dimensionsText: String? {
        pixelSize.map { "\($0.width) × \($0.height)" }
    }

    /// The item's size, e.g. "2.1 MB".
    public var sizeText: String {
        ByteCountFormatter.string(fromByteCount: byteSize, countStyle: .file)
    }
}

/// The preview panel's state (F-31, I-09; architecture §8).
///
/// - ⌃Space (``toggle()``) opens and closes it for the selected item (AC4).
/// - With "Open the preview automatically" on, it opens once the same item has
///   stayed selected for the delay (default 1,500 ms, AC3). The timer runs on the
///   injected `Clock`, only while the popup is open, and restarts on every selection
///   change (I-09). With the setting off it never opens by itself.
/// - Content is loaded lazily with `HistoryReading.content(for:)` and turned into a
///   ``PreviewBody`` off the main actor: text capped at 2 MB (EC-01), RTF rendered,
///   HTML as plain text and never rendered (I-05, EC-04), images downsampled with
///   ImageIO.
/// - A text pin can be edited in place (F-29 AC2, ``beginEditing()``): saving goes
///   through `HistoryEditing.replaceText` (new representation, hash and search
///   text) and then updates the search index. An edit that would make the pin
///   identical to another item is refused with a message, never merged.
@MainActor
@Observable
public final class PreviewModel {
    /// The most text shown: the first 2 MB (EC-01).
    public nonisolated static let textLimit = 2 * 1_048_576
    /// The longest side of a preview image, in pixels.
    public nonisolated static let imageMaxPixelSize = 1600

    public private(set) var isOpen = false
    /// The item shown (the popup's selection).
    public private(set) var item: ItemID?
    public private(set) var metadata: PreviewMetadata?
    /// `nil` while loading.
    public private(set) var body: PreviewBody?
    /// The text recognised in the shown image (F-18), if any: "Copy text" copies it.
    public private(set) var ocrText: String?
    /// Editing the pin's text (F-29 AC2).
    public private(set) var isEditing = false
    /// The text being edited.
    public var draft = ""
    /// Why the last save was refused (e.g. another item already has that text).
    public private(set) var editError: String?
    /// A save is running.
    public private(set) var isSaving = false
    /// Called when ``isOpen`` changes (the popup shows or hides the panel).
    @ObservationIgnored public var onOpenChange: ((Bool) -> Void)?
    /// Called when ``isEditing`` changes: the panel takes key focus for the editor
    /// while editing and gives it back to the popup afterwards.
    @ObservationIgnored public var onEditingChange: ((Bool) -> Void)?
    /// Called after an edit was saved and indexed (a shown search runs again).
    @ObservationIgnored public var onContentEdited: (() -> Void)?
    /// "Copy text" (F-18 AC2): the popup's actions put the text on the pasteboard.
    @ObservationIgnored public var onCopyText: ((String, ItemID) async -> Void)?
    /// "Save Image…" (F-68): the popup asks the app to save the shown image.
    @ObservationIgnored public var onSaveImage: (() async -> Void)?

    @ObservationIgnored private let reader: any HistoryReading
    @ObservationIgnored let editor: (any HistoryEditing)?
    @ObservationIgnored private let search: (any SearchServing)?
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let clock: any Clock<Duration>
    /// The selected item's summary (observed: pinning it makes it editable).
    private(set) var summary: ClipSummary?
    @ObservationIgnored private var isPopupOpen = false
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored let logger = Log.logger(.popup)
    /// The date an expiry counts from (F-63).
    @ObservationIgnored var now: () -> Date = { Date() }

    /// - Parameters:
    ///   - editor: saves edited pins (F-29 AC2); `nil` = the preview is read-only.
    ///   - search: the index an edited pin's new text goes to.
    public init(
        reader: any HistoryReading,
        editor: (any HistoryEditing)? = nil,
        search: (any SearchServing)? = nil,
        settings: SettingsStore,
        clock: any Clock<Duration>
    ) {
        self.reader = reader
        self.editor = editor
        self.search = search
        self.settings = settings
        self.clock = clock
    }

    /// "Show app icons" (F-32 AC2): the metadata shows the source app's icon too.
    public var showsAppIcon: Bool {
        settings.showAppIcons
    }

    /// The auto-open timer is running.
    public var isTimerRunning: Bool {
        timer != nil
    }

    // MARK: Popup lifecycle

    /// The popup opened with `summary` selected: the auto-open timer starts.
    public func popupDidOpen(selecting summary: ClipSummary?) {
        isPopupOpen = true
        setOpen(false)
        select(summary)
    }

    /// The popup closed: the preview closes and nothing runs any more.
    public func popupDidClose() {
        isPopupOpen = false
        timer?.cancel()
        timer = nil
        setOpen(false)
        clearContent()
    }

    /// The store sent new summaries: the selected item's (e.g. it was pinned, or an
    /// edit changed its size) replaces the old one. Nothing else changes.
    public func summaryDidUpdate(_ newSummary: ClipSummary?) {
        guard let newSummary, newSummary.id == summary?.id, newSummary != summary else { return }
        summary = newSummary
        if isOpen, item == newSummary.id {
            metadata = PreviewMetadata(summary: newSummary)
        }
    }

    /// The popup's selection changed (I-09): an open preview shows the new item;
    /// otherwise the auto-open timer starts again.
    public func selectionDidChange(to summary: ClipSummary?) {
        guard isPopupOpen else { return }
        select(summary)
    }

    /// ⌃Space (F-31 AC4).
    public func toggle() {
        if isOpen {
            setOpen(false)
            clearContent()
        } else if summary != nil {
            open()
        }
    }

    private func select(_ newSummary: ClipSummary?) {
        let changed = newSummary?.id != summary?.id
        summary = newSummary
        guard newSummary != nil else {
            timer?.cancel()
            timer = nil
            setOpen(false)
            clearContent()
            return
        }
        if isOpen {
            if changed {
                endEditing()
                loadContent()
            } else if let newSummary {
                metadata = PreviewMetadata(summary: newSummary)
            }
        } else if changed || timer == nil {
            restartTimer()
        }
    }

    // MARK: Auto-open (F-31 AC3, I-09)

    private func restartTimer() {
        timer?.cancel()
        timer = nil
        guard settings.previewAutoOpen, isPopupOpen, summary != nil else { return }
        let delay = Duration.milliseconds(settings.previewDelayMs)
        let clock = clock
        timer = Task { [weak self] in
            do {
                try await clock.sleep(for: delay)
            } catch {
                return
            }
            guard !Task.isCancelled, let self else { return }
            timer = nil
            if isPopupOpen, !isOpen, summary != nil {
                open()
            }
        }
    }

    // MARK: Content

    private func open() {
        timer?.cancel()
        timer = nil
        setOpen(true)
        loadContent()
    }

    private func setOpen(_ open: Bool) {
        guard isOpen != open else { return }
        isOpen = open
        onOpenChange?(open)
    }

    private func clearContent() {
        endEditing()
        loading?.cancel()
        loading = nil
        item = nil
        metadata = nil
        body = nil
        ocrText = nil
    }

    private func loadContent() {
        loading?.cancel()
        guard let summary else { return }
        item = summary.id
        metadata = PreviewMetadata(summary: summary)
        body = nil
        ocrText = nil
        let reader = reader
        let id = summary.id
        loading = Task { [weak self] in
            let built: PreviewBody
            var recognized: String?
            do {
                let content = try await reader.content(for: id)
                built = await Self.body(for: content)
                recognized = content.kind == .image ? content.ocrText.flatMap { $0.isEmpty ? nil : $0 } : nil
            } catch is CancellationError {
                return
            } catch {
                self?.logger
                    .error("preview of item \(id.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
                built = .unavailable
            }
            guard !Task.isCancelled, let self, item == id else { return }
            body = built
            ocrText = recognized
        }
    }

    /// Waits for the content being loaded (tests).
    func waitForContent() async {
        await loading?.value
    }

    // MARK: OCR text (F-18 AC2)

    /// "Copy text": the image's recognised text goes on the pasteboard.
    public func copyOCRText() async {
        guard let ocrText, let item else { return }
        await onCopyText?(ocrText, item)
    }

    // MARK: Editing a pin (F-29 AC2)

    /// Only a pinned or snippet (F-64) plain-text item whose whole text is shown can be edited: rich
    /// text, images, files and colours can't, nor a text cut at 2 MB (EC-01).
    public var canEdit: Bool {
        guard editor != nil, let summary, summary.isPinned || summary.collection == .snippet, summary.kind == .text, item == summary.id,
              case .text(_, truncated: false) = body
        else { return false }
        return true
    }

    /// "Edit": the draft starts as the pin's text.
    public func beginEditing() {
        guard canEdit, !isEditing, case let .text(text, _) = body else { return }
        draft = text
        editError = nil
        isEditing = true
        onEditingChange?(true)
    }

    /// "Cancel": the draft is dropped; the pin is unchanged.
    public func cancelEditing() {
        endEditing()
    }

    /// "Save": replaces the pin's content with the draft (new representation, hash
    /// and search text), then updates the search index. Refused, with
    /// ``editError`` set and the editor kept open, when the draft is blank or another
    /// item already has that text (never merged).
    public func saveEdit() async {
        guard isEditing, !isSaving, let id = item, let editor else { return }
        let text = draft
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            editError = String(localized: "A pin can’t be empty.", comment: "Preview: saving an edited pin with no text is refused (F-29).")
            return
        }
        if case let .text(original, _) = body, original == text {
            endEditing()
            return
        }
        isSaving = true
        defer { isSaving = false }
        do {
            try await editor.replaceText(text, for: id)
        } catch {
            if let duplicate = error as? any DuplicateContentReporting, duplicate.duplicateItem != nil {
                logger.info("edit of item \(id.rawValue, privacy: .public) refused: identical to another item")
                editError = String(
                    localized: "Another item already has this text.",
                    comment: "Preview: an edited pin would be identical to another history item, so it isn't saved (F-29)."
                )
            } else {
                logger.error("edit of item \(id.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
                editError = String(localized: "The change couldn’t be saved.", comment: "Preview: saving an edited pin failed (F-29).")
            }
            return
        }
        await reindex(id)
        guard item == id, isEditing else { return }
        body = Self.cappedText(Data(text.utf8))
        endEditing()
        onContentEdited?()
    }

    /// The edited item's new search document replaces its old one.
    private func reindex(_ id: ItemID) async {
        guard let search else { return }
        do {
            if let document = try await reader.searchDocuments().first(where: { $0.id == id }) {
                await search.upsert(document)
            }
        } catch {
            logger.error("reindexing item \(id.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        }
    }

    private func endEditing() {
        editError = nil
        guard isEditing else { return }
        isEditing = false
        draft = ""
        onEditingChange?(false)
    }
}
