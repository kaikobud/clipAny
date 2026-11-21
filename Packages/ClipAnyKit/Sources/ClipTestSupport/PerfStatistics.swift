import Foundation

/// Summary statistics for performance samples (architecture §10–11).
public enum PerfStatistics {
    /// The median (the mean of the two middle values for an even count); `nil` when empty.
    public static func median(_ samples: [Double]) -> Double? {
        guard !samples.isEmpty else { return nil }
        let sorted = samples.sorted()
        let middle = sorted.count / 2
        return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
    }

    /// The `percent` percentile by the nearest-rank method (p95 of 200 samples is the
    /// 190th smallest); `nil` when empty.
    public static func percentile(_ percent: Double, of samples: [Double]) -> Double? {
        guard !samples.isEmpty else { return nil }
        let sorted = samples.sorted()
        let rank = Int((percent / 100 * Double(sorted.count)).rounded(.up))
        return sorted[min(max(rank, 1), sorted.count) - 1]
    }

    /// Milliseconds in `duration`.
    public static func milliseconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) * 1000 + Double(parts.attoseconds) / 1e15
    }
}

/// The performance settings read from the environment (architecture §11, ADR-0012 §8).
public enum PerfEnvironment {
    /// Scales every NFR budget: 1.0 (the real budget) unless set; CI uses 1.5.
    public static let multiplierKey = "PERF_BUDGET_MULTIPLIER"
    /// The idle-CPU measurement window in seconds (NFR-03): 60 by default, 600 nightly.
    public static let idleCPUSecondsKey = "IDLE_CPU_SECONDS"
    /// Set by `make perf`: the package's timing tests run only then, never in the
    /// coverage-instrumented `swift test` of `make ci`.
    public static let enabledKey = "CLIPANY_PERF"

    /// `PERF_BUDGET_MULTIPLIER`, or 1.0 when unset. A value that isn't a positive
    /// number is refused (`nil`), so a typo can't silently change a budget.
    public static func multiplier(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> Double? {
        positive(environment[multiplierKey], default: 1.0)
    }

    /// `IDLE_CPU_SECONDS`, or 60 when unset; `nil` when not a positive number.
    public static func idleCPUSeconds(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> Double? {
        positive(environment[idleCPUSecondsKey], default: 60)
    }

    /// Whether `CLIPANY_PERF=1`.
    public static func isEnabled(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        environment[enabledKey] == "1"
    }

    private static func positive(_ raw: String?, default value: Double) -> Double? {
        guard let raw, !raw.isEmpty else { return value }
        guard let parsed = Double(raw), parsed.isFinite, parsed > 0 else { return nil }
        return parsed
    }
}
