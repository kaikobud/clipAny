import ClipHistory
import Testing

struct ClipHistorySmokeTests {
    @Test func testModuleLoads() {
        #expect(ClipHistoryModule.name == "ClipHistory")
    }
}
