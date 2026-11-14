import ApplicationServices
import ClipShared
import os

/// The **only** place that may show the system Accessibility (TCC) prompt (ADR-0014).
///
/// The SwiftLint rule `ax_prompt_single_site` fails the build if
/// `AXIsProcessTrustedWithOptions` or `kAXTrustedCheckOptionPrompt` appears in any
/// other file. Callers go through `AccessibilityPermission.requestSystemPrompt(reason:)`,
/// whose `reason` is a closed enum of the two user actions that may prompt:
/// turning on "Paste automatically" and clicking "Grant access…" (NFR-12).
@MainActor
public struct AccessibilityPrompter {
    /// `AXIsProcessTrustedWithOptions`, injected so tests can see the options without prompting.
    public typealias PromptFunction = @MainActor (_ options: CFDictionary) -> Bool

    /// The options key that makes the trust check show the prompt. Its documented
    /// value is `"AXTrustedCheckOptionPrompt"`; the string is used rather than the
    /// imported `kAXTrustedCheckOptionPrompt`, a mutable C global that Swift 6 strict
    /// concurrency rejects.
    public static let promptOptionKey = "AXTrustedCheckOptionPrompt"

    private let promptFunction: PromptFunction
    private let logger = Log.logger(.permissions)

    public init(promptFunction: @escaping PromptFunction = { AXIsProcessTrustedWithOptions($0) }) {
        self.promptFunction = promptFunction
    }

    /// Asks macOS to show the Accessibility prompt (if the app isn't trusted yet).
    public func prompt(reason: AccessibilityPromptReason) {
        logger.notice("showing the Accessibility prompt (reason: \(String(describing: reason), privacy: .public))")
        let options = [Self.promptOptionKey: true] as CFDictionary
        _ = promptFunction(options)
    }
}
