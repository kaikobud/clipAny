import ClipShared

/// The NFR-19 launch intervals (architecture §6): `launchToStatusItem` and
/// `launchToFirstPopup`, both begun at process start (`main.swift`). Each ends once:
/// when the status item exists, and after the first popup's first commit.
@MainActor
final class LaunchSignposts {
    private let signposts: PerfSignposter
    private var statusItem: PerfSignpostToken?
    private var firstPopup: PerfSignpostToken?

    init(signposts: PerfSignposter = PerfSignposter()) {
        self.signposts = signposts
        statusItem = signposts.begin(.launchToStatusItem)
        firstPopup = signposts.begin(.launchToFirstPopup)
    }

    /// The status item was created (only the first call counts).
    func statusItemShown() {
        guard let token = statusItem else { return }
        statusItem = nil
        signposts.end(token)
    }

    /// The popup's first frame was committed (only the first call counts).
    func popupCommitted() {
        guard let token = firstPopup else { return }
        firstPopup = nil
        signposts.end(token)
    }
}
