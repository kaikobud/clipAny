import ClipShared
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

/// `UNUserNotificationCenter`-backed permission. The centre is created on first use,
/// because `UNUserNotificationCenter.current()` requires an app bundle.
@MainActor
public final class NotificationPermission: NotificationPermissionProviding {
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
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { granted, error in
                if let error {
                    logger.error("notification authorization failed: \(error.localizedDescription, privacy: .public)")
                }
                continuation.resume(returning: granted)
            }
        }
    }
}
