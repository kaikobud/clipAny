import ClipPaster
import Testing

struct ClipPasterSmokeTests {
    @Test func testModuleLoads() {
        #expect(ClipPasterModule.name == "ClipPaster")
    }
}
