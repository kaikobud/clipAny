import AppKit
import ClipHistory
import ClipShared
import Darwin
import Foundation
import GRDB
import XCTest

/// NFR-19: with 9,999 text items and 100 images in the history, a launched clipAny
/// shows its status item in under 1 s and its first popup in under 300 ms
/// (× `PERF_BUDGET_MULTIPLIER`).
///
/// Each launch is a new process of the built app (this test host's own bundle),
/// started by the test with nothing of the user's:
/// - `-ClipAnyUITestMode YES`: the DEBUG isolation of UI tests (throwaway settings
///   suite, no hotkeys, notifications or updater);
/// - `CLIPANY_DATA_DIR`: a fresh clone of the cold-start fixture in a temporary
///   directory (so its pages are not in the file cache yet, as after a restart);
///   `CLIPANY_PASTEBOARD_NAME`: a uniquely named private pasteboard;
/// - `-ClipAnyOpenPopupOnLaunch YES`: the popup opens as a hotkey pressed as soon as
///   the hotkeys exist would; it opens before the store is ready and fills in once it
///   is (T-038). `-historySize 9999`;
/// - `CLIPANY_LAUNCH_SIGNPOST_LOG`: the app logs its `launchToStatusItem` and
///   `launchToFirstPopup` signposts and the `historyShown` milestone there
///   (`LaunchSignpostLog`);
/// - a minimal environment (nothing of XCTest's) and a temporary working directory.
///
/// The signposts begin in `main`. The budgets are checked from the kernel's start of
/// the process, so dyld and the runtime's start-up count too. The first launch warms
/// the system's code checks and isn't counted; the median of the next five is
/// checked. When the popup first lists the history is reported, cold (fresh clones)
/// and warm (one directory relaunched), with the store's checks on the fixture.
@MainActor
final class StartupPerformanceTests: XCTestCase {
    static let warmUpLaunches = 1
    static let measuredLaunches = 5
    /// Relaunches on one data directory whose pages are in the file cache (reported only).
    static let warmLaunches = 3
    /// Both tests read the same launches.
    private static var measurements: LaunchMeasurements?

    func testStatusItemUnder1sWith9999Items() async throws {
        let measurements = try await Self.measured()
        let fromExec = measurements.launches.map(\.statusItem)
        let median = try XCTUnwrap(PerfStatistics.median(fromExec))
        let budget = PerfBudget.scaled(PerfBudget.launchToStatusItemMilliseconds)
        PerfReport.record("launchToStatusItem", measurements.report(fromExec, signpost: measurements.launches.map(\.statusItemSignpost)) + [
            ("budget_ms", PerfReport.format(budget)),
            ("multiplier", PerfReport.format(PerfBudget.multiplier())),
        ])
        XCTAssertLessThan(median, budget, "NFR-19: status item \(median) ms after the process started (median of \(fromExec.count))")
    }

    func testFirstPopupUnder300ms() async throws {
        let measurements = try await Self.measured()
        let fromExec = measurements.launches.map(\.firstPopup)
        let median = try XCTUnwrap(PerfStatistics.median(fromExec))
        let budget = PerfBudget.scaled(PerfBudget.launchToFirstPopupMilliseconds)
        PerfReport.record("launchToFirstPopup", measurements.report(fromExec, signpost: measurements.launches.map(\.firstPopupSignpost)) + [
            ("budget_ms", PerfReport.format(budget)),
            ("multiplier", PerfReport.format(PerfBudget.multiplier())),
        ])
        PerfReport.record("launchHistoryShown", measurements.historyReport())
        XCTAssertLessThan(median, budget, "NFR-19: first popup \(median) ms after the process started (median of \(fromExec.count))")
    }

    // MARK: Launches

    /// Builds the fixture, measures the store checks, then launches the app (once per
    /// test process).
    private static func measured() async throws -> LaunchMeasurements {
        if let measurements {
            return measurements
        }
        let fixture = try await ColdStartFixture.build()
        defer { fixture.remove() }
        var result = try await LaunchMeasurements.storeChecks(fixture)
        for index in 0 ..< warmUpLaunches + measuredLaunches {
            let launch = try await AppLaunch.run(fixture: fixture)
            if index >= warmUpLaunches {
                result.launches.append(launch)
            } else {
                result.warmUp.append(launch)
            }
        }
        let warm = try TempDataDirectory()
        defer { warm.remove() }
        let data = warm.url.appendingPathComponent("data", isDirectory: true)
        try fixture.copy(to: data)
        _ = try await AppLaunch.run(dataDirectory: data)
        for _ in 0 ..< warmLaunches {
            try await result.warm.append(AppLaunch.run(dataDirectory: data))
        }
        measurements = result
        return result
    }
}

