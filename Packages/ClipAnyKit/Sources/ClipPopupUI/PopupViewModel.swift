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
    public private(set) var selection: ItemID?
    public private(set) var isPreviewOpen = false
    /// The rows that fit in the list; the view updates it. One page for Page Up/Down (F-19 AC3).
    public var visibleRowCount = 10

    /// The search text. Every change runs a new search (F-14).
    public var query = "" {
        didSet {
            if query != oldValue {
                queryDidChange()
            }
        }
    }

    /// A non-empty query that matches nothing.
    public var noResults: Bool {
        !query.isEmpty && rows.isEmpty
    }

    /// The search field's editor holds uncommitted IME text (EC-21). The query
    /// doesn't change until the text is committed.
    public var isComposing = false

    /// F-17 AC3: "Always", or with "During search" once there is a query or IME
    /// composition, so the first key typed shows the field with that key in it.
    public var showsSearchField: Bool {
        settings.searchFieldVisibility == .always || !query.isEmpty || isComposing
    }

    /// Chooses the key of a newly pinned item from the keys in use (I-07); `nil` = None.
    public typealias PinKeyChooser = @Sendable (Set<PinKey>) -> PinKey?

    @ObservationIgnored private let reader: any HistoryReading
    @ObservationIgnored private let editor: any HistoryEditing
    @ObservationIgnored let search: any SearchServing
    @ObservationIgnored let settings: SettingsStore
    @ObservationIgnored private weak var actions: (any PopupActions)?
    /// For the preview auto-open timer (T-059).
    @ObservationIgnored let clock: any Clock<Duration>
    @ObservationIgnored private let chooseKey: PinKeyChooser
    @ObservationIgnored private var summaries: [ClipSummary] = []
    /// The current query's hits; `nil` while the query is empty.
    @ObservationIgnored var hits: [ItemID: SearchHit]?
    @ObservationIgnored private var observation: Task<Void, Never>?
    @ObservationIgnored var pendingSearch: Task<Void, Never>?
    /// Bumped by `start()` and `stop()`; a settings observation from an older
    /// generation stops re-registering.
    @ObservationIgnored var settingsGeneration = 0
    @ObservationIgnored private let logger = Log.logger(.popup)

    public init(
        reader: any HistoryReading,
        editor: any HistoryEditing,
        search: any SearchServing,
        settings: SettingsStore,
        actions: any PopupActions,
        clock: any Clock<Duration>,
        pinKeyChooser: @escaping PinKeyChooser = PopupViewModel.randomUnusedKey
    ) {
        self.reader = reader
        self.editor = editor
        self.search = search
        self.settings = settings
        self.actions = actions
        self.clock = clock
        chooseKey = pinKeyChooser
    }

    /// A random allowed key that no pin uses yet (I-07).
    public nonisolated static func randomUnusedKey(_ used: Set<PinKey>) -> PinKey? {
        PinKey.allowed.filter { !used.contains($0) }.randomElement()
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

    /// Follows the summaries in the current sort order (F-36), replacing any
    /// previous subscription.
    private func subscribe() {
        observation?.cancel()
        let stream = reader.summaryChanges(sort: settings.sortOrder)
        observation = Task { [weak self] in
            do {
                for try await summaries in stream {
                    self?.apply(summaries)
                }
            } catch is CancellationError {
                return
            } catch {
                self?.logger.error("summary observation failed: \(String(describing: error), privacy: .public)")
            }
        }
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

    /// The popup is about to show: empty query, first row selected, no preview (§8).
    public func willOpen() {
        start()
        isPreviewOpen = false
        if query.isEmpty {
            rebuild(selecting: .first)
        } else {
            query = ""
        }
    }

    public func didClose() {
        pendingSearch?.cancel()
        isPreviewOpen = false
        isComposing = false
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
    public func handleImmediately(_ command: PopupCommand) -> Bool {
        handleNavigation(command) || handleLocal(command)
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
        case .togglePreview: isPreviewOpen = selection != nil && !isPreviewOpen
        case .openSettings: actions?.openSettings()
        case .escape: escape()
        case .deleteWordBackward: query = Self.deletingWordBackward(query)
        case .deleteCharBackward: query = String(query.dropLast())
        case .clearQuery: query = ""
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
        case let .clear(scope): await clear(scope)
        default: break
        }
    }

    /// The footer's and menus' commands (F-33, F-53).
    public func openSettings() {
        actions?.openSettings()
    }

    public func showAbout() {
        actions?.showAbout()
    }

    public func quit() {
        actions?.quit()
    }

    /// A footer control (F-43, F-33, F-53): the same paths as the keyboard shortcuts.
    public func perform(_ action: PopupFooterAction) async {
        switch action {
        case .clear: await handle(.clear(.unpinned))
        case .clearAll: await handle(.clear(.all))
        case .openSettings: openSettings()
        case .showAbout: showAbout()
        case .quit: quit()
        }
    }

    /// The keys of the current pins, for `LocalBindings` (F-28).
    public var pinKeys: Set<PinKey> {
        Set(summaries.filter(\.isPinned).compactMap(\.pinKey))
    }

    /// Selects a row directly (a click).
    public func select(_ id: ItemID) {
        if rows.contains(where: { $0.id == id }) {
            selection = id
        }
    }

    private func selectCurrent(_ gesture: SelectGesture) async {
        guard let selection else { return }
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

    /// F-26: pin with a free key (I-07), or unpin.
    private func togglePinSelected() async {
        guard let id = selection, let summary = summaries.first(where: { $0.id == id }) else { return }
        do {
            if summary.isPinned {
                try await editor.setPinned(false, for: id, key: nil)
            } else {
                let used = Set(summaries.compactMap(\.pinKey))
                try await editor.setPinned(true, for: id, key: chooseKey(used))
            }
        } catch {
            logger.error("pin toggle of item \(id.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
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

    /// ⌃W (F-17 AC1): trailing whitespace, then the word before it.
    static func deletingWordBackward(_ text: String) -> String {
        var result = Substring(text)
        while let last = result.last, last.isWhitespace {
            result.removeLast()
        }
        while let last = result.last, !last.isWhitespace {
            result.removeLast()
        }
        return String(result)
    }
}

// MARK: - Updates

extension PopupViewModel {
    /// F-27: a new pin placement in Settings regroups the rows at once, also while
    /// the popup is open; the selection stays on the same item.
    private func observePinPlacement(generation: Int) {
        _ = withObservationTracking {
            settings.pinPlacement
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, settingsGeneration == generation else { return }
                observePinPlacement(generation: generation)
                rebuild(selecting: .keep)
            }
        }
    }

    /// A new summary list from the store (EC-30). A running query is searched again.
    private func apply(_ newSummaries: [ClipSummary]) {
        summaries = newSummaries
        rebuild(selecting: .keep)
        if !query.isEmpty {
            runSearch(selecting: .keep)
        }
    }

    enum SelectionPolicy {
        /// The first row (open, typing, clearing the query).
        case first
        /// The same item if it is still listed, else the row at the same index (EC-30).
        case keep
        /// The row at this index, clamped (after a delete).
        case index(Int)
    }

    func rebuild(selecting policy: SelectionPolicy) {
        let previousIndex = selection.flatMap { id in rows.firstIndex { $0.id == id } }
        rows = RowModel.rows(from: summaries, hits: hits, placement: settings.pinPlacement, rankByScore: ranksByScore)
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
