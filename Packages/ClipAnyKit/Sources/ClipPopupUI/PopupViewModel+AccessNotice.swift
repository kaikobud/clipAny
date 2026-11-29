import ClipShared

// MARK: Clipboard access notice (T-111)

public extension PopupViewModel {
    /// The notice the popup shows: while macOS asks before or denies clipboard reads,
    /// the lasting access notice; otherwise the latest one.
    var shownNotice: PopupNotice? {
        settings.pasteboardAccess.blocksRecording ? .clipboardAccessBlocked : notice
    }
}
