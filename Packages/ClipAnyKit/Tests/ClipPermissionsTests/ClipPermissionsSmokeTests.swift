import ClipPermissions
import Testing

struct ClipPermissionsSmokeTests {
    @Test func testModuleLoads() {
        #expect(ClipPermissionsModule.name == "ClipPermissions")
    }
}
