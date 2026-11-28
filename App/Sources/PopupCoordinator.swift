import AppKit
import ClipHotkeys
import ClipMenuBar
import ClipPaster
import ClipPopupUI
import ClipSettings
import ClipSettingsUI
import ClipShared
import os

/// The popup's and the status item's actions (architecture §3.12): selection goes
/// through `ActionResolver` to the `Paster`, ⌘, opens Settings, the hotkey and the
/// icon toggle the popup, and every clear request takes the one path in
/// `PopupCoordinator+Clear.swift`.
@MainActor
final class PopupCoordinator: PopupActions, StatusItemActions {
    /// Set once the popup exists (it needs this coordinator first).
    weak var popup: PopupController?
    /// Called when a paste was refused for lack of Accessibility trust (ADR-0014).
    var onNeedsAccessibility: (() -> Void)?
    /// Runs after the history was cleared: resynchronises the search index (F-43).
    var onHistoryCleared: (@MainActor () async -> Void)?
    /// An item was selected and copied or pasted (F-59 notifications).
    var onItemSelected: (@MainActor (ItemID) -> Void)?
    /// The last paste result (diagnostics and tests).
    private(set) var lastOutcome: PasteOutcome?
    /// The save panel and its failure alert (F-68); tests put a fake here.
    var imageSaveUI: any ImageSaveUI = SystemImageSaveUI()

    let settings: SettingsStore
    let history: any HistoryReading & HistoryEditing
    /// History cycling's decisions for the popup hotkey (F-09).
    let cycling: CyclingController
    private let paster: any Pasting
    /// Emptied after a clear with "Clear system clipboard when clearing history" (F-45).
    let pasteboard: any PasteboardWriting
    private let settingsWindow: SettingsWindowController
    private let ignoreNextCopy: @MainActor () -> Void
    private let terminate: @MainActor () -> Void
    /// Asks whether to clear (the `NSAlert` in production); `true` goes ahead.
    let confirm: @MainActor (ClearScope) -> Bool
    let logger = Log.logger(.popup)

    init(
        settings: SettingsStore,
        history: any HistoryReading & HistoryEditing,
        cycling: CyclingController,
        paster: any Pasting,
        pasteboard: any PasteboardWriting,
        settingsWindow: SettingsWindowController,
        ignoreNextCopy: @escaping @MainActor () -> Void,
        terminate: @escaping @MainActor () -> Void = { NSApp.terminate(nil) },
        confirm: @escaping @MainActor (ClearScope) -> Bool = PopupCoordinator.confirmWithAlert
    ) {
        self.settings = settings
        self.history = history
        self.cycling = cycling
        self.paster = paster
        self.pasteboard = pasteboard
        self.settingsWindow = settingsWindow
        self.ignoreNextCopy = ignoreNextCopy
        self.terminate = terminate
        self.confirm = confirm
    }

    // MARK: Hotkeys

    /// F-08 AC1/AC2: the global hotkey opens and closes the popup; while its
    /// modifiers are held it cycles through the history (F-09, `+Cycling`).
    /// F-10: the paste-previous hotkey (`+PastePrevious`).
    func handle(_ event: HotkeyEvent) {
        switch event {
        case .togglePopupDown:
            popupHotkeyPressed()
        case .togglePopupUp:
            // The hold ends on the modifiers' release, not the key's (ADR-0007 §3).
            break
        case .pastePrevious:
            Task { await pastePrevious() }
        }
    }

    // MARK: PopupActions

    /// F-21–F-24 (architecture §8): load the content, close the popup, then copy or paste.
    /// The popup stays open, with a notice, when the item's files are all gone (EC-03).
    func select(_ id: ItemID, gesture: SelectGesture) async {
        let action = ActionResolver.action(for: gesture, autoPaste: settings.autoPaste, alwaysPlain: settings.alwaysPastePlain)
        await perform(action, on: id)
    }

    /// Copies or pastes item `id` (a selection, or history cycling's commit, F-09 AC2).
    func perform(_ action: PasteAction, on id: ItemID) async {
        let content: ClipContent
        do {
            content = try await history.content(for: id)
        } catch {
            logger.error("loading item \(id.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            return
        }
        let outcome = await paster.perform(action, content: content) { popup?.close(reason: .action) }
        lastOutcome = outcome
        switch outcome {
        case .copied, .pasted:
            onItemSelected?(id)
        case .copiedNeedsAccessibility:
            onItemSelected?(id)
            onNeedsAccessibility?()
        case .filesMissing:
            if let popup, popup.isOpen {
                popup.viewModel.show(.filesMissing)
            }
        case .abandoned:
            break
        }
    }

    /// F-33: Settings, focused; the popup closes.
    func openSettings() {
        popup?.close(reason: .openingOwnWindow)
        settingsWindow.show()
    }

    func quit() {
        terminate()
    }

    func showAbout() {
        popup?.close(reason: .openingOwnWindow)
        NSApp.activate()
        AboutPanel.show()
    }

    /// F-18 AC2: the text recognised in image `id` goes on the pasteboard as
    /// clipAny's own write of that item (EC-25: the monitor only touches the image,
    /// it doesn't record the text as a new copy); the popup closes like any copy.
    func copyText(_ text: String, from id: ItemID) async {
        let content = ClipContent(
            id: id,
            kind: .text,
            representations: [Representation(pasteboardItemIndex: 0, type: PasteboardType.plainText, data: Data(text.utf8))]
        )
        popup?.close(reason: .action)
        lastOutcome = await paster.perform(.copy, content: content)
    }

    func closePopup() {
        popup?.close(reason: .escape)
    }

    // MARK: StatusItemActions

    /// F-13: below the icon.
    func statusItemPrimaryClick(anchor: CGRect) {
        popup?.toggle(from: .statusItem(anchor: anchor.isEmpty ? nil : anchor))
    }

    /// F-41 AC1: the monitor and the icon follow the setting.
    func statusItemOptionClick() {
        settings.paused.toggle()
    }

    /// F-41 AC2.
    func statusItemOptionShiftClick() {
        ignoreNextCopy()
    }
}
