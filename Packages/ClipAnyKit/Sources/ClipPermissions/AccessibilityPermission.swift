import ApplicationServices
import ClipShared

/// Accessibility trust for synthetic ⌘V (ADR-0014, NFR-12).
///
/// ``isTrusted`` uses `AXIsProcessTrusted()`, which takes no options and **never
/// prompts**. The prompt is only ever shown by ``requestSystemPrompt(reason:)``,
/// which delegates to the single prompt site, `AccessibilityPrompter`.
@MainActor
public final class AccessibilityPermission: AccessibilityPermissionProviding {
    /// `AXIsProcessTrusted`, injected so tests can flip trust.
    public typealias TrustFunction = @MainActor () -> Bool

    private let prompter: AccessibilityPrompter
    private let isTrustedFunction: TrustFunction
    private let clock: any Clock<Duration>

    public init(
        prompter: AccessibilityPrompter = AccessibilityPrompter(),
        isTrustedFunction: @escaping TrustFunction = { AXIsProcessTrusted() },
        clock: any Clock<Duration> = ContinuousClock()
    ) {
        self.prompter = prompter
        self.isTrustedFunction = isTrustedFunction
        self.clock = clock
    }

    /// Whether clipAny may post keyboard events. Never prompts.
    public var isTrusted: Bool {
        isTrustedFunction()
    }

    /// Shows the system prompt. Only for the two user actions in `AccessibilityPromptReason`.
    public func requestSystemPrompt(reason: AccessibilityPromptReason) {
        prompter.prompt(reason: reason)
    }

    /// The trust state now, then each change, checked every `pollEvery` (without
    /// prompting) until `timeout` has passed or the consumer stops listening.
    /// The explanation sheet uses it to show "Access granted" (ADR-0014 §4).
    public func trustChanges(pollEvery: Duration, timeout: Duration) -> AsyncStream<Bool> {
        let clock = clock
        return AsyncStream { continuation in
            let task = Task { @MainActor [weak self] in
                guard let self else {
                    continuation.finish()
                    return
                }
                var last = isTrusted
                continuation.yield(last)
                var elapsed = Duration.zero
                while elapsed < timeout, !Task.isCancelled {
                    let step = min(pollEvery, timeout - elapsed)
                    do {
                        try await clock.sleep(for: step)
                    } catch {
                        break
                    }
                    elapsed += step
                    let current = isTrusted
                    if current != last {
                        last = current
                        continuation.yield(current)
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
