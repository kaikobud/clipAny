/// The user's runtime capture switches (F-41), owned by `ClipboardMonitor`.
public struct RuntimeCaptureState: Sendable, Equatable {
    /// "Pause recording": every copy is skipped until resumed (F-41 AC1).
    public var isPaused: Bool
    /// "Ignore next copy": exactly the next copy is skipped (F-41 AC2).
    public var ignoreNext: Bool

    public init(isPaused: Bool = false, ignoreNext: Bool = false) {
        self.isPaused = isPaused
        self.ignoreNext = ignoreNext
    }
}
