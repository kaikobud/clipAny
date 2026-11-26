# ADR-0014: The Accessibility (TCC) prompt is triggered only by two explicit user actions

- **Status:** Accepted, 2026-11-14
- **Note, 2026-11-26:** [ADR-0015](0015-mac-app-store-distribution.md) replaces `AXIsProcessTrusted` and `AXIsProcessTrustedWithOptions` with `CGPreflightPostEventAccess` and `CGRequestPostEventAccess` in both builds (T-107). The rule of this ADR stays: the prompt comes only from the two explicit user actions, from one call site.
- **Requirements weighed:** NFR-12, F-22 AC2, F-24 AC3 / AC4, EC-29.

## Context

macOS shows the system Accessibility prompt whenever a process calls `AXIsProcessTrustedWithOptions` with `kAXTrustedCheckOptionPrompt: true`. It can also show it when a process posts a `CGEvent` for the first time without trust. Requirements allow the prompt in exactly two cases:
- **(a)** the user turns on "Paste automatically", and clipAny shows an explanation;
- **(b)** the user clicks "Grant access…" in clipAny's own explanation sheet, shown after a paste action fails for lack of permission.

Launch, copy, select (↩), delete and every other flow must never trigger it.

## Decision

1. **One prompt site.** `AccessibilityPrompter.requestSystemPrompt(reason:)` in `Sources/ClipPermissions/AccessibilityPrompter.swift` is the **only** place that may call `AXIsProcessTrustedWithOptions`. Its parameter is a closed enum:
   ```swift
   public enum AccessibilityPromptReason: Sendable, Equatable {
       case userEnabledAutoPaste        // (a) F-24 AC3
       case userClickedGrantAccess      // (b) F-22 AC2
   }
   ```
   The SwiftLint custom rule `ax_prompt_single_site` fails lint if `AXIsProcessTrustedWithOptions` or `kAXTrustedCheckOptionPrompt` appears in any other file.
2. **Checking never prompts.** `AccessibilityPermission.isTrusted` uses `AXIsProcessTrusted()`, which takes no options and never prompts.
3. **Never post without trust.** `Paster` checks `isTrusted` **before** creating any `CGEvent`. If untrusted:
   - the item has already been written to the pasteboard (copy always happens first);
   - no event is posted (posting untrusted could itself surface the system prompt);
   - the result is `.copiedNeedsAccessibility`.
4. **Explanation sheet.** On `.copiedNeedsAccessibility`, the App shows `AccessibilityExplainerWindow`, a small activating window that:
   - explains why the permission is needed;
   - has "Grant access…" (calls the prompter with `.userClickedGrantAccess`) and "Not now";
   - polls `isTrusted` every 1 s for up to 120 s while open, and updates to "Access granted" when it flips.
   - It applies to ⌥↩, ⌥n, ⌥⇧↩, paste-previous (F-10), and ↩ with auto-paste on when access was revoked (EC-29).
5. **Auto-paste toggle.** Turning "Paste automatically" on when untrusted:
   - shows an inline explanation in Settings › General;
   - calls the prompter with `.userEnabledAutoPaste`;
   - keeps the toggle on, because the role swap is still valid and the explainer sheet handles later failures.
6. **Spy-based tests (T-039).** `SpyAccessibilityPermission` (in `ClipTestSupport`) counts `requestSystemPrompt` calls by reason. The policy tests drive the composition root through launch → copy → select (↩) → delete → ⌥↩ without trust and assert **zero** prompt calls, until the simulated "Grant access…" click or the auto-paste toggle.

## Alternatives considered

- **Prompt at first launch (onboarding):** violates NFR-12. Rejected.
- **Prompt on first ⌥↩ directly:** violates F-22 AC2, which requires our sheet first. Rejected.

## Consequences

- One auditable file, a lint guard and spy tests make the rule hard to break by accident.
- Users who never use paste never see a permission request.
