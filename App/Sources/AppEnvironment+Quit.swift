import ClipShared

// MARK: - Quit (F-44, ADR-0001)

extension AppEnvironment {
    /// Before the app exits: with "Clear history on quit" on (F-44), the unpinned
    /// items are cleared through the Clear command's scrubbing path (once the store
    /// is open); then ``shutdown()``.
    func prepareToQuit() async {
        if settings.clearOnQuit {
            await startupTask?.value
            if history.isAttached {
                await popupCoordinator.performClear(.unpinned)
                reach(.clearedOnQuit)
            }
        }
        print("S-1 lint check: SwiftLint --strict must reject this line")
        await shutdown()
    }
}
