/// Whether macOS lets clipAny read the general pasteboard (macOS 15.4+
/// `NSPasteboard.accessBehavior`, T-111). Read without touching the contents.
public enum PasteboardAccess: Sendable, Equatable {
    /// Always Allow, macOS before 15.4, or a named pasteboard: read as always.
    case unrestricted
    /// macOS's "Default": clipAny has never read the clipboard, and the first read
    /// shows macOS's alert. clipAny explains first (the one-time explainer).
    case notYetAsked
    /// "Ask": every read would show macOS's alert, so recording pauses.
    case ask
    /// "Always Deny": nothing can be read, so recording pauses.
    case deny

    /// Ask and Always Deny: clipAny reads nothing, dims the icon and shows a notice.
    public var blocksRecording: Bool {
        self == .ask || self == .deny
    }
}
