import ClipShared

/// The "Paste previous item" hotkey (F-10, T-098): unassigned by default, so
/// KeyboardShortcuts registers nothing until the user records one in Settings.
extension PopupCoordinator {
    /// Pastes unpinned item #2 in the current sort order. It becomes item 1 through
    /// the monitor's own-write `touch` (EC-25). A pin is never the previous item, so
    /// with fewer than two unpinned items nothing happens. Without Accessibility
    /// trust the item is copied and the F-22 AC2 sheet appears (NFR-12).
    func pastePrevious() async {
        let previous: ClipSummary?
        do {
            previous = try await history.summary(at: 2, sort: settings.sortOrder)
        } catch {
            logger.error("paste previous: reading item 2 failed: \(String(describing: error), privacy: .public)")
            return
        }
        guard let previous, !previous.isPinned else {
            logger.info("paste previous: fewer than two unpinned items")
            return
        }
        await perform(Self.pastePreviousAction(alwaysPlain: settings.alwaysPastePlain), on: previous.id)
    }

    /// The hotkey always pastes: "Paste automatically" plays no part, and
    /// "Always paste without formatting" applies (F-23 AC3).
    static func pastePreviousAction(alwaysPlain: Bool) -> PasteAction {
        alwaysPlain ? .pastePlain : .paste
    }
}
