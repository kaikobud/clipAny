import ClipShared
import CoreGraphics

/// Posts a key stroke as a key-down/key-up `CGEvent` pair at `.cghidEventTap`.
///
/// Only `Paster` calls it, and only after checking Accessibility trust: posting
/// untrusted could itself surface the system prompt (ADR-0014 §3). The events are
/// created and posted inside the call, so no `CGEvent` crosses an isolation boundary.
public struct CGEventKeyPoster: KeyEventPosting {
    public init() {}

    public func post(_ stroke: KeyStroke) throws {
        for event in try Self.makeEvents(for: stroke) {
            event.post(tap: .cghidEventTap)
        }
    }

    /// The key-down and key-up events for `stroke`, not posted.
    static func makeEvents(for stroke: KeyStroke) throws -> [CGEvent] {
        let source = CGEventSource(stateID: .combinedSessionState)
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(stroke.keyCode), keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(stroke.keyCode), keyDown: false)
        else { throw PasteError.eventCreationFailed }
        let flags = flags(for: stroke)
        keyDown.flags = flags
        keyUp.flags = flags
        return [keyDown, keyUp]
    }

    /// **Exactly** `.maskCommand` for a ⌘ stroke. Setting the flags outright drops a
    /// physically held ⌥ or ⇧: otherwise ⌥↩ would arrive as ⌥⌘V ("move" in Finder).
    static func flags(for stroke: KeyStroke) -> CGEventFlags {
        stroke.command ? .maskCommand : []
    }
}
