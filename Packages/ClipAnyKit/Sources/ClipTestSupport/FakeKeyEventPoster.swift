import ClipShared
import os

/// Records posted key strokes instead of creating any `CGEvent` (architecture §11).
public final class FakeKeyEventPoster: KeyEventPosting, Sendable {
    private struct State {
        var strokes: [KeyStroke] = []
        var failure: (any Error & Sendable)?
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    public init() {}

    /// Every stroke `post(_:)` received, in order.
    public var strokes: [KeyStroke] {
        state.withLock { $0.strokes }
    }

    /// Makes the following `post(_:)` calls throw `error` (`nil` restores success).
    public func fail(with error: (any Error & Sendable)?) {
        state.withLock { $0.failure = error }
    }

    public func post(_ stroke: KeyStroke) throws {
        let failure: (any Error & Sendable)? = state.withLock { state in
            state.strokes.append(stroke)
            return state.failure
        }
        if let failure {
            throw failure
        }
    }
}
