import ClipMenuBar
import Testing

struct ClipMenuBarSmokeTests {
    @Test func testModuleLoads() {
        #expect(ClipMenuBarModule.name == "ClipMenuBar")
    }
}
