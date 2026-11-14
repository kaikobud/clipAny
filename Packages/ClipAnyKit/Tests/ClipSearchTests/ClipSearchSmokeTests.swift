import ClipSearch
import Testing

struct ClipSearchSmokeTests {
    @Test func testModuleLoads() {
        #expect(ClipSearchModule.name == "ClipSearch")
    }
}
