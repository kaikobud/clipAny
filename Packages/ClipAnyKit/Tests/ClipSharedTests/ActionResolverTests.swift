import ClipShared
import Testing

struct ActionResolverTests {
    private func action(_ gesture: SelectGesture, autoPaste: Bool = false, alwaysPlain: Bool = false) -> PasteAction {
        ActionResolver.action(for: gesture, autoPaste: autoPaste, alwaysPlain: alwaysPlain)
    }

    /// F-21, F-22, F-23 AC1: ↩ copies, ⌥↩ pastes, ⌥⇧↩ pastes plain.
    @Test func testDefaultRoles() {
        #expect(action(.primary) == .copy)
        #expect(action(.alternate) == .paste)
        #expect(action(.plain) == .pastePlain)
    }

    /// F-24 AC1, AC2: with "Paste automatically" on, ↩ pastes and ⌥↩ only copies.
    @Test func testRoleSwapWhenAutoPasteOn() {
        #expect(action(.primary, autoPaste: true) == .paste)
        #expect(action(.alternate, autoPaste: true) == .copy)
        #expect(action(.plain, autoPaste: true) == .pastePlain)
    }

    /// F-23 AC3: "Always paste without formatting" makes every paste plain; copies stay copies.
    @Test func testAlwaysPlainMakesPastePlain() {
        #expect(action(.alternate, alwaysPlain: true) == .pastePlain)
        #expect(action(.primary, alwaysPlain: true) == .copy)
        #expect(action(.primary, autoPaste: true, alwaysPlain: true) == .pastePlain)
        #expect(action(.alternate, autoPaste: true, alwaysPlain: true) == .copy)
        #expect(action(.plain, alwaysPlain: true) == .pastePlain)
    }
}
