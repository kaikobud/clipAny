import ClipShared

/// A fixed answer for the layout lookup, with a call counter (architecture §11).
@MainActor
public final class FakeKeyCodeResolver: KeyCodeResolving {
    public var keyCode: UInt16
    public private(set) var callCount = 0

    /// - Parameter keyCode: defaults to `kVK_ANSI_V` (9).
    public init(keyCode: UInt16 = 9) {
        self.keyCode = keyCode
    }

    public func keyCodeTypingV() -> UInt16 {
        callCount += 1
        return keyCode
    }
}
