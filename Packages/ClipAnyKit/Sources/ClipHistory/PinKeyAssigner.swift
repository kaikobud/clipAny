import ClipShared

/// Chooses a new pin's shortcut key (F-28, interpretation I-07): a random key from
/// ``PinKey/allowed`` that no other pin uses. A, V, W, Z and digits are never in
/// that set (F-28 AC2). When every allowed key is taken the pin gets none.
///
/// The randomness is injectable, so tests can pick deterministically.
public struct PinKeyAssigner: Sendable {
    /// Returns an index in `0 ..< count` (`count` > 0).
    public typealias RandomIndex = @Sendable (_ count: Int) -> Int

    private let randomIndex: RandomIndex

    public init(randomIndex: @escaping RandomIndex = { Int.random(in: 0 ..< $0) }) {
        self.randomIndex = randomIndex
    }

    /// A random allowed key outside `used`, or `nil` (None) when there is none left.
    public func key(avoiding used: Set<PinKey>) -> PinKey? {
        let free = PinKey.allowed.filter { !used.contains($0) }
        guard !free.isEmpty else { return nil }
        return free[min(max(randomIndex(free.count), 0), free.count - 1)]
    }
}
