import ClipSettings
import ClipShared

/// What a popup-hotkey press or a modifier change asks the popup to do (F-08, F-09).
public enum CyclingDecision: Sendable, Equatable {
    /// Nothing.
    case none
    /// Open the popup (with history cycling on, a hold session has started).
    case open
    /// Close the popup: the hotkey was pressed again after its modifiers were
    /// released, or cycling is off (F-08 AC2).
    case close
    /// Select the next row (F-09 AC1).
    case advance
    /// The modifiers were released after two or more presses: act on the selected
    /// row (copy, or paste with "Paste automatically") and close (F-09 AC2).
    case commit(PasteAction)
}

/// History cycling (ADR-0007 §3, I-06, architecture §3.8).
///
/// - A popup-hotkey press while the popup is closed opens it and, with "History
///   cycling" on, starts a *hold*: the hotkey's modifiers (e.g. ⇧⌘) are held.
/// - Each further press during the hold selects the next row (F-09 AC1).
/// - The hold ends when none of those modifiers is held any more. After two or
///   more presses that commits the selected row, resolved like ↩ (F-09 AC2); after
///   one press the popup simply stays open.
/// - A press while the popup is open and no hold is running closes it (F-08 AC2).
/// - With cycling off, every press toggles the popup and no hold starts.
///
/// The modifier release comes from the popup panel's `flagsChanged` (the panel is key
/// while open, so no global monitor is needed, NFR-12) and, as a fallback, from
/// polling the current modifier state every 30 ms, **only during a hold** (NFR-03).
/// Both the modifier source and the clock are injected.
///
/// During a hold, a key-down of the hotkey's key that reaches the panel (for example
/// ⌘C after ⇧ was let go first) is part of cycling, never a pin chord or typing, so a
/// pin on that key can't fire (F-09 AC3).
@MainActor
public final class CyclingController {
    /// How often the modifiers are read during a hold.
    public static let pollInterval: Duration = .milliseconds(30)

    /// A hold session is running.
    public private(set) var isHolding = false
    /// Hotkey presses in the current hold (the opening press included).
    public private(set) var pressCount = 0
    /// Receives the decisions the poll finds (a `flagsChanged` returns its decision).
    public var onDecision: (@MainActor (CyclingDecision) -> Void)?

    private let settings: SettingsStore
    private let hotkey: @MainActor () -> LocalShortcut?
    private let currentModifiers: @MainActor () -> KeyModifiers
    private let clock: any Clock<Duration>
    private var heldModifiers: KeyModifiers = []
    private var heldKeyCode: UInt16?
    private var pollTask: Task<Void, Never>?

    /// - Parameters:
    ///   - hotkey: the popup hotkey's current shortcut (`nil` when none is set).
    ///   - currentModifiers: the modifier keys held now (`NSEvent.modifierFlags`).
    ///   - clock: paces the poll.
    public init(
        settings: SettingsStore,
        hotkey: @escaping @MainActor () -> LocalShortcut?,
        currentModifiers: @escaping @MainActor () -> KeyModifiers,
        clock: any Clock<Duration>
    ) {
        self.settings = settings
        self.hotkey = hotkey
        self.currentModifiers = currentModifiers
        self.clock = clock
    }

    /// The modifiers are being polled (only ever during a hold).
    public var isPolling: Bool {
        pollTask != nil
    }

    /// The popup hotkey was pressed.
    public func hotkeyDown(popupOpen: Bool) -> CyclingDecision {
        guard settings.historyCycling else {
            endHold()
            return popupOpen ? .close : .open
        }
        if popupOpen {
            guard isHolding else { return .close }
            pressCount += 1
            return .advance
        }
        endHold()
        if let shortcut = hotkey(), canHold(shortcut) {
            beginHold(shortcut)
        }
        return .open
    }

    /// A shortcut without modifiers can't be held: it only toggles. Nor can one whose
    /// modifiers were already let go when the press arrived.
    private func canHold(_ shortcut: LocalShortcut) -> Bool {
        !shortcut.modifiers.isEmpty && !currentModifiers().significant.isDisjoint(with: shortcut.modifiers)
    }

    /// The held modifier keys changed (the panel's `flagsChanged`, or the poll).
    public func modifiersChanged(_ modifiers: KeyModifiers) -> CyclingDecision {
        guard isHolding, modifiers.significant.isDisjoint(with: heldModifiers) else { return .none }
        let presses = pressCount
        endHold()
        guard presses >= 2 else { return .none }
        return .commit(ActionResolver.action(for: .primary, autoPaste: settings.autoPaste, alwaysPlain: settings.alwaysPastePlain))
    }

    /// A key-down reached the popup. During a hold, the hotkey's key advances (and
    /// nothing else sees it); otherwise `nil`, and the key goes on as usual.
    public func keyDown(_ press: KeyPress) -> CyclingDecision? {
        guard isHolding, press.keyCode == heldKeyCode else { return nil }
        pressCount += 1
        return .advance
    }

    /// The popup closed: any hold ends without a commit.
    public func popupDidClose() {
        endHold()
    }

    // MARK: Hold

    private func beginHold(_ shortcut: LocalShortcut) {
        isHolding = true
        pressCount = 1
        heldModifiers = shortcut.modifiers
        heldKeyCode = shortcut.keyCode
        startPolling()
    }

    private func endHold() {
        isHolding = false
        pressCount = 0
        heldModifiers = []
        heldKeyCode = nil
        pollTask?.cancel()
        pollTask = nil
    }

    private func startPolling() {
        pollTask?.cancel()
        let clock = clock
        pollTask = Task { [weak self] in
            while true {
                do {
                    try await clock.sleep(for: Self.pollInterval)
                } catch {
                    return
                }
                guard !Task.isCancelled, let self, isHolding else { return }
                let decision = modifiersChanged(currentModifiers())
                if decision != .none {
                    onDecision?(decision)
                }
            }
        }
    }
}
