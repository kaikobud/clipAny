import AppKit
import ClipShared
import os

/// The app that was frontmost when a copy happened (F-32 AC1).
public protocol FrontmostAppProviding: Sendable {
    func current() -> AppIdentity?
}

/// Tracks the frontmost app from `NSWorkspace.didActivateApplicationNotification`
/// (ADR-0011).
///
/// Main-actor for its lifecycle (`start` / `stop`); the latest identity is published
/// into an `OSAllocatedUnfairLock`, so `ClipboardMonitor` reads it from its own
/// isolation through ``current()`` without hopping to the main thread.
@MainActor
public final class FrontmostAppTracker: FrontmostAppProviding {
    private let latest: OSAllocatedUnfairLock<AppIdentity?>
    private let notificationCenter: NotificationCenter
    private var observer: (any NSObjectProtocol)?

    /// - Parameters:
    ///   - notificationCenter: `NSWorkspace.shared.notificationCenter` in production.
    ///   - initial: the frontmost app at launch.
    public init(notificationCenter: NotificationCenter, initial: AppIdentity?) {
        self.notificationCenter = notificationCenter
        latest = OSAllocatedUnfairLock(initialState: initial)
    }

    /// Observes the shared workspace, starting from the current frontmost app.
    public convenience init() {
        let workspace = NSWorkspace.shared
        self.init(
            notificationCenter: workspace.notificationCenter,
            initial: workspace.frontmostApplication.map(Self.identity(of:))
        )
    }

    public func start() {
        guard observer == nil else { return }
        observer = notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: nil
        ) { [latest] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let identity = Self.identity(of: app)
            latest.withLock { $0 = identity }
        }
    }

    public func stop() {
        if let observer {
            notificationCenter.removeObserver(observer)
        }
        observer = nil
    }

    public nonisolated func current() -> AppIdentity? {
        latest.withLock { $0 }
    }

    /// Replaces the published identity (tests, and the initial value).
    func publish(_ identity: AppIdentity?) {
        latest.withLock { $0 = identity }
    }

    nonisolated static func identity(of app: NSRunningApplication) -> AppIdentity {
        AppIdentity(bundleID: app.bundleIdentifier, name: app.localizedName ?? app.bundleIdentifier ?? "")
    }
}

/// Decides a copy's source app (F-32): "Other device" for a Universal Clipboard
/// copy (EC-20), else the app declared by the pasteboard's `org.nspasteboard.source`
/// type (AC3), else the frontmost app (AC1).
public struct SourceAppResolver: Sendable {
    /// The nspasteboard.org convention: its data is the source app's bundle identifier.
    public static let sourceType = "org.nspasteboard.source"

    /// The source of a copy made on another Apple device (EC-20): never the
    /// frontmost Mac app, and not "iCloud".
    public static var otherDevice: AppIdentity {
        AppIdentity(
            bundleID: nil,
            name: String(
                localized: "Other device",
                comment: "Source of a copy that came from another Apple device through Universal Clipboard (EC-20)."
            ),
            isRemoteDevice: true
        )
    }

    private let appName: @Sendable (String) -> String?

    /// - Parameter appName: the display name of an installed app, by bundle identifier.
    public init(appName: @escaping @Sendable (String) -> String? = SourceAppResolver.installedAppName(bundleID:)) {
        self.appName = appName
    }

    public func resolve(_ snapshot: PasteboardSnapshot, frontmost: AppIdentity?) -> AppIdentity? {
        if snapshot.types.contains(CaptureRules.remoteClipboardType) {
            return Self.otherDevice
        }
        guard let declared = declaredBundleID(in: snapshot) else { return frontmost }
        if declared == frontmost?.bundleID {
            return frontmost
        }
        return AppIdentity(bundleID: declared, name: appName(declared) ?? declared)
    }

    private func declaredBundleID(in snapshot: PasteboardSnapshot) -> String? {
        let data = snapshot.items.joined().first { $0.type == Self.sourceType }?.data
        let bundleID = data.flatMap { String(data: $0, encoding: .utf8) }?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let bundleID, !bundleID.isEmpty else { return nil }
        return bundleID
    }

    /// The installed app's display name ("Safari"), via Launch Services.
    public static func installedAppName(bundleID: String) -> String? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return nil }
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}
