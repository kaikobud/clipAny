import ClipHotkeys
import ClipMonitor
import ClipPaster
import ClipPopupUI
import ClipSearch
import ClipSettings
import ClipSettingsUI
import ClipShared
import Foundation

// MARK: - Factories

extension AppEnvironment {
    /// Copy and paste (F-21–F-24) through the one pasteboard service.
    static func makePaster(pasteboard: PasteboardService, _ dependencies: AppDependencies) -> Paster {
        Paster(
            pasteboard: pasteboard,
            accessibility: dependencies.accessibility,
            poster: dependencies.keyPoster,
            keyCodes: dependencies.keyCodes,
            clock: dependencies.pasteClock,
            files: dependencies.files
        )
    }

    /// The popup (ADR-0006) over the view model; the status item's frame comes
    /// through `link` once the environment exists.
    static func makePopup(
        viewModel: PopupViewModel,
        settings: SettingsStore,
        link: EnvironmentLink,
        _ productName: String,
        _ dependencies: AppDependencies
    ) -> PopupController {
        let registry = dependencies.hotkeyRegistry
        return PopupController(
            viewModel: viewModel,
            settings: settings,
            screens: dependencies.screens,
            windows: dependencies.frontWindows,
            tracker: PreviousAppTracker(apps: dependencies.appActivation),
            productName: productName,
            statusItemFrame: { link.environment?.statusItem?.anchorFrame },
            bindings: { LocalBindings.current(registry: registry, pinKeys: $0) },
            pasteboardText: dependencies.pasteboardText,
            contrast: DisplayContrast(read: dependencies.increaseContrast),
            signposts: dependencies.signposts
        )
    }

    /// Sleep, wake and quit (EC-13, F-44), calling back into the environment.
    static func makeLifecycle(
        link: EnvironmentLink,
        notificationCenter: NotificationCenter,
        replyToTerminate: @escaping @MainActor (Bool) -> Void
    ) -> LifecycleCoordinator {
        LifecycleCoordinator(
            notificationCenter: notificationCenter,
            willSleep: { link.environment?.systemWillSleep() },
            didWake: { link.environment?.systemDidWake() },
            prepareToQuit: { await link.environment?.prepareToQuit() },
            replyToTerminate: replyToTerminate
        )
    }

    /// Settings (ADR-0009) over the maintenance actions, the history gateway and the updater.
    static func makeSettingsWindow(
        settings: SettingsStore,
        services: SettingsWindowServices,
        _ productName: String,
        _ dependencies: AppDependencies
    ) -> SettingsWindowController {
        let registry = dependencies.hotkeyRegistry
        return SettingsWindowController(
            settings: settings,
            accessibility: dependencies.accessibility,
            conflicts: ShortcutConflictDetector(ownShortcuts: {
                // clipAny's own registrations are not conflicts (Carbon reports them as taken).
                Set(HotkeyName.global.compactMap { registry.shortcut(for: $0) })
            }),
            loginItem: dependencies.loginItem,
            maintenance: services.maintenance,
            history: services.history,
            productName: productName,
            currentShortcut: { registry.shortcut(for: $0) },
            updater: services.updater,
            activate: dependencies.activateApp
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

/// What the Settings window needs from the environment besides settings.
@MainActor
struct SettingsWindowServices {
    let maintenance: SettingsMaintenance
    let history: HistoryGateway
    /// Sparkle (F-55), or the inert stand-in.
    let updater: any UpdateControlling
}
