import AppKit
import ClipShared
import os

/// System lifecycle events (architecture §3.12, EC-13): sleep pauses polling, wake
/// resumes it with an immediate check and reloads the popup's list (NFR-18). Quitting
/// waits for the quit work (clear on quit, F-44; stopping capture; checkpointing)
/// before it lets the app terminate.
@MainActor
final class LifecycleCoordinator {
    private let notificationCenter: NotificationCenter
    private let willSleep: @MainActor () -> Void
    private let didWake: @MainActor () -> Void
    /// The work before the app may exit (`AppEnvironment.prepareToQuit`).
    private let prepareToQuit: @MainActor () async -> Void
    /// Answers `applicationShouldTerminate`'s `.terminateLater`: `NSApp.reply(...)` in
    /// the product, a recorder in tests (no real app quits).
    private let replyToTerminate: @MainActor (Bool) -> Void
    private var observers: [any NSObjectProtocol] = []
    /// The quit work is running (a second quit request waits for it).
    private(set) var isTerminating = false
    private let logger = Log.logger(.app)

    init(
        notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        willSleep: @escaping @MainActor () -> Void,
        didWake: @escaping @MainActor () -> Void,
        prepareToQuit: @escaping @MainActor () async -> Void = {},
        replyToTerminate: @escaping @MainActor (Bool) -> Void = { NSApp.reply(toApplicationShouldTerminate: $0) }
    ) {
        self.notificationCenter = notificationCenter
        self.willSleep = willSleep
        self.didWake = didWake
        self.prepareToQuit = prepareToQuit
        self.replyToTerminate = replyToTerminate
    }

    /// `applicationShouldTerminate`: runs the quit work, then replies, so the app
    /// exits only after the store has finished (F-44, ADR-0001).
    func shouldTerminate() -> NSApplication.TerminateReply {
        guard !isTerminating else { return .terminateLater }
        isTerminating = true
        logger.info("quitting: finishing the history first")
        Task { [prepareToQuit, replyToTerminate] in
            await prepareToQuit()
            replyToTerminate(true)
        }
        return .terminateLater
    }

    func start() {
        guard observers.isEmpty else { return }
        observers
            .append(notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.systemWillSleep() }
            })
        observers
            .append(notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.systemDidWake() }
            })
    }

    func stop() {
        for observer in observers {
            notificationCenter.removeObserver(observer)
        }
        observers = []
    }

    func systemWillSleep() {
        logger.info("system will sleep: polling paused")
        willSleep()
    }

    func systemDidWake() {
        logger.info("system did wake: polling resumed")
        didWake()
    }
}
