import AppKit

/// The app activation the popup needs (`NSWorkspace` / `NSRunningApplication`).
@MainActor
public protocol AppActivating: AnyObject {
    var frontmostProcessID: pid_t? { get }
    var ownProcessID: pid_t { get }
    var isOwnAppActive: Bool { get }
    @discardableResult func activate(processID: pid_t) -> Bool
}

/// Remembers the app that was frontmost when the popup opened (ADR-0006).
///
/// The panel doesn't activate clipAny, so closing it normally returns key focus to
/// that app with no activation round-trip. Only if clipAny became active in the
/// meantime (e.g. the user clicked into Settings) is the previous app activated
/// again (F-34 AC1). The process ID also tells `FrontWindowProvider` whose window
/// to centre on (F-11 AC3).
@MainActor
public final class PreviousAppTracker {
    public private(set) var previousProcessID: pid_t?
    private let apps: any AppActivating

    public init(apps: any AppActivating = WorkspaceAppActivation()) {
        self.apps = apps
    }

    /// Called when the popup opens. clipAny itself is never recorded.
    public func recordFrontmost() {
        let frontmost = apps.frontmostProcessID
        previousProcessID = frontmost == apps.ownProcessID ? nil : frontmost
    }

    /// Called when the popup closes. Returns whether it activated the previous app.
    @discardableResult
    public func restoreIfNeeded() -> Bool {
        guard apps.isOwnAppActive, let previousProcessID else { return false }
        return apps.activate(processID: previousProcessID)
    }
}

/// `AppActivating` over `NSWorkspace` and `NSRunningApplication`.
@MainActor
public final class WorkspaceAppActivation: AppActivating {
    public init() {}

    public var frontmostProcessID: pid_t? {
        NSWorkspace.shared.frontmostApplication?.processIdentifier
    }

    public var ownProcessID: pid_t {
        ProcessInfo.processInfo.processIdentifier
    }

    public var isOwnAppActive: Bool {
        NSApp?.isActive ?? false
    }

    @discardableResult
    public func activate(processID: pid_t) -> Bool {
        NSRunningApplication(processIdentifier: processID)?.activate() ?? false
    }
}