/// What the launches and the store checks measured, in milliseconds.
struct LaunchMeasurements {
    var launches: [AppLaunch] = []
    var warmUp: [AppLaunch] = []
    var warm: [AppLaunch] = []
    let itemCount: Int
    let databaseBytes: Int64
    let blobBytes: Int64
    /// `HistoryStore.openOnDisk` on the just-built fixture: the launch's
    /// `integrity_check`, migrations, orphan sweep and permission checks.
    let openStore: Double
    /// `PRAGMA integrity_check` and `PRAGMA quick_check` on the fixture's own file
    /// (in the file cache, median of 3) and each once on a fresh clone (not cached).
    let integrityCheck: Double
    let quickCheck: Double
    let integrityCheckCold: Double
    let quickCheckCold: Double

    static func storeChecks(_ fixture: ColdStartFixture) async throws -> LaunchMeasurements {
        let sizes = fixture.sizes()
        let begin = ContinuousClock.now
        let store = try await HistoryStore.openOnDisk(paths: fixture.directory.paths)
        let openStore = PerfStatistics.milliseconds(ContinuousClock.now - begin)
        try await store.close()
        let path = fixture.directory.paths.databaseURL.path
        let integrity = try await (0 ..< 3).asyncMap { _ in try await check("integrity_check", path) }
        let quick = try await (0 ..< 3).asyncMap { _ in try await check("quick_check", path) }
        return try await LaunchMeasurements(
            itemCount: fixture.itemCount,
            databaseBytes: sizes.database,
            blobBytes: sizes.blobs,
            openStore: openStore,
            integrityCheck: PerfStatistics.median(integrity) ?? 0,
            quickCheck: PerfStatistics.median(quick) ?? 0,
            integrityCheckCold: coldCheck("integrity_check", fixture),
            quickCheckCold: coldCheck("quick_check", fixture)
        )
    }

    /// The pragma on a fresh clone of the fixture, whose pages aren't cached.
    private static func coldCheck(_ pragma: String, _ fixture: ColdStartFixture) async throws -> Double {
        let work = try TempDataDirectory()
        defer { work.remove() }
        let data = work.url.appendingPathComponent("data", isDirectory: true)
        try fixture.copy(to: data)
        return try await check(pragma, AppPaths.rooted(at: data).databaseURL.path)
    }

    /// Times `PRAGMA <pragma>` through a read-only connection; it must report "ok".
    private static func check(_ pragma: String, _ path: String) async throws -> Double {
        var configuration = Configuration()
        configuration.readonly = true
        let queue = try DatabaseQueue(path: path, configuration: configuration)
        defer { try? queue.close() }
        let start = ContinuousClock.now
        let report = try await queue.read { try String.fetchAll($0, sql: "PRAGMA \(pragma)") }
        let elapsed = PerfStatistics.milliseconds(ContinuousClock.now - start)
        XCTAssertEqual(report, ["ok"], "\(pragma) on the fixture")
        return elapsed
    }

    /// Median and maximum from the process start and of the signpost alone, the
    /// time before `main`, and the warm-up launch.
    @MainActor
    func report(_ fromExec: [Double], signpost: [Double]) -> [(String, String)] {
        [
            ("launches", "\(fromExec.count)"),
            ("median_ms", PerfReport.format(PerfStatistics.median(fromExec) ?? 0)),
            ("max_ms", PerfReport.format(fromExec.max() ?? 0)),
            ("signpost_median_ms", PerfReport.format(PerfStatistics.median(signpost) ?? 0)),
            ("before_main_median_ms", PerfReport.format(PerfStatistics.median(launches.map(\.beforeMain)) ?? 0)),
            (
                "warmup_status_popup_ms",
                warmUp.map { "\(PerfReport.format($0.statusItem))/\(PerfReport.format($0.firstPopup))" }
                    .joined(separator: ",")
            ),
        ]
    }

    /// When the popup first listed the history (not an NFR-19 budget; reported), and
    /// the store's checks on the fixture.
    @MainActor
    func historyReport() -> [(String, String)] {
        [
            ("cold_median_ms", PerfReport.format(PerfStatistics.median(launches.map(\.historyShown)) ?? 0)),
            ("cold_max_ms", PerfReport.format(launches.map(\.historyShown).max() ?? 0)),
            ("warm_median_ms", PerfReport.format(PerfStatistics.median(warm.map(\.historyShown)) ?? 0)),
            ("warm_first_popup_median_ms", PerfReport.format(PerfStatistics.median(warm.map(\.firstPopup)) ?? 0)),
            ("integrity_check_ms", PerfReport.format(integrityCheck)),
            ("integrity_check_cold_ms", PerfReport.format(integrityCheckCold)),
            ("quick_check_ms", PerfReport.format(quickCheck)),
            ("quick_check_cold_ms", PerfReport.format(quickCheckCold)),
            ("open_store_ms", PerfReport.format(openStore)),
            ("database_mb", PerfReport.format(Double(databaseBytes) / 1_048_576)),
            ("blobs_mb", PerfReport.format(Double(blobBytes) / 1_048_576)),
            ("items", "\(itemCount)"),
        ]
    }
}

