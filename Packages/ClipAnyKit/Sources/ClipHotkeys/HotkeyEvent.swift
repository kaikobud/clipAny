/// A global hotkey event, delivered through `HotkeyServicing.events` (ADR-0007).
public enum HotkeyEvent: Sendable, Equatable {
    case togglePopupDown, togglePopupUp, pastePrevious
}
