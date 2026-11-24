import ClipHistory
import ClipShared

// MARK: - Expiry (F-63)

extension AppEnvironment {
    /// Removes what has expired, before the list and the search index are read, then
    /// keeps doing so hourly and when an item's own time to live ends.
    func startExpiry(of store: HistoryStore) async {
        let settings = settings
        let capture = capture
        let sweeper = ExpirySweeper(
            store: store,
            clock: dependencies.expiryClock,
            now: dependencies.now,
            maximumAge: { @MainActor in settings.expiryEnabled ? Double(settings.expiryDays) * 86400 : nil },
            didRemove: { ids in await capture.itemsExpired(ids) }
        )
        expirySweeper = sweeper
        await sweeper.start()
        let changes = history.expiryChanges
        expiryTask = Task {
            for await _ in changes {
                await sweeper.reschedule()
            }
        }
    }

    func stopExpiry() async {
        expiryTask?.cancel()
        expiryTask = nil
        await expirySweeper?.stop()
    }
}