/// One launch of the app, read from its signpost log. Times in milliseconds since
/// the kernel started the process.
struct AppLaunch {
    /// When `main` began the launch intervals.
    let beforeMain: Double
    /// When the status item existed, and the first popup's first commit.
    let statusItem: Double
    let firstPopup: Double
    /// The same, as the signposts measure them (from `main`).
    let statusItemSignpost: Double
    let firstPopupSignpost: Double
    /// The first commit of the popup listing the history.
    let historyShown: Double

    static let timeout: TimeInterval = 60

    /// A launch on a fresh clone of `fixture`.
    @MainActor
    static func run(fixture: ColdStartFixture) async throws -> AppLaunch {
        let work = try TempDataDirectory()
        defer { work.remove() }
        let data = work.url.appendingPathComponent("data", isDirectory: true)
        try fixture.copy(to: data)
        return try await run(dataDirectory: data)
    }

    /// A launch on `dataDirectory` (a temporary directory).
    @MainActor
    static func run(dataDirectory: URL) async throws -> AppLaunch {
        let work = try TempDataDirectory()
        defer { work.remove() }
        let log = work.url.appendingPathComponent("launch-signposts.log")
        let pasteboardName = NSPasteboard.Name("com.clipany.app.perftests.launch.\(UUID().uuidString)")
        defer { NSPasteboard(name: pasteboardName).releaseGlobally() }

        let process = Process()
        process.executableURL = try XCTUnwrap(Bundle.main.executableURL, "the test host is the built app")
        process.arguments = [
            "-ClipAnyUITestMode", "YES", "-ClipAnyOpenPopupOnLaunch", "YES", "-historySize", "9999",
        ]
        process.environment = [
            "HOME": NSHomeDirectory(),
            "USER": NSUserName(),
            "LOGNAME": NSUserName(),
            "TMPDIR": NSTemporaryDirectory(),
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "CLIPANY_DATA_DIR": dataDirectory.path,
            "CLIPANY_PASTEBOARD_NAME": pasteboardName.rawValue,
            "CLIPANY_LAUNCH_SIGNPOST_LOG": log.path,
            "LLVM_PROFILE_FILE": work.url.appendingPathComponent("app-%p.profraw").path,
        ]
        process.currentDirectoryURL = work.url
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        defer { stop(process) }

        let deadline = Date().addingTimeInterval(timeout)
        var lines: [String] = []
        while Date() < deadline, process.isRunning {
            lines = (try? String(contentsOf: log, encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
            if lines.contains(where: { $0.hasPrefix("mark historyShown") }) {
                break
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        return try parse(lines)
    }

    /// `exec <ms>`, `<interval> <begin|end> <ms>` and `mark <name> <ms>` lines.
    static func parse(_ lines: [String]) throws -> AppLaunch {
        var values: [String: Double] = [:]
        for line in lines {
            let words = line.split(separator: " ").map(String.init)
            if words.count == 2 {
                values[words[0]] = Double(words[1])
            } else if words.count == 3 {
                values["\(words[0]).\(words[1])"] = Double(words[2])
            }
        }
        func value(_ key: String) throws -> Double {
            try XCTUnwrap(values[key], "the launch logged \(key) (log: \(lines))")
        }
        return try AppLaunch(
            beforeMain: value("exec"),
            statusItem: value("launchToStatusItem.end"),
            firstPopup: value("launchToFirstPopup.end"),
            statusItemSignpost: value("launchToStatusItem.end") - value("launchToStatusItem.begin"),
            firstPopupSignpost: value("launchToFirstPopup.end") - value("launchToFirstPopup.begin"),
            historyShown: value("mark.historyShown")
        )
    }

    /// Ends the launched app: SIGTERM, then SIGKILL to its own PID if it lingers.
    private static func stop(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        let deadline = Date().addingTimeInterval(5)
        while process.isRunning, Date() < deadline {
            usleep(10000)
        }
        if process.isRunning {
            kill(process.processIdentifier, SIGKILL)
            process.waitUntilExit()
        }
    }
}

extension Range<Int> {
    /// `map` with an async transform, in order.
    func asyncMap<T>(_ transform: (Int) async throws -> T) async rethrows -> [T] {
        var results: [T] = []
        for element in self {
            try await results.append(transform(element))
        }
        return results
    }
}
