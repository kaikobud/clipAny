import Foundation

/// A short message in the popup about something that didn't work. It quotes no content.
public enum PopupNotice: Sendable, Equatable {
    /// Every file of the chosen item was moved or deleted, so nothing was copied or pasted (EC-03).
    case filesMissing

    /// Also spoken by VoiceOver.
    public var message: String {
        switch self {
        case .filesMissing:
            String(
                localized: "Nothing was copied. The original files were moved or deleted.",
                comment: "Popup notice: every file of the chosen item is gone, so it was neither copied nor pasted (EC-03)."
            )
        }
    }
}

public extension PopupViewModel {
    /// Shows `notice` until the next command, query change or close.
    func show(_ notice: PopupNotice) {
        self.notice = notice
        onNotice?(notice)
    }
}
