import AppKit

/// The private status bar every test's status item goes on (not the user's menu bar).
///
/// One per test process, never released (T-116): on macOS 15 a test host crashed
/// drawing a status item's button (`-[NSStatusBarButtonCell drawWithFrame:inView:]`
/// messaging a freed object) after tests had each made and dropped their own
/// `NSStatusBar()`. macOS 27 never showed it.
@MainActor
public enum TestStatusBar {
    public static let shared = NSStatusBar()
}
