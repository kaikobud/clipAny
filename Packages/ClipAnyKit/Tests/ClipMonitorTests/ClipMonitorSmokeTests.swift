import ClipMonitor
import Testing

struct ClipMonitorSmokeTests {
    @Test func testModuleLoads() {
        #expect(ClipMonitorModule.name == "ClipMonitor")
    }
}
