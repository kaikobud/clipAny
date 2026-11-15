import Carbon.HIToolbox
import ClipShared

/// Finds the key that types "v" with ⌘ held in the current layout (EC-22).
///
/// With Dvorak – QWERTY ⌘ the ⌘ layer is QWERTY, so ⌘V stays on the ANSI V key;
/// with plain Dvorak "v" is on another key. `UCKeyTranslate` with the ⌘ modifier
/// answers both. The layout is injected so tests can use any installed layout.
@MainActor
public final class KeyCodeResolver: KeyCodeResolving {
    /// `kVK_ANSI_V`: checked first, and the answer when no key types "v".
    public static let ansiV = UInt16(kVK_ANSI_V)

    private let layout: @MainActor () -> KeyboardLayout?

    public init(layout: @escaping @MainActor () -> KeyboardLayout? = { KeyboardLayout.current() }) {
        self.layout = layout
    }

    public func keyCodeTypingV() -> UInt16 {
        guard let layout = layout() else { return Self.ansiV }
        let candidates = [Self.ansiV] + (0 ..< 128).map(UInt16.init).filter { $0 != Self.ansiV }
        return candidates.first { layout.characters(forKeyCode: $0, carbonModifiers: KeyboardLayout.CarbonModifier.command) == "v" }
            ?? Self.ansiV
    }
}
