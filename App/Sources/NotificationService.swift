import ClipPermissions
import ClipPopupUI
import ClipSettings
import ClipShared
import Observation
import os

/// Notifications on copy and select (F-59), off by default.
///
/// - Authorization is requested only when the user turns the setting on (never at
///   launch, never on a copy).
/// - A notification is posted only for an item that was actually recorded
///   (`CaptureCoordinator`: `.recorded`, `.merged`) or selected
///   (`PopupCoordinator.perform`), with the setting on and permission granted.
///   Concealed, transient and auto-generated copies, copies from ignored apps and
///   anything else the monitor skips are never recorded, so they never notify
///   (NFR-11).
/// - The body is the item's title cut to 60 characters, or its kind for images and
///   files. It is never logged (architecture §6).
/// - Sound: the system default; whether it plays follows System Settings.
@MainActor
final class NotificationService {
    /// The longest body, in characters, before "…".
    static let bodyLength = 60

    private let settings: SettingsStore
    private let center: any NotificationDelivering
    /// Looks up a selected item's title.
    private let history: any HistoryReading
    private var generation = 0
    private var wasEnabled = false
    private let logger = Log.logger(.permissions)
    /// The latest authorization request or delivery; each one waits for the one
    /// before, so they run in order (tests wait on it).
    private var last: Task<Void, Never>?

    init(settings: SettingsStore, center: any NotificationDelivering, history: any HistoryReading) {
        self.settings = settings
        self.center = center
        self.history = history
    }

    /// Follows the setting: turning it on asks for permission.
    func start() {
        generation &+= 1
        wasEnabled = settings.notificationsEnabled
        observe(generation: generation)
    }

    func stop() {
        generation &+= 1
    }

    /// A method, not the body inline: Swift 6.1 rejects implicit `self` in a
    /// `[weak self]` Task inside another `[weak self]` closure (T-116).
    private func settingDidChange(generation: Int) {
        guard self.generation == generation else { return }
        observe(generation: generation)
    }

    private func observe(generation: Int) {
        let enabled = withObservationTracking {
            settings.notificationsEnabled
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.settingDidChange(generation: generation)
            }
        }
        defer { wasEnabled = enabled }
        guard enabled, !wasEnabled else { return }
        let center = center
        let logger = logger
        let previous = last
        last = Task {
            await previous?.value
            let granted = await center.requestAuthorization()
            logger.notice("notification permission \(granted ? "granted" : "not granted", privacy: .public)")
        }
    }

    /// A copy was recorded (or merged into an existing item).
    func itemRecorded(_ summary: ClipSummary) {
        post(title: String(localized: "Copied", comment: "Notification title: a copy was added to the history (F-59)."), summary)
    }

    /// Item `id` was selected in the popup, or by history cycling, and copied or pasted.
    func itemSelected(_ id: ItemID) {
        guard settings.notificationsEnabled else { return }
        let history = history
        let logger = logger
        Task {
            do {
                guard let summary = try await history.summaries(sort: .lastCopied).first(where: { $0.id == id }) else { return }
                post(
                    title: String(
                        localized: "Selected from history",
                        comment: "Notification title: an item was copied from the popup (F-59)."
                    ),
                    summary
                )
            } catch {
                logger.error("reading the selected item failed: \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// A copy was not saved because the disk is full (EC-34). Quotes no content.
    /// EC-34, F-66: the popup's notice as a notification. A truncated copy was saved, in part.
    func copyNotSaved(_ notice: PopupNotice = .diskFull) {
        let title = if case .copyTruncated = notice {
            String(localized: "Copy cut short", comment: "Notification title: a copy over the maximum item size was saved cut (F-66).")
        } else {
            String(localized: "Copy not saved", comment: "Notification title: the disk is full (EC-34).")
        }
        post(ClipNotification(title: title, body: notice.message), about: "copy not saved")
    }

    private func post(title: String, _ summary: ClipSummary) {
        post(ClipNotification(title: title, body: Self.body(for: summary)), about: "\(summary.kind.rawValue) item")
    }

    private func post(_ notification: ClipNotification, about: String) {
        guard settings.notificationsEnabled else { return }
        let center = center
        let logger = logger
        let previous = last
        last = Task {
            await previous?.value
            guard await center.authorizationStatus() == .authorized else { return }
            await center.deliver(notification)
            logger.debug("notification posted: \(about, privacy: .public)")
        }
    }

    /// The (custom) title's first line, cut to ``bodyLength`` characters plus "…";
    /// the kind for images and files.
    static func body(for summary: ClipSummary) -> String {
        switch summary.kind {
        case .image:
            return String(localized: "Image", comment: "VoiceOver: the kind of a history item, and the image in the preview (F-31).")
        case .file:
            return String(localized: "File", comment: "VoiceOver: the kind of a history item.")
        case .text, .richText, .color:
            let line = summary.displayTitle.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.count > bodyLength ? String(trimmed.prefix(bodyLength)) + "…" : trimmed
        }
    }

    /// Waits for the requests and deliveries started so far (tests).
    func waitUntilIdle() async {
        await last?.value
    }
}

/// No notifications: the default for tests, the test host and UI-test mode. It is
/// never authorized and never asks, so nothing reaches `UNUserNotificationCenter`.
@MainActor
final class NoNotifications: NotificationDelivering {
    func authorizationStatus() async -> NotificationAuthorization {
        .denied
    }

    func requestAuthorization() async -> Bool {
        false
    }

    func deliver(_: ClipNotification) async {}
}
