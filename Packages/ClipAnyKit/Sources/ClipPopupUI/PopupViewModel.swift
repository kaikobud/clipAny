import ClipHotkeys
import ClipSearch
import ClipSettings
import ClipShared
import Observation
import os

/// The popup's state and command handling (architecture §3.9, §8).
///
/// - Keeps a live copy of the summaries (`HistoryReading.summaryChanges`), so the
///   popup opens without a database read (NFR-01).
/// - The query goes to `SearchServing`; each change cancels the previous search.
/// - Selection is tracked by `ItemID`, so live updates keep it on the same item
///   (EC-30). Opening, typing and clearing the query select the first row (F-14, F-19).
/// - Commands go to `HistoryEditing` (delete, pin) or `PopupActions` (select,
///   clear, Settings, close). It never touches persistence directly.
@MainActor
@Observable
public final class PopupViewModel {
    public private(set) var rows: [RowModel] = []
    public private(set) var selection: ItemID? {
        didSet {
            if selection != oldValue {
                preview.selectionDidChange(to: selectedSummary)
            }
        }
    }

    /// The preview panel's state (F-31): ⌃Space and the auto-open timer.
    @ObservationIgnored public let preview: PreviewModel
    /// The rows' "missing" badges (EC-03).
    @ObservationIgnored public let missingFiles: MissingFilesModel
    /// See ``show(_:)``.
    public internal(set) var notice: PopupNotice?
    /// Shown when the popup opens next.
    @ObservationIgnored var pendingNotice: PopupNotice?
    @ObservationIgnored private(set) var isPopupOpen = false
    /// A notice was shown (the popup has VoiceOver speak it).
    @ObservationIgnored var onNotice: (@MainActor (PopupNotice) -> Void)?

    public var isPreviewOpen: Bool {
        preview.isOpen
    }

    /// The rows that fit in the list; the view updates it. One page for Page Up/Down (F-19 AC3).
    public var visibleRowCount = 10
    /// ⌘0: the list shows the snippets alone (F-64 AC2); each opening starts with the history.
    public internal(set) var showsSnippets = false

    /// The search text. Every change runs a new search (F-14).
    public var query = "" {
        didSet {
            if query != oldValue {
                notice = nil
                queryDidChange()
            }
        }
    }

    /// The first summaries have arrived from the store (NFR-19).
    private(set) var hasLoadedHistory = false
    /// Following the summaries failed; it is being tried again (``subscribe()``).
    var observationFailed = false
    /// The shown query waits for the search index to be built.
    var queryAwaitsIndex = false
    /// Whether ``search`` can answer; `false` only between ``searchIndexWillBuild()``
    /// and ``searchIndexDidBuild()``.
    @ObservationIgnored var isSearchIndexBuilt = true

    /// The search field's editor holds uncommitted IME text (EC-21). The query
    /// doesn't change until the text is committed.
    public var isComposing = false

    /// F-17 AC3: "Always", or with "During search" once there is a query or IME
    /// composition, so the first key typed shows the field with that key in it.
    public var showsSearchField: Bool {
        settings.searchFieldVisibility == .always || !query.isEmpty || isComposing
    }

    @ObservationIgnored let reader: any HistoryReading
    @ObservationIgnored let editor: any HistoryEditing
    @ObservationIgnored let search: any SearchServing
    @ObservationIgnored let settings: SettingsStore
    @ObservationIgnored weak var actions: (any PopupActions)?
    /// Paces the preview's auto-open timer (F-31 AC3).
    @ObservationIgnored let clock: any Clock<Duration>
    @ObservationIgnored private(set) var summaries: [ClipSummary] = []
    /// The current query's hits; `nil` while the query is empty.
    @ObservationIgnored var hits: [ItemID: SearchHit]?
    @ObservationIgnored var observation: Task<Void, Never>?
    @ObservationIgnored var pendingSearch: Task<Void, Never>?
    /// Bumped by `start()` and `stop()`; a settings observation from an older
    /// generation stops re-registering.
    @ObservationIgnored var settingsGeneration = 0
    @ObservationIgnored let logger = Log.logger(.popup)
    /// The `searchKeystroke` interval (NFR-02, architecture §6).
    @ObservationIgnored let signposts: PerfSignposter
    /// Called once, right after the first summaries from the store are in ``rows``
    /// (NFR-19: the DEBUG open-on-launch measurement opens the popup then).
    @ObservationIgnored public var onFirstSummaries: (@MainActor () -> Void)?

