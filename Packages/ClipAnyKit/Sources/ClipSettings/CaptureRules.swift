import ClipShared
import Foundation

/// Capture rules for `ClipMonitor` (the `CaptureRules` type itself is in ClipShared,
/// because ClipMonitor may only depend on ClipShared, ADR-0002).
public extension SettingsStore {
    /// A `Sendable` snapshot of everything `ClipMonitor` needs.
    var captureRules: CaptureRules {
        // "Ignore copies from other devices" adds the Universal Clipboard type to
        // `ignoredTypes` (F-61); `CaptureRules` does that from the flag.
        CaptureRules(
            saveText: saveText,
            saveImages: saveImages,
            saveFiles: saveFiles,
            ignoredApps: Set(ignoredApps),
            appFilterMode: appFilterMode,
            ignoredTypes: Set(ignoredTypes),
            ignoreRemoteDevices: ignoreRemoteDevices,
            ignoredRegexes: ignoredRegexes,
            maxItemBytes: Int64(maxItemSizeMB) * 1_048_576,
            oversizeBehaviour: oversizeBehaviour,
            checkInterval: .milliseconds(checkIntervalMs),
            retention: RetentionPolicy(historyLimit: historySize, sort: sortOrder)
        )
    }

    /// Emits the current rules, then the new rules after every change that alters them.
    /// Only the newest value is buffered.
    func captureRulesStream() -> AsyncStream<CaptureRules> {
        let (stream, continuation) = AsyncStream.makeStream(of: CaptureRules.self, bufferingPolicy: .bufferingNewest(1))
        let id = UUID()
        ruleContinuations[id] = continuation
        let rules = captureRules
        publishedRules = rules
        continuation.yield(rules)
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in
                self?.ruleContinuations[id] = nil
            }
        }
        return stream
    }
}
