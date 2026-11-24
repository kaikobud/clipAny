import AppKit
import ClipShared

/// The clear flows (F-43, F-30, F-44, F-45; architecture §3.12). The popup's chords
/// (⌥⌘⌫, ⇧⌥⌘⌫), its footer and the status menu end in ``clearHistory(_:)``; "Clear
/// history on quit" uses the same ``performClear(_:)`` without asking.
extension PopupCoordinator {
    /// 1. Asks first, only when "Confirm before clearing" is on (F-43 AC3); a declined
    ///    confirmation changes nothing.
    /// 2. ``performClear(_:)``.
    /// 3. Closes the popup (F-43 AC4).
    func clearHistory(_ scope: ClearScope) async {
        if settings.confirmBeforeClearing, !confirm(scope) {
            logger.info("clear (\(String(describing: scope), privacy: .public)) declined")
            return
        }
        await performClear(scope)
        popup?.close(reason: .action)
    }

    /// The one clearing path (also on quit, F-44):
    /// 1. Clears through the store's scrubbing path: `.unpinned` keeps the pins
    ///    (F-30 AC1), `.all` removes them too (F-43 AC2).
    /// 2. With "Clear system clipboard when clearing history" on, empties the
    ///    pasteboard (F-45). That is clipAny's own write, so the monitor doesn't take
    ///    it for a cleared secret (F-42).
    /// 3. Resynchronises the search index, so no cleared text stays searchable.
    func performClear(_ scope: ClearScope) async {
        do {
            let removed = try await history.clear(scope)
            logger.info("cleared \(removed, privacy: .public) items (\(String(describing: scope), privacy: .public))")
        } catch {
            logger.error("clear failed: \(String(describing: error), privacy: .public)")
        }
        if settings.clearSystemClipboardOnClear {
            _ = await pasteboard.clearContents()
            logger.info("system clipboard cleared")
        }
        await onHistoryCleared?()
    }

    /// The confirmation alert (F-43 AC1, AC2). `true` when the user chose to clear.
    static func confirmWithAlert(_ scope: ClearScope) -> Bool {
        let alert = NSAlert()
        switch scope {
        case .unpinned:
            alert.messageText = String(localized: "Clear the history?", comment: "Confirmation title: clear unpinned items (F-43).")
            alert.informativeText = String(
                localized: "Pinned and protected items are kept.",
                comment: "Confirmation detail: clear unpinned items."
            )
            alert.addButton(withTitle: String(localized: "Clear", comment: "Popup footer button: clears the unpinned history."))
        case .all:
            alert.messageText = String(localized: "Clear the whole history?", comment: "Confirmation title: clear everything (F-43).")
            alert.informativeText = String(
                localized: "Pinned and protected items are removed too.",
                comment: "Confirmation detail: clear everything."
            )
            alert.addButton(withTitle: String(
                localized: "Clear All",
                comment: "Popup footer menu item: clears the whole history, pins included."
            ))
        }
        alert.addButton(withTitle: String(localized: "Cancel", comment: "Alert button."))
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }
}
