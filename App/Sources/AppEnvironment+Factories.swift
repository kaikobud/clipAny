import ClipMonitor
import ClipPaster
import ClipSearch
import ClipSettings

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

    /// The Shortcuts actions (F-60) over the UI's history gateway, the popup's
    /// selection and the one clear path, bound through `link` once the environment exists.
    static func makeIntents(link: EnvironmentLink, history: HistoryGateway, index: SearchIndex, settings: SettingsStore) -> IntentsService {
        IntentsService(
            reader: history,
            editor: history,
            search: index,
            settings: settings,
            popupSelection: {
                guard let environment = link.environment, environment.popup.isOpen else { return nil }
                return environment.viewModel.selection
            },
            clear: { scope in await link.environment?.popupCoordinator.performClear(scope) }
        )
    }
}

// MARK: - App Intents access

extension AppEnvironment {
    /// The running app's composition root, for the F-60 App Intents only
    /// (architecture §3.12). The system creates intents itself, so they can't be
    /// handed the environment through an initialiser; this is the one place they
    /// reach it. `AppDelegate` sets it once at launch, after building the
    /// environment, and nothing else sets or reads it. Tests build their own
    /// environments, which never set it, and drive ``intents`` directly.
    weak static var current: AppEnvironment?

    /// The current environment's ``intents``; throws while the app has none (it is
    /// launching or quitting).
    static func intentsService() throws -> IntentsService {
        guard let current else { throw IntentsError.unavailable }
        return current.intents
    }
}
