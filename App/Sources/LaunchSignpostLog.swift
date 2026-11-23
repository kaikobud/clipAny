#if DEBUG
    import ClipShared
    import Darwin
    import Foundation

    /// DEBUG UI-test mode only (NFR-19, ADR-0012 §9): with `CLIPANY_LAUNCH_SIGNPOST_LOG`
    /// set, the launch intervals' begins and ends, and named launch milestones, are
    /// also appended to that file, so `StartupPerformanceTests` can read the signposts
    /// of an app it launched. No item content is ever written.
    ///
    /// Every time is in milliseconds since the kernel started the process:
    /// - `exec <ms>`: when `main` set up the log (written once, by ``start()``);
    /// - `<interval> <begin|end> <ms>`: a `PerfSignposter` event;
    /// - `mark <name> <ms>`: a milestone (``mark(_:)``);
    /// - `value <name> <n>`: a number that is not a time (``value(_:_:)``).
    struct LaunchSignpostLog: Sendable {
        static let environmentKey = "CLIPANY_LAUNCH_SIGNPOST_LOG"

        let url: URL
        /// When this log was made, and how long after the process started that was.
        private let reference: ContinuousClock.Instant
        private let referenceSinceExec: Double

        /// The log, or `nil` outside UI-test mode, without the variable, or when the
        /// process start time can't be read.
        static func current(
            arguments: [String] = ProcessInfo.processInfo.arguments,
            environment: [String: String] = ProcessInfo.processInfo.environment
        ) -> LaunchSignpostLog? {
            guard UITestLaunchOptions(arguments: arguments, environment: environment).isEnabled,
                  let path = environment[environmentKey], !path.isEmpty,
                  let start = processStart() else { return nil }
            return LaunchSignpostLog(
                url: URL(fileURLWithPath: path),
                reference: .now,
                referenceSinceExec: Date().timeIntervalSince(start) * 1000
            )
        }

        /// Writes the `exec` line: how long before this point in `main` the process started.
        func start() {
            append("exec \(Self.format(referenceSinceExec))")
        }

        /// A signposter for `LaunchSignposts` that also reports to this log.
        func signposter() -> PerfSignposter {
            PerfSignposter { event in record(event) }
        }

        func record(_ event: PerfSignpostEvent) {
            append("\(event.interval.rawValue) \(event.phase == .begin ? "begin" : "end") \(Self.format(sinceExec(event.time)))")
        }

        func mark(_ name: String) {
            append("mark \(name) \(Self.format(sinceExec(.now)))")
        }

        func value(_ name: String, _ number: Int) {
            append("value \(name) \(number)")
        }

        private func sinceExec(_ time: ContinuousClock.Instant) -> Double {
            let parts = (time - reference).components
            return referenceSinceExec + Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15
        }

        private static func format(_ milliseconds: Double) -> String {
            String(format: "%.3f", milliseconds)
        }

        private func append(_ line: String) {
            let data = Data((line + "\n").utf8)
            if let handle = try? FileHandle(forWritingTo: url) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
                try? handle.close()
            } else {
                FileManager.default.createFile(atPath: url.path, contents: data)
            }
        }

        /// When the kernel started this process.
        static func processStart() -> Date? {
            var info = kinfo_proc()
            var size = MemoryLayout<kinfo_proc>.stride
            var name: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
            guard sysctl(&name, u_int(name.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
            let start = info.kp_proc.p_starttime
            return Date(timeIntervalSince1970: Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000)
        }
    }
#endif
