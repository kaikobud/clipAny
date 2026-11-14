import ClipSettingsUI
import Testing

struct ClipSettingsUISmokeTests {
    @Test func testModuleLoads() {
        #expect(ClipSettingsUIModule.name == "ClipSettingsUI")
    }
}
