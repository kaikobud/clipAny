import ClipUpdates
import Testing

struct ClipUpdatesSmokeTests {
    @Test func testModuleLoads() {
        #expect(ClipUpdatesModule.name == "ClipUpdates")
    }
}
