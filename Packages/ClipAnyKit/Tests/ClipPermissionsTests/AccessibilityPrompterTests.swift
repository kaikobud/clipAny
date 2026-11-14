import ClipShared
import Foundation
import Testing
@testable import ClipPermissions

@MainActor
struct AccessibilityPrompterTests {
    /// The prompt site passes `AXTrustedCheckOptionPrompt: true` (ADR-0014 §1).
    @Test func testPromptPassesPromptOptionTrue() throws {
        var received: [[String: Any]] = []
        let prompter = AccessibilityPrompter { options in
            received.append(options as? [String: Any] ?? [:])
            return false
        }

        prompter.prompt(reason: .userClickedGrantAccess)

        #expect(received.count == 1)
        let options = try #require(received.first)
        #expect(options.count == 1)
        #expect(options["AXTrustedCheckOptionPrompt"] as? Bool == true)
        #expect(AccessibilityPrompter.promptOptionKey == "AXTrustedCheckOptionPrompt")
    }

    @Test func testEachReasonPromptsOnce() {
        var calls = 0
        let prompter = AccessibilityPrompter { _ in
            calls += 1
            return false
        }

        prompter.prompt(reason: .userEnabledAutoPaste)
        prompter.prompt(reason: .userClickedGrantAccess)

        #expect(calls == 2)
    }
}
