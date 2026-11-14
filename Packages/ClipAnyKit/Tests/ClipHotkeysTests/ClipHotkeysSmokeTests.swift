import ClipHotkeys
import Testing

struct ClipHotkeysSmokeTests {
    @Test func testModuleLoads() {
        #expect(ClipHotkeysModule.name == "ClipHotkeys")
    }
}
