import ClipShared
import Foundation
import os
import UserNotifications

/// Notification authorization, simplified for Settings (F-59).
public enum NotificationAuthorization: Sendable, Equatable {
    case notDetermined, denied, authorized

    /// Provisional and ephemeral authorization count as authorized.
    public init(_ status: UNAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notDetermined
        case .denied: self = .denied
        case .authorized, .provisional, .ephemeral: self = .authorized
        @unknown default: self = .denied
        }
    }
}

/// Notification permission (F-59). `requestAuthorization()` is called only when the
/// user turns notifications on.
@MainActor
public protocol NotificationPermissionProviding: AnyObject {
    func authorizationStatus() async -> NotificationAuthorization
    func requestAuthorization() async -> Bool
}

/// One notification clipAny shows (F-59).
public struct ClipNotification: Sendable, Equatable {
    public let title: String
    /// What the user copied or selected, shortened; never logged (architecture §6).
    public let body: String

    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }
}

/// Permission plus delivery (F-59). The app reaches the notification centre only
/// through this protocol, so tests use a spy and never prompt or post for real.
@MainActor
public protocol NotificationDelivering: NotificationPermissionProviding {
    /// Shows `notification` now, with the system's default sound (whether it plays
    /// follows System Settings › Notifications).
    func deliver(_ notification: ClipNotification) async
}

/// `UNUserNotificationCenter`-backed permission and delivery. The centre is created
/// on first use, because `UNUserNotificationCenter.current()` requires an app bundle.
@MainActor
public final class NotificationPermission: NotificationDelivering {
    private let logger = Log.logger(.permissions)

    public init() {}

    public func authorizationStatus() async -> NotificationAuthorization {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                continuation.resume(returning: NotificationAuthorization(settings.authorizationStatus))
            }
        }
    }

    public func requestAuthorization() async -> Bool {
        let logger = logger
        return await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
                if let error {
                    logger.error("notification authorization failed: \(error.localizedDescription, privacy: .public)")
                }
                continuation.resume(returning: granted)
            }
        }
    }

    public func deliver(_ notification: ClipNotification) async {
        let content = UNMutableNotificationContent()
        content.title = notification.title
        content.body = notification.body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        let logger = logger
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            UNUserNotificationCenter.current().add(request) { error in
                if let error {
                    logger.error("posting a notification failed: \(error.localizedDescription, privacy: .public)")
                }
                continuation.resume()
            }
        }
    }
}
