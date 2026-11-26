import AppKit
import ClipHistory
import ClipMonitor
import ClipPopupUI
import ClipShared
import Foundation
import XCTest
@testable import ClipAnyApp

/// The real composition root for the performance tests (architecture §10–11),
/// isolated from the user's data:
///
/// - the history is **on disk in a `TempDataDirectory`**, removed by ``tearDown()``;
/// - the pasteboard is a **uniquely named private `NSPasteboard`** (never the general
///   one), polled by the real `ClipboardMonitor` on the real `ContinuousClock`,
///   released by ``tearDown()``;
/// - settings live in a throwaway `UserDefaults` suite;
/// - hotkeys, Accessibility, key posting, notifications and the updater are fakes,
///   and the status item sits on a private `NSStatusBar`.
@MainActor
final class PerfHarness {
    let directory: TempDataDirectory
    let store: HistoryStore
    let pasteboardName: NSPasteboard.Name
    let pasteboard: NSPasteboard
    let signposts = SignpostRecorder()
    let suiteName = "com.clipany.app.perftests.\(UUID().uuidString)"
    let environment: AppEnvironment
    private let registry = FakeHotkeyRegistry()

    /// Opens an empty on-disk history; ``load(_:)`` fills it before ``start()``.
    init() async throws {
        directory = try TempDataDirectory()
        store = try await HistoryStore.openOnDisk(paths: directory.paths)
        pasteboardName = NSPasteboard.Name("com.clipany.app.perftests.\(UUID().uuidString)")
        pasteboard = NSPasteboard(name: pasteboardName)
        let name = pasteboardName
        let store = store
        let paths = directory.paths
        var dependencies = AppDependencies(
            defaults: UserDefaults(suiteName: suiteName) ?? UserDefaults(),
            defaultsDomain: suiteName,
            openStore: { store },
            dataPaths: { paths },
            pasteboard: { SystemPasteboard(NSPasteboard(name: name)) },
            accessibility: SpyAccessibilityPermission(trusted: false),
            hotkeyRegistry: registry,
            startsHotkeys: false,
            keyPoster: FakeKeyEventPoster(),
            keyCodes: FakeKeyCodeResolver(),
            loginItem: FakeLoginItemController(),
            statusBar: NSStatusBar(),
            screens: FakeScreens(),
            frontWindows: NoFrontWindow(),
            appActivation: FakeAppActivation(),
            frontmost: FrontmostAppTracker(notificationCenter: NotificationCenter(), initial: nil),
            monitorClock: ContinuousClock(),
            pasteClock: ContinuousClock(),
            activateApp: {},
            terminate: {}
        )
        dependencies.pasteboardText = { NSPasteboard(name: name).string(forType: .string) }
        dependencies.confirmClear = { _ in false }
        dependencies.eraseDataDirectory = { _ in }
        dependencies.chooseAfterStoreFailure = { _, _ in .quit }
        dependencies.signposts = signposts.signposter()
        environment = AppEnvironment(productName: "clipAny", dependencies: dependencies)
    }

    /// Records `specs` into the store, oldest first, without eviction.
    func load(_ specs: [PerfFixtures.ItemSpec]) async throws {
        let start = PerfFixtures.historyStart
        let policy = RetentionPolicy(historyLimit: 1_000_000, sort: .lastCopied)
        for spec in specs {
            _ = try await store.record(spec.makeClip(capturedAt: start.addingTimeInterval(Double(spec.index))), policy: policy)
        }
    }

    /// Starts the environment, waits for the store, index and monitor, then for the
    /// popup's list to hold `rows` rows.
    func start(expectingRows rows: Int) async {
        environment.start()
        await environment.waitUntilReady()
        await waitUntil(timeout: 30) { self.environment.viewModel.rows.count == rows }
    }

    /// Another app copies `text` onto the private pasteboard. The write runs off the
    /// main thread, so a hang test measures only clipAny's own main-thread work.
    func copyOffMain(_ text: String) async {
        let name = pasteboardName
        await Task.detached {
            let pasteboard = NSPasteboard(name: name)
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
        }.value
    }

    var popup: PopupController {
        environment.popup
    }

    /// Waits for `condition`, letting the main actor and other tasks run. `false` on timeout.
    @discardableResult
    func waitUntil(timeout: TimeInterval = 5, _ condition: @MainActor () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline {
                return false
            }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return true
    }

    /// Stops everything and removes the temporary history, pasteboard and settings.
    func tearDown() async {
        environment.popup.close(reason: .other)
        environment.settingsWindow.close()
        environment.statusItem?.remove()
        await environment.shutdown()
        try? await store.close()
        pasteboard.releaseGlobally()
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        // Emptying the domain leaves an empty plist behind (T-104): flush, then remove
        // exactly that file.
        CFPreferencesAppSynchronize(suiteName as CFString)
        if let file = Self.preferencesFile(of: suiteName) {
            try? FileManager.default.removeItem(at: file)
        }
        directory.remove()
    }

    private static let suitePrefix = "com.clipany.app.perftests."

    /// The suite's file in `~/Library/Preferences` (the test host isn't sandboxed). Only
    /// for a perf suite's own name, so it can never name the app's real preferences.
    static func preferencesFile(of suiteName: String) -> URL? {
        let id = suiteName.dropFirst(suitePrefix.count)
        guard suiteName.hasPrefix(suitePrefix), UUID(uuidString: String(id)) != nil else {
            return nil
        }
        return URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Preferences/\(suiteName).plist")
    }
}

/// Spins the main run loop until `condition` holds (synchronous waits inside
/// `measure` blocks). `false` on timeout.
@MainActor
@discardableResult
func spinRunLoop(timeout: TimeInterval = 5, until condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
        if Date() > deadline {
            return false
        }
        RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.001))
    }
    return true
}

/// Writes one line of measured values to the test log and, when `PERF_REPORT_FILE`
/// is set (`make perf` sets it), appends it to that file for the run's report.
@MainActor
enum PerfReport {
    static func record(_ name: String, _ values: [(String, String)]) {
        let line = "PERF \(name) " + values.map { "\($0.0)=\($0.1)" }.joined(separator: " ")
        XCTContext.runActivity(named: line) { _ in }
        FileHandle.standardError.write(Data((line + "\n").utf8))
        guard let path = ProcessInfo.processInfo.environment["PERF_REPORT_FILE"], !path.isEmpty else { return }
        let url = URL(fileURLWithPath: path)
        if !FileManager.default.fileExists(atPath: path) {
            FileManager.default.createFile(atPath: path, contents: nil)
        }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data((line + "\n").utf8))
    }

    static func format(_ value: Double, digits: Int = 2) -> String {
        String(format: "%.\(digits)f", value)
    }
}
