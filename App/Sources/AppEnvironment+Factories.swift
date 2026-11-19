import ClipMonitor
import ClipPaster

// MARK: - Factories

extension AppEnvironment {
    /// Copy and paste (F-21–F-24) through the one pasteboard service.
    static func makePaster(pasteboard: PasteboardService, _ dependencies: AppDependencies) -> Paster {
        Paster(
            pasteboard: pasteboard,
            accessibility: dependencies.accessibility,
            poster: dependencies.keyPoster,
            keyCodes: dependencies.keyCodes,
            clock: dependencies.pasteClock
        )
    }

    /// Sleep, wake and quit (EC-13, F-44), calling back into the environment.
    static func makeLifecycle(
        link: EnvironmentLink,
        replyToTerminate: @escaping @MainActor (Bool) -> Void
    ) -> LifecycleCoordinator {
        LifecycleCoordinator(
            willSleep: { link.environment?.systemWillSleep() },
            didWake: { link.environment?.systemDidWake() },
            prepareToQuit: { await link.environment?.prepareToQuit() },
            replyToTerminate: replyToTerminate
        )
    }
}