    public init(
        reader: any HistoryReading,
        editor: any HistoryEditing,
        search: any SearchServing,
        settings: SettingsStore,
        actions: any PopupActions,
        clock: any Clock<Duration>,
        signposts: PerfSignposter = PerfSignposter(),
        files: FileAvailability = FileAvailability()
    ) {
        self.signposts = signposts
        missingFiles = MissingFilesModel(reader: reader, files: files)
        self.reader = reader
        self.editor = editor
        self.search = search
        self.settings = settings
        self.actions = actions
        self.clock = clock
        preview = PreviewModel(reader: reader, editor: editor, search: search, settings: settings, clock: clock)
        preview.onContentEdited = { [weak self] in
            self?.previewDidEditContent()
        }
        preview.onCopyText = { [weak self] text, id in
            await self?.actions?.copyText(text, from: id)
        }
    }

    // MARK: Lifecycle

    /// Starts following the store's summaries. Idempotent; stays live while the
    /// popup is closed so it opens instantly.
    public func start() {
        guard observation == nil else { return }
        settingsGeneration &+= 1
        observeSearchMode(generation: settingsGeneration)
        observeSortOrder(generation: settingsGeneration)
        observePinPlacement(generation: settingsGeneration)
        subscribe()
    }

    /// F-36: a new sort order in Settings re-subscribes, so the list (and a shown
    /// search's rows) reorder live; the selection stays on the same item (EC-30).
    private func observeSortOrder(generation: Int) {
        _ = withObservationTracking {
            settings.sortOrder
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, settingsGeneration == generation, observation != nil else { return }
                observeSortOrder(generation: generation)
                subscribe()
            }
        }
    }

    public func stop() {
        settingsGeneration &+= 1
        observation?.cancel()
        observation = nil
        pendingSearch?.cancel()
        pendingSearch = nil
    }

    /// The popup is about to show: empty query, first row selected, no preview; the
    /// preview's auto-open timer starts (§8, I-09).
    public func willOpen() {
        start()
        if observationFailed {
            subscribe()
        }
        showsSnippets = false
        if query.isEmpty {
            rebuild(selecting: .first)
        } else {
            query = ""
        }
        preview.popupDidOpen(selecting: selectedSummary)
        missingFiles.popupDidOpen()
        isPopupOpen = true
        notice = pendingNotice
        pendingNotice = nil
    }

    public func didClose() {
        isPopupOpen = false
        pendingSearch?.cancel()
        preview.popupDidClose()
        missingFiles.popupDidClose()
        notice = nil
        isComposing = false
    }

    /// The selected row's summary.
    var selectedSummary: ClipSummary? {
        selection.flatMap { id in summaries.first { $0.id == id } }
    }

    // MARK: Commands

    public func handle(_ command: PopupCommand) async {
        if handleImmediately(command) {
            return
        }
        await handleAction(command)
    }

    /// Runs `command` now if it needs no awaiting (navigation, Esc, ⌘,, field edits)
    /// and returns `true`; `false` for commands that ``handle(_:)`` must run. The panel
    /// calls this inside the key event, so e.g. Settings opens while macOS still sees
    /// the user's key press (cooperative activation, F-33).
    ///
    /// While the history is loading, a command that acts on it is taken here and does
    /// nothing (NFR-19): it must not run later on a row the user never saw.
    public func handleImmediately(_ command: PopupCommand) -> Bool {
        notice = nil
        if isLoading, Self.actsOnHistory(command) {
            return true
        }
        return handleNavigation(command) || handleLocal(command)
    }

    /// F-19: the arrows wrap around; Page Up/Down move one visible page and stop at the ends.
    private func handleNavigation(_ command: PopupCommand) -> Bool {
        switch command {
        case .moveDown: move(by: 1, wrapping: true)
        case .moveUp: move(by: -1, wrapping: true)
        case .pageDown: move(by: max(visibleRowCount, 1), wrapping: false)
        case .pageUp: move(by: -max(visibleRowCount, 1), wrapping: false)
        default: return false
        }
        return true
    }

    /// Commands handled without awaiting anything.
    private func handleLocal(_ command: PopupCommand) -> Bool {
        switch command {
        case .togglePreview: preview.toggle()
        case .openSettings: actions?.openSettings()
        case .escape: escape()
        case .deleteWordBackward: query = Self.deletingWordBackward(query)
        case .deleteCharBackward: query = String(query.dropLast())
        case .clearQuery: query = ""
        case .toggleSnippets: toggleSnippets()
        default: return false
        }
        return true
    }

    private func handleAction(_ command: PopupCommand) async {
        switch command {
        case let .select(gesture): await selectCurrent(gesture)
        case let .quickSelect(number, gesture): await quickSelect(number, gesture)
        case let .pin(key): await selectPin(key)
        case .deleteSelected: await deleteSelected()
        case .togglePinSelected: await togglePinSelected()
        case .toggleProtectSelected: await toggleProtectSelected()
        case let .clear(scope): await clear(scope)
        default: break
        }
    }

    /// Selects a row directly (a click).
    public func select(_ id: ItemID) {
        if rows.contains(where: { $0.id == id }) {
            selection = id
        }
    }

    /// ↩ (F-21–F-23); with no row, a non-blank query becomes a new item (F-58).
    private func selectCurrent(_ gesture: SelectGesture) async {
        guard let selection else {
            await createItemFromQuery(gesture)
            return
        }
        await actions?.select(selection, gesture: gesture)
    }

    /// F-20: row n of the list; nothing when there is no row n (AC3).
    private func quickSelect(_ number: Int, _ gesture: SelectGesture) async {
        guard rows.indices.contains(number - 1) else { return }
        await actions?.select(rows[number - 1].id, gesture: gesture)
    }

    /// F-28: the pin with that key, even when the query hides it; copied or pasted per F-24.
    private func selectPin(_ key: PinKey) async {
        guard let pin = summaries.first(where: { $0.isPinned && $0.pinKey == key }) else { return }
        await actions?.select(pin.id, gesture: .primary)
    }

    /// F-25 AC1: removed at once and the next row selected; the store scrubs it.
    private func deleteSelected() async {
        guard let id = selection, let index = rows.firstIndex(where: { $0.id == id }) else { return }
        summaries.removeAll { $0.id == id }
        rebuild(selecting: .index(index))
        do {
            try await editor.delete([id])
        } catch {
            logger.error("delete of item \(id.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// F-26: pin, with a free key the store chooses (F-28, I-07), or unpin.
    private func togglePinSelected() async {
        guard let id = selection, let summary = summaries.first(where: { $0.id == id && $0.collection == .history }) else { return }
        do {
            if summary.isPinned {
                try await editor.setPinned(false, for: id, key: nil)
            } else {
                try await editor.pin(id)
            }
        } catch {
            logger.error("pin toggle of item \(id.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// F-67: the item stays where it is, with or without its lock.
    private func toggleProtectSelected() async {
        guard let id = selection, let summary = summaries.first(where: { $0.id == id && $0.collection == .history }) else { return }
        do {
            try await editor.setProtected(!summary.isProtected, for: id)
        } catch {
            logger.error("protecting item \(id.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// F-43: the app's one clear path (confirmation, clear, search resync, close).
    private func clear(_ scope: ClearScope) async {
        await actions?.clearHistory(scope)
    }

    /// I-04 / F-34 AC2: the first Esc clears a non-empty query, the next closes.
    private func escape() {
        if query.isEmpty {
            actions?.closePopup()
        } else {
            query = ""
        }
    }

    private func move(by offset: Int, wrapping: Bool) {
        guard !rows.isEmpty else { return }
        guard let id = selection, let index = rows.firstIndex(where: { $0.id == id }) else {
            selection = offset > 0 ? rows.first?.id : rows.last?.id
            return
        }
        let target = index + offset
        let count = rows.count
        let next = wrapping ? ((target % count) + count) % count : min(max(target, 0), count - 1)
        selection = rows[next].id
    }
}

// MARK: - Updates

extension PopupViewModel {
    /// A new summary list from the store (EC-30). A running query is searched again.
    func apply(_ newSummaries: [ClipSummary]) {
        summaries = newSummaries
        missingFiles.prune(keeping: Set(newSummaries.lazy.filter { $0.kind == .file }.map(\.id)))
        hasLoadedHistory = true
        observationFailed = false
        rebuild(selecting: .keep)
        preview.summaryDidUpdate(selectedSummary)
        if !query.isEmpty {
            runSearch(selecting: .keep)
        }
        if let firstSummaries = onFirstSummaries {
            onFirstSummaries = nil
            firstSummaries()
        }
    }

    func rebuild(selecting policy: SelectionPolicy) {
        let previousIndex = selection.flatMap { id in rows.firstIndex { $0.id == id } }
        rows = RowModel.rows(from: shownSummaries, hits: hits, placement: settings.pinPlacement, rankByScore: ranksByScore)
        guard !rows.isEmpty else {
            selection = nil
            return
        }
        switch policy {
        case .first:
            selection = rows[0].id
        case .keep:
            if let selection, rows.contains(where: { $0.id == selection }) {
                return
            }
            selection = rows[min(previousIndex ?? 0, rows.count - 1)].id
        case let .index(index):
            selection = rows[min(max(index, 0), rows.count - 1)].id
        }
    }
}

public extension PopupViewModel {
    /// The keys of the current pins, for `LocalBindings` (F-28).
    var pinKeys: Set<PinKey> {
        Set(summaries.filter(\.isPinned).compactMap(\.pinKey))
    }
}
