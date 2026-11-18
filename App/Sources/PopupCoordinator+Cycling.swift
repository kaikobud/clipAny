import ClipHotkeys
import ClipPopupUI
import ClipShared

/// History cycling (F-09, I-06, ADR-0007 §3): the popup hotkey goes through
/// `CyclingController`, which decides open, close, next row or commit; this
/// extension carries the decision out on the popup.
extension PopupCoordinator {
    /// F-08 AC1/AC2 and F-09: the popup hotkey was pressed.
    func popupHotkeyPressed() {
        guard let popup else { return }
        apply(cycling.hotkeyDown(popupOpen: popup.isOpen))
    }

    /// The panel's modifier keys changed (`flagsChanged`).
    func popupModifiersChanged(_ modifiers: KeyModifiers) {
        apply(cycling.modifiersChanged(modifiers))
    }

    /// A key-down in the popup: during a hold, the hotkey's key cycles and goes no
    /// further (F-09 AC3). Returns whether it was taken.
    func popupKeyDown(_ press: KeyPress) -> Bool {
        guard let decision = cycling.keyDown(press) else { return false }
        apply(decision)
        return true
    }

    /// Carries out a cycling decision.
    func apply(_ decision: CyclingDecision) {
        switch decision {
        case .none:
            break
        case .open:
            popup?.open(from: .hotkey)
        case .close:
            popup?.close(reason: .hotkey)
        case .advance:
            _ = popup?.viewModel.handleImmediately(.moveDown)
        case let .commit(action):
            guard let id = popup?.viewModel.selection else {
                popup?.close(reason: .action)
                return
            }
            Task { await perform(action, on: id) }
        }
    }
}
