import ClipSettings
import Testing

struct ClipSettingsSmokeTests {
    @Test func testModuleLoads() {
        #expect(ClipSettingsModule.name == "ClipSettings")
    }
}
