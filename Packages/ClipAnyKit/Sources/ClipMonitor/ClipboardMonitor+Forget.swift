import ClipShared

/// Forget cleared secrets (F-42, EC-08).
///
/// I-10: the pasteboard was "cleared" when its change count advanced, it now has no
/// types at all, and the change wasn't clipAny's own (`clearContents()` for F-45 is
/// a self-write and never gets here). The item removed is the one recorded from the
/// immediately preceding external change: ``ClipboardMonitor/currentItem`` is set
/// when a copy is recorded and cleared by every other change the monitor observes,
/// so a copy, a skipped copy or an own write in between protects older items.
extension ClipboardMonitor {
    /// Called for an external change that left the pasteboard empty. Removes the
    /// current item with the store's scrubbing delete and emits `.forgotten`.
    func forgetClearedItem() async {
        guard let id = currentItem else { return }
        currentItem = nil
        do {
            try await recorder.forget(id)
            logger.info("forgot item \(id.rawValue, privacy: .public): the pasteboard was cleared")
            emit(.forgotten(id))
        } catch {
            logFailure("forget", error)
        }
    }
}
