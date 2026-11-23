import AppKit
import Darwin
import Foundation

/// clipAny (this test host's own executable) launched as a process of its own, for
/// measuring the app's footprint the way NFR-04 states it (`footprint` on the
/// process), without XCTest, the Main Thread Checker or the test host's own
/// composition root in the figure.
///
/// Isolation (ADR-0012 §9, DEBUG UI-test mode):
/// - `-ClipAnyUITestMode YES`: throwaway settings suite, no global hotkeys, no
///   notifications, an inert updater;
/// - `CLIPANY_DATA_DIR`: the history in a temporary directory the test owns;
/// - `CLIPANY_PASTEBOARD_NAME`: a uniquely named private pasteboard, never the
///   general one;
/// - `CLIPANY_LAUNCH_SIGNPOST_LOG`: a file in the working directory where the app
///   writes what it really did (`LaunchSignpostLog`): the history size it runs with,
///   what the popup and the preview show, that the popup closed;
/// - a clean environment (no inherited `DYLD_*` or XCTest variables), started in a
///   temporary working directory, with `LLVM_PROFILE_FILE` there, so a coverage
///   build never writes `default.profraw` into the checkout.
@MainActor
final class StandaloneApp {
    let pasteboardName = "com.clipany.app.perftests.standalone.\(UUID().uuidString)"
    let workDirectory: URL
    /// What the app logged (`LaunchSignpostLog`).
    let launchLog: URL
    private let process = Process()

    /// The level of the popup and preview panels (`PopupPanel.panelLevel`).
    static let panelLayer = Int(NSWindow.Level.popUpMenu.rawValue)

    /// The "History size" the app runs with.
    static let historySize = 9999

    /// Launches the app over `dataDirectory`; `opensPopup` opens the popup once the
    /// history is loaded.
    init(dataDirectory: URL, opensPopup: Bool) throws {
        guard let executable = Bundle.main.executableURL else { throw MissingExecutable() }
        workDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("clipAny-perf-app-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workDirectory, withIntermediateDirectories: true)
        launchLog = workDirectory.appendingPathComponent("launch-signposts.log")
        let inherited = ProcessInfo.processInfo.environment
        process.executableURL = executable
        process.currentDirectoryURL = workDirectory
        process.arguments = [
            "-ClipAnyUITestMode", "YES",
            "-ClipAnyUITestOpenPopup", opensPopup ? "YES" : "NO",
            // Keep the whole pre-seeded history: the default 200 would evict it. (A plain
            // `-historySize 9999` is a string, which `SettingsStore` ignores; the app logs
            // the size it really runs with.)
            "-ClipAnyUITestHistorySize", "\(Self.historySize)",
            "-ApplePersistenceIgnoreState", "YES",
        ]
        process.environment = [
            "HOME": inherited["HOME"] ?? NSHomeDirectory(),
            "TMPDIR": inherited["TMPDIR"] ?? NSTemporaryDirectory(),
            "PATH": "/usr/bin:/bin",
            "CLIPANY_DATA_DIR": dataDirectory.path,
            "CLIPANY_PASTEBOARD_NAME": pasteboardName,
            "CLIPANY_LAUNCH_SIGNPOST_LOG": launchLog.path,
            "LLVM_PROFILE_FILE": workDirectory.appendingPathComponent("%p.profraw").path,
        ]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    var processIdentifier: pid_t {
        process.processIdentifier
    }

    /// `phys_footprint` of the app process in MB (`proc_pid_rusage`, the same kernel
    /// figure as `task_vm_info.phys_footprint` and `footprint`).
    func footprintMegabytes() -> Double? {
        var info = rusage_info_v2()
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(processIdentifier, RUSAGE_INFO_V2, $0)
            }
        }
        return result == 0 ? ProcessMetrics.megabytes(info.ri_phys_footprint) : nil
    }

    /// The app's on-screen windows at the popup's level (popup and preview).
    func panelWindowCount() -> Int {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return 0 }
        return list.count { window in
            (window[kCGWindowOwnerPID as String] as? Int).map { pid_t($0) } == processIdentifier
                && window[kCGWindowLayer as String] as? Int == Self.panelLayer
        }
    }

    /// The times the app marked `name` (e.g. `popup.items`).
    func markCount(_ name: String) -> Int {
        logLines().count { $0.starts(with: ["mark", name]) }
    }

    /// The last `name` number the app logged (e.g. `rows`).
    func loggedValue(_ name: String) -> Int? {
        logLines().last { $0.starts(with: ["value", name]) }.flatMap(\.last).flatMap { Int($0) }
    }

    private func logLines() -> [[String]] {
        let text = (try? String(contentsOf: launchLog, encoding: .utf8)) ?? ""
        return text.split(separator: "\n").map { $0.split(separator: " ").map(String.init) }
    }

    /// Posts a DEBUG UI-test request (`UITestRequests`) to this app only.
    func request(_ name: Notification.Name) {
        DistributedNotificationCenter.default().postNotificationName(name, object: pasteboardName, userInfo: nil, deliverImmediately: true)
    }

    /// Waits for `condition` (polling every 50 ms); `false` on timeout or if the app exited.
    func waitUntil(timeout: TimeInterval, _ condition: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while process.isRunning {
            if condition() {
                return true
            }
            if Date() > deadline {
                return false
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    /// Ends the app and removes the working directory.
    func terminate() async {
        if process.isRunning {
            process.terminate()
            _ = await waitUntil(timeout: 5) { false }
            if process.isRunning {
                kill(processIdentifier, SIGKILL)
            }
        }
        try? FileManager.default.removeItem(at: workDirectory)
    }
}

/// The test host has no executable URL (never expected for a hosted test).
private struct MissingExecutable: Error {}
