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
/// icon toggle the popup.
@MainActor
final class PopupCoordinator: PopupActions, StatusItemActions {
    /// Set once the popup exists (it needs this coordinator first).
    weak var popup: PopupController?
    /// Called when a paste was refused for lack of Accessibility trust (ADR-0014).
    var onNeedsAccessibility: (() -> Void)?
    /// The last paste result (diagnostics and tests).
    private(set) var lastOutcome: PasteOutcome?

    private let settings: SettingsStore
    private let history: any HistoryReading
    private let paster: any Pasting
    private let settingsWindow: SettingsWindowController
    private let ignoreNextCopy: @MainActor () -> Void
    private let terminate: @MainActor () -> Void
    private let confirm: @MainActor (ClearScope) -> Bool
    private let logger = Log.logger(.popup)

    init(
        settings: SettingsStore,
        history: any HistoryReading,
        paster: any Pasting,
        settingsWindow: SettingsWindowController,
        ignoreNextCopy: @escaping @MainActor () -> Void,
        terminate: @escaping @MainActor () -> Void = { NSApp.terminate(nil) },
        confirm: @escaping @MainActor (ClearScope) -> Bool = PopupCoordinator.confirmWithAlert
    ) {
        self.settings = settings
        self.history = history
        self.paster = paster
        self.settingsWindow = settingsWindow
        self.ignoreNextCopy = ignoreNextCopy
        self.terminate = terminate
        self.confirm = confirm
    }

    // MARK: Hotkeys

    /// F-08 AC1/AC2: the global hotkey opens and closes the popup.
    func handle(_ event: HotkeyEvent) {
        switch event {
        case .togglePopupDown:
            popup?.toggle(from: .hotkey)
        case .togglePopupUp, .pastePrevious:
            // History cycling (T-054) and paste-previous (T-098) use these.
            break
        }
    }

    // MARK: PopupActions

    /// F-21–F-24 (architecture §8): load the content, close the popup, then copy or paste.
    func select(_ id: ItemID, gesture: SelectGesture) async {
        let action = ActionResolver.action(for: gesture, autoPaste: settings.autoPaste, alwaysPlain: settings.alwaysPastePlain)
        let content: ClipContent
        do {
            content = try await history.content(for: id)
        } catch {
            logger.error("loading item \(id.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            return
        }
        popup?.close(reason: .action)
        let outcome = await paster.perform(action, content: content)
        lastOutcome = outcome
        if outcome == .copiedNeedsAccessibility {
            onNeedsAccessibility?()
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
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    /// F-43 AC3: asks only when "Confirm before clearing" is on. (T-040 completes the
    /// clear flows.)
    func confirmClear(_ scope: ClearScope) async -> Bool {
        guard settings.confirmBeforeClearing else { return true }
        return confirm(scope)
    }

    func copyText(_: String) async {
        // TODO(T-061): the preview's OCR "Copy text" puts the recognised text on the pasteboard.
    }

    func saveImage(_: ItemID) async {
        // TODO(T-100): save an image item to a PNG file.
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

    // MARK: Alerts

    static func confirmWithAlert(_ scope: ClearScope) -> Bool {
        let alert = NSAlert()
        switch scope {
        case .unpinned:
            alert.messageText = String(localized: "Clear the history?", comment: "Confirmation title: clear unpinned items (F-43).")
            alert.informativeText = String(localized: "Pinned items are kept.", comment: "Confirmation detail: clear unpinned items.")
        case .all:
            alert.messageText = String(localized: "Clear the whole history?", comment: "Confirmation title: clear everything (F-43).")
            alert.informativeText = String(localized: "Pinned items are removed too.", comment: "Confirmation detail: clear everything.")
        }
        alert.addButton(withTitle: String(localized: "Clear", comment: "Popup footer button: clears the unpinned history."))
        alert.addButton(withTitle: String(localized: "Cancel", comment: "Alert button."))
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }
}
