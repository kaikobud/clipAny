import ClipShared
import Testing
@testable import ClipHistory

/// F-28, I-07: a new pin's key is a random allowed key that no pin uses.
struct PinKeyAssignerTests {
    private static func key(_ raw: String) throws -> PinKey {
        try #require(PinKey(rawValue: raw))
    }

    /// The injected randomness picks among the free keys only, in `PinKey.allowed` order.
    @Test func testAssignsRandomUnusedAllowedKey() throws {
        let used: Set = try [Self.key("B"), Self.key("C")]
        let keyD = try Self.key("D")
        let backslash = try Self.key("\\")
        let first = PinKeyAssigner { _ in 0 }
        let last = PinKeyAssigner { $0 - 1 }
        #expect(first.key(avoiding: used) == keyD)
        #expect(last.key(avoiding: used) == backslash)
        // The randomness sees how many keys are free.
        let counted = PinKeyAssigner { count in
            #expect(count == PinKey.allowed.count - 2)
            return 0
        }
        _ = counted.key(avoiding: used)
        // An out-of-range answer is clamped, never a crash.
        #expect(PinKeyAssigner { _ in 999 }.key(avoiding: used) == backslash)
        #expect(PinKeyAssigner { _ in -5 }.key(avoiding: used) == keyD)

        // The default is random: over many picks, more than one key, never a used one.
        let assigner = PinKeyAssigner()
        let picks = (0 ..< 200).compactMap { _ in assigner.key(avoiding: used) }
        #expect(picks.count == 200)
        #expect(picks.allSatisfy { !used.contains($0) && PinKey.allowed.contains($0) })
        #expect(Set(picks).count > 1)
    }

    /// F-28 AC2: A, V, W, Z and digits are never assigned, whatever the randomness picks.
    @Test func testNeverAssignsAVWZ() {
        let forbidden = Set(["A", "V", "W", "Z"] + (0 ... 9).map(String.init))
        for index in 0 ..< PinKey.allowed.count {
            let assigner = PinKeyAssigner { _ in index }
            let picked = assigner.key(avoiding: [])
            #expect(picked.map { !forbidden.contains($0.rawValue) } == true)
        }
        let assigned = Set((0 ..< PinKey.allowed.count).compactMap { index in PinKeyAssigner { _ in index }.key(avoiding: []) })
        #expect(assigned == Set(PinKey.allowed))
        #expect(assigned.count == 31)
    }

    /// With every allowed key in use the pin gets None, from the assigner and the store.
    @Test func testExhaustedKeysAssignNone() async throws {
        #expect(PinKeyAssigner().key(avoiding: Set(PinKey.allowed)) == nil)

        let store = try HistoryStore.inMemory()
        let ids = try await Fixtures.recordTexts(store, count: PinKey.allowed.count + 1)
        var keys: [PinKey?] = []
        for id in ids {
            try await keys.append(store.pin(id))
        }
        #expect(keys.prefix(PinKey.allowed.count).compactMap(\.self).count == PinKey.allowed.count)
        #expect(Set(keys.compactMap(\.self)) == Set(PinKey.allowed))
        #expect(keys.last == .some(nil), "the 32nd pin gets None")
        let summaries = try await store.summaries(sort: .lastCopied)
        let allPinned = summaries.allSatisfy(\.isPinned)
        #expect(allPinned)
        #expect(summaries.last?.pinKey == nil)
    }
}
