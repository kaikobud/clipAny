import ClipShared
import os

/// Puts an item on the pasteboard and, when permitted, pastes it (architecture §3.7).
@MainActor
public protocol Pasting: AnyObject {
    func perform(_ action: PasteAction, content: ClipContent) async -> PasteOutcome
    /// Abandons a paste that is still waiting for its post delay.
    func cancelPendingPaste()
}

/// Copy, paste and plain paste (F-21, F-22, F-23, F-24).
///
/// Sequence: write the content (plain text and file URLs only for `.pastePlain`),
/// then for a paste check Accessibility trust **before** any key event exists
/// (ADR-0014 §3), wait `postDelay` so the popup can order out, check trust again
/// and post ⌘V with the layout-aware key code (EC-22).
@MainActor
public final class Paster: Pasting {
    private let pasteboard: any PasteboardWriting
    private let accessibility: any AccessibilityPermissionProviding
    private let poster: any KeyEventPosting
    private let keyCodes: any KeyCodeResolving
    private let clock: any Clock<Duration>
    private let postDelay: Duration
    private let logger = Log.logger(.paster)
    private var pendingDelay: (id: Int, task: Task<Void, any Error>)?
    private var nextDelayID = 0

    public init(
        pasteboard: any PasteboardWriting,
        accessibility: any AccessibilityPermissionProviding,
        poster: any KeyEventPosting,
        keyCodes: any KeyCodeResolving,
        clock: any Clock<Duration>,
        postDelay: Duration = .milliseconds(40)
    ) {
        self.pasteboard = pasteboard
        self.accessibility = accessibility
        self.poster = poster
        self.keyCodes = keyCodes
        self.clock = clock
        self.postDelay = postDelay
    }

    public func perform(_ action: PasteAction, content: ClipContent) async -> PasteOutcome {
        // A newer action supersedes a paste still waiting to post.
        cancelPendingPaste()
        let mode: PasteboardWriteMode = action == .pastePlain ? .plainTextKeepingFiles : .full
        _ = await pasteboard.write(content, mode: mode)
        guard action != .copy else { return .copied }
        guard accessibility.isTrusted else {
            logger.info("paste of item \(content.id.rawValue, privacy: .public) copied only: not trusted for Accessibility")
            return .copiedNeedsAccessibility
        }
        guard await waitForPostDelay() else {
            logger.info("paste of item \(content.id.rawValue, privacy: .public) abandoned during the post delay")
            return .copied
        }
        // Trust can be revoked at any time (EC-29): check again right before posting.
        guard accessibility.isTrusted else { return .copiedNeedsAccessibility }
        let stroke = KeyStroke(keyCode: keyCodes.keyCodeTypingV(), command: true)
        do {
            try poster.post(stroke)
        } catch {
            logger.error("posting ⌘V failed: \(String(describing: error), privacy: .public)")
            return .copied
        }
        return .pasted
    }

    public func cancelPendingPaste() {
        pendingDelay?.task.cancel()
        pendingDelay = nil
    }

    /// Sleeps for `postDelay`; `false` when cancelled (by ``cancelPendingPaste()``, a
    /// newer action, or the caller's task).
    private func waitForPostDelay() async -> Bool {
        let clock = clock
        let delay = postDelay
        let task = Task { try await clock.sleep(for: delay) }
        nextDelayID += 1
        let id = nextDelayID
        pendingDelay = (id, task)
        defer {
            if pendingDelay?.id == id {
                pendingDelay = nil
            }
        }
        do {
            try await withTaskCancellationHandler {
                try await task.value
            } onCancel: {
                task.cancel()
            }
            return true
        } catch {
            return false
        }
    }
}
