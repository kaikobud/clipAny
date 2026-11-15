// The login-item seam (ADR-0008). It lives in ClipShared rather than ClipSettings
// (where architecture §3.2 sketches it) because its fake, `FakeLoginItemController`,
// is in ClipTestSupport, which may depend on ClipShared only (ADR-0002): the same
// module-graph reason as `RawPasteboard` and `KeyEventPosting`.

/// Whether clipAny is registered to launch at login (F-54).
public enum LoginItemStatus: Sendable, Equatable {
    case enabled
    case disabled
    /// Registered, but the user must approve it in System Settings › Login Items.
    case requiresApproval
    /// macOS can't find the app's login item (e.g. a Debug build outside /Applications).
    case notFound
}

/// Launch at login (ADR-0008). Never registers by itself: only `setEnabled(true)`
/// from the Settings toggle does.
@MainActor
public protocol LoginItemControlling: AnyObject {
    var status: LoginItemStatus { get }
    func setEnabled(_ enabled: Bool) throws
    /// Re-reads the status (the user can change login items in System Settings).
    func refresh()
    /// Opens System Settings › General › Login Items.
    func openSystemSettings()
}
