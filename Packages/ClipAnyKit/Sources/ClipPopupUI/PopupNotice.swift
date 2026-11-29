import Foundation

/// A short message in the popup about something that didn't work. It quotes no content.
public enum PopupNotice: Sendable, Equatable {
    /// Every file of the chosen item was moved or deleted, so nothing was copied or pasted (EC-03).
    case filesMissing
    /// The last copy was not saved because the disk is full (EC-34).
    case diskFull
    /// As ``diskFull``, but a later copy was saved before the popup showed it.
    case diskWasFull
    /// The last copy was over the maximum item size (in MB) and wasn't saved (F-66).
    case copyTooLarge(limitMB: Int)
    /// The last copy was over the maximum item size; its text was saved cut to it (F-66, I-14).
    case copyTruncated(limitMB: Int)
    /// macOS asks before, or doesn't let, clipAny read the clipboard, so recording is
    /// paused (T-111). Shown as long as that lasts, with "Open System Settings".
    case clipboardAccessBlocked

    /// Also spoken by VoiceOver.
    public var message: String {
        switch self {
        case .filesMissing:
            String(
                localized: "Nothing was copied. The original files were moved or deleted.",
                comment: "Popup notice: every file of the chosen item is gone, so it was neither copied nor pasted (EC-03)."
            )
        case .diskFull:
            String(
                localized: "The disk is full, so the last copy was not saved. ⌘V still pastes it.",
                comment: "Popup notice: the copy isn't in the history, but it is still on the clipboard (EC-34)."
            )
        case .diskWasFull:
            String(
                localized: "The disk was full, so an earlier copy was not saved.",
                comment: "Popup notice: a later copy was saved again (EC-34)."
            )
        case let .copyTooLarge(limit):
            String(
                localized: "The last copy was larger than \(limit) MB, so it was not saved. ⌘V still pastes it.",
                comment: "Popup notice: a copy over the maximum item size wasn't saved (F-66). The argument is the limit in MB."
            )
        case let .copyTruncated(limit):
            String(
                localized: "The last copy was larger than \(limit) MB, so only its first \(limit) MB of text were saved.",
                comment: "Popup notice: a text copy over the maximum item size was saved cut (F-66). The argument is the limit in MB."
            )
        case .clipboardAccessBlocked:
            String(
                localized: """
                macOS doesn't let clipAny read the clipboard. \
                Choose Always Allow for clipAny in System Settings › Privacy & Security.
                """,
                comment: "Popup notice: macOS asks before or denies clipboard reads, so recording is paused (T-111)."
            )
        }
    }

    /// The notice offers "Open System Settings" (T-111).
    public var opensSystemSettings: Bool {
        self == .clipboardAccessBlocked
    }
}

public extension PopupViewModel {
    /// Shows `notice` until the next command, query change or close; with the popup
    /// closed, when it opens next.
    func show(_ notice: PopupNotice) {
        guard isPopupOpen else {
            pendingNotice = notice
            return
        }
        self.notice = notice
        onNotice?(notice)
    }

    /// A copy was saved again: a "disk full" notice still waiting for the popup says so.
    func copyWasSaved() {
        if pendingNotice == .diskFull {
            pendingNotice = .diskWasFull
        }
    }
}
