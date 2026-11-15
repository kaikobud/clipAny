/// One synthetic key press: a virtual key code, with or without ⌘ (architecture §3.7).
public struct KeyStroke: Sendable, Equatable {
    public let keyCode: UInt16
    public let command: Bool

    public init(keyCode: UInt16, command: Bool) {
        self.keyCode = keyCode
        self.command = command
    }
}

// The paster's two seams. They live in ClipShared, not in ClipPaster as
// architecture §3.7 sketches, because their fakes (`FakeKeyEventPoster`,
// `FakeKeyCodeResolver`) are in ClipTestSupport, which may depend on ClipShared
// only (ADR-0002): the same module-graph reason as `RawPasteboard`.

/// Posts a key stroke to the system (`ClipPaster.CGEventKeyPoster`: CGEvent at
/// `.cghidEventTap`). Called only after an Accessibility trust check (ADR-0014).
public protocol KeyEventPosting: Sendable {
    func post(_ stroke: KeyStroke) throws
}

/// Finds the key code that types "v" with ⌘ in the current keyboard layout (EC-22).
@MainActor
public protocol KeyCodeResolving: AnyObject {
    func keyCodeTypingV() -> UInt16
}
