import ClipShared
import Foundation

/// The choices of the preview's "Expire after…" menu (F-63).
public enum ExpiryChoice: CaseIterable, Sendable {
    case hour, day, week, never

    /// Seconds from now; `nil` = never.
    public var interval: TimeInterval? {
        switch self {
        case .hour: 3600
        case .day: 86400
        case .week: 7 * 86400
        case .never: nil
        }
    }

    public var title: String {
        switch self {
        case .hour: String(localized: "1 hour", comment: "Preview, Expire after… menu: the item is removed after this time (F-63).")
        case .day: String(localized: "1 day", comment: "Preview, Expire after… menu: the item is removed after this time (F-63).")
        case .week: String(localized: "7 days", comment: "Preview, Expire after… menu: the item is removed after this time (F-63).")
        case .never: String(localized: "Never", comment: "Preview, Expire after… menu: the item has no time to live (F-63).")
        }
    }
}

// MARK: Per-item expiry (F-63)

public extension PreviewModel {
    /// Any shown item can be given a time to live; not while its text is edited.
    var canSetExpiry: Bool {
        editor != nil && item != nil && !isEditing
    }

    /// The shown item is removed, and scrubbed, after `choice` (AC2). A failure changes
    /// nothing; the metadata shows the date only once it is stored.
    func expire(after choice: ExpiryChoice) async {
        guard canSetExpiry, let editor, let id = item else { return }
        do {
            try await editor.setExpiry(choice.interval.map { now().addingTimeInterval($0) }, for: id)
        } catch {
            logger.error("setting the expiry failed: \(String(describing: error), privacy: .public)")
        }
    }
}
