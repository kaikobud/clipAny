import ClipShared
import ClipTestSupport
import Testing

struct ClipSharedSmokeTests {
    @Test func testModuleLoads() {
        #expect(ClipSharedModule.name == "ClipShared")
    }

    @Test func testTestSupportModuleLoads() {
        #expect(ClipTestSupportModule.name == "ClipTestSupport")
    }
}
