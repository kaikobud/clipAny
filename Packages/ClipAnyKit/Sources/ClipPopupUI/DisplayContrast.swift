import AppKit
import Observation

/// "Increase contrast" in System Settings › Accessibility › Display (NFR-14), live: the
/// popup's list redraws when the setting changes.
@MainActor
@Observable
public final class DisplayContrast {
    public private(set) var isIncreased: Bool

    @ObservationIgnored private let read: @MainActor () -> Bool
    @ObservationIgnored private var observer: (any NSObjectProtocol)?

    /// - Parameters:
    ///   - read: the setting now; the system's by default.
    ///   - notificationCenter: announces changes; the workspace's by default.
    public init(
        read: @escaping @MainActor () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast },
        notificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter
    ) {
        self.read = read
        isIncreased = read()
        observer = notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    private func refresh() {
        let now = read()
        if now != isIncreased {
            isIncreased = now
        }
    }
}
