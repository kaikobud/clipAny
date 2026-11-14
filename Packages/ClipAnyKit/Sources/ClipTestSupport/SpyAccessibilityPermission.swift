import ClipShared

/// A scriptable `AccessibilityPermissionProviding` (architecture §11, ADR-0014 §6).
///
/// ``isTrusted`` is a settable flag; every read is counted. Prompt requests are
/// logged by reason and never reach the system.
@MainActor
public final class SpyAccessibilityPermission: AccessibilityPermissionProviding {
    public var trusted: Bool
    public private(set) var trustReadCount = 0
    public private(set) var promptRequests: [AccessibilityPromptReason] = []

    public init(trusted: Bool = false) {
        self.trusted = trusted
    }

    public var isTrusted: Bool {
        trustReadCount += 1
        return trusted
    }

    public func requestSystemPrompt(reason: AccessibilityPromptReason) {
        promptRequests.append(reason)
    }

    /// The number of prompt requests with `reason`.
    public func promptCount(for reason: AccessibilityPromptReason) -> Int {
        promptRequests.count { $0 == reason }
    }
}
