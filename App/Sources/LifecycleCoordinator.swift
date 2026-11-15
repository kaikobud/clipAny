import AppKit
import ClipShared
import os

/// System lifecycle events (architecture §3.12, EC-13): sleep pauses polling, wake
/// resumes it with an immediate check and reloads the popup's list (NFR-18).
@MainActor
final class LifecycleCoordinator {
    private let notificationCenter: NotificationCenter
    private let willSleep: @MainActor () -> Void
    private let didWake: @MainActor () -> Void
    private var observers: [any NSObjectProtocol] = []
    private let logger = Log.logger(.app)

    init(
        notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        willSleep: @escaping @MainActor () -> Void,
        didWake: @escaping @MainActor () -> Void
    ) {
        self.notificationCenter = notificationCenter
        self.willSleep = willSleep
        self.didWake = didWake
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
