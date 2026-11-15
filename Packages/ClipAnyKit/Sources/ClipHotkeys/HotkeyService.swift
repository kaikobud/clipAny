import ClipShared
import Foundation
import KeyboardShortcuts
import os

/// The shortcut storage and Carbon registration behind `HotkeyService`.
/// `KeyboardShortcutsRegistry` is the real one; tests use a fake, so they never
/// register a global hotkey or write KeyboardShortcuts' keys to the standard defaults.
@MainActor
public protocol HotkeyRegistry: AnyObject {
    func shortcut(for name: HotkeyName) -> KeyboardShortcuts.Shortcut?
    /// Stores the shortcut (`nil` = none). Like KeyboardShortcuts, this registers it.
    func setShortcut(_ shortcut: KeyboardShortcuts.Shortcut?, for name: HotkeyName)
    func onKeyDown(for name: HotkeyName, action: @escaping @MainActor () -> Void)
    func onKeyUp(for name: HotkeyName, action: @escaping @MainActor () -> Void)
    func removeHandlers(for name: HotkeyName)
    /// Removes the Carbon registration of the names' current shortcuts, keeping them stored.
    func unregister(_ names: [HotkeyName])
    /// Calls `handler` after any shortcut changes (e.g. in the Settings recorder).
    func observeChanges(_ handler: @escaping @MainActor (HotkeyName) -> Void)
}

/// The global hotkey service (ADR-0007 §1, F-08, F-10).
///
/// `start()` attaches handlers to the global names only and bridges them into
/// ``events``. Local names are kept unregistered, also after the recorder changes
/// one (KeyboardShortcuts registers every shortcut it stores).
@MainActor
public protocol HotkeyServicing: AnyObject {
    var events: AsyncStream<HotkeyEvent> { get }
    func start()
    func stop()
}

@MainActor
public final class HotkeyService: HotkeyServicing {
    public let events: AsyncStream<HotkeyEvent>
    public private(set) var isRunning = false

    private let continuation: AsyncStream<HotkeyEvent>.Continuation
    private let registry: any HotkeyRegistry
    private var isObservingChanges = false
    private let logger = Log.logger(.hotkeys)

    public init(registry: any HotkeyRegistry = KeyboardShortcutsRegistry()) {
        self.registry = registry
        (events, continuation) = AsyncStream.makeStream(bufferingPolicy: .unbounded)
    }

    deinit {
        continuation.finish()
    }

    public func start() {
        guard !isRunning else { return }
        isRunning = true
        registry.onKeyDown(for: .togglePopup) { [weak self] in self?.emit(.togglePopupDown) }
        registry.onKeyUp(for: .togglePopup) { [weak self] in self?.emit(.togglePopupUp) }
        registry.onKeyDown(for: .pastePrevious) { [weak self] in self?.emit(.pastePrevious) }
        registry.unregister(HotkeyName.local)
        if !isObservingChanges {
            isObservingChanges = true
            registry.observeChanges { [weak self] name in self?.shortcutDidChange(name) }
        }
        logger.info("global hotkeys started")
    }

    public func stop() {
        guard isRunning else { return }
        isRunning = false
        for name in HotkeyName.global {
            registry.removeHandlers(for: name)
        }
        logger.info("global hotkeys stopped")
    }

    /// The shortcut currently stored for `name`.
    public func shortcut(for name: HotkeyName) -> KeyboardShortcuts.Shortcut? {
        registry.shortcut(for: name)
    }

    /// Rebinds `name` (F-08 AC3). The old shortcut stops working at once.
    public func setShortcut(_ shortcut: KeyboardShortcuts.Shortcut?, for name: HotkeyName) {
        registry.setShortcut(shortcut, for: name)
        shortcutDidChange(name)
    }

    private func shortcutDidChange(_ name: HotkeyName) {
        if !name.isGlobal {
            registry.unregister([name])
        }
    }

    private func emit(_ event: HotkeyEvent) {
        continuation.yield(event)
    }
}

/// `HotkeyRegistry` over KeyboardShortcuts (Carbon `RegisterEventHotKey`: no
/// Accessibility or Input Monitoring permission, works in full-screen apps and
/// under Secure Input; ADR-0007, NFR-12).
@MainActor
public final class KeyboardShortcutsRegistry: HotkeyRegistry {
    /// KeyboardShortcuts posts this after every stored change (its `userInfo["name"]`
    /// is the `KeyboardShortcuts.Name`).
    static let changeNotification = Notification.Name("KeyboardShortcuts_shortcutByNameDidChange")

    private var observers: [NSObjectProtocol] = []

    public init() {}

    public func shortcut(for name: HotkeyName) -> KeyboardShortcuts.Shortcut? {
        KeyboardShortcuts.getShortcut(for: name.keyboardShortcutsName)
    }

    public func setShortcut(_ shortcut: KeyboardShortcuts.Shortcut?, for name: HotkeyName) {
        KeyboardShortcuts.setShortcut(shortcut, for: name.keyboardShortcutsName)
    }

    /// KeyboardShortcuts calls handlers on the main thread (Carbon event dispatcher).
    public func onKeyDown(for name: HotkeyName, action: @escaping @MainActor () -> Void) {
        KeyboardShortcuts.onKeyDown(for: name.keyboardShortcutsName) {
            MainActor.assumeIsolated { action() }
        }
    }

    public func onKeyUp(for name: HotkeyName, action: @escaping @MainActor () -> Void) {
        KeyboardShortcuts.onKeyUp(for: name.keyboardShortcutsName) {
            MainActor.assumeIsolated { action() }
        }
    }

    public func removeHandlers(for name: HotkeyName) {
        KeyboardShortcuts.removeHandler(for: name.keyboardShortcutsName)
    }

    public func unregister(_ names: [HotkeyName]) {
        KeyboardShortcuts.disable(names.map(\.keyboardShortcutsName))
    }

    public func observeChanges(_ handler: @escaping @MainActor (HotkeyName) -> Void) {
        let observer = NotificationCenter.default.addObserver(forName: Self.changeNotification, object: nil, queue: .main) { note in
            guard let name = note.userInfo?["name"] as? KeyboardShortcuts.Name,
                  let hotkey = HotkeyName(rawValue: name.rawValue)
            else { return }
            MainActor.assumeIsolated { handler(hotkey) }
        }
        observers.append(observer)
    }
}
