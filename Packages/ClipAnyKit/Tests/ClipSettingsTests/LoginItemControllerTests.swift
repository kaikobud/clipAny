import ClipSettings
import ClipShared
import ServiceManagement
import Testing

/// Stands in for `SMAppService.mainApp`.
@MainActor
private final class FakeLoginItemService: LoginItemService {
    struct Failure: Error {}

    var status: LoginItemStatus = .disabled
    /// What `register()` leaves behind.
    var statusAfterRegister: LoginItemStatus = .enabled
    var registerFails = false
    private(set) var registerCount = 0
    private(set) var unregisterCount = 0
    private(set) var openCount = 0

    func register() throws {
        registerCount += 1
        if registerFails {
            throw Failure()
        }
        status = statusAfterRegister
    }

    func unregister() throws {
        unregisterCount += 1
        status = .disabled
    }

    func openSystemSettingsLoginItems() {
        openCount += 1
    }
}

@MainActor
struct LoginItemControllerTests {
    @Test func testToggleRegistersAndUnregisters() throws {
        let service = FakeLoginItemService()
        let controller = SystemLoginItemController(service: service)

        try controller.setEnabled(true)
        #expect(service.registerCount == 1)
        #expect(controller.status == .enabled)

        try controller.setEnabled(false)
        #expect(service.unregisterCount == 1)
        #expect(controller.status == .disabled)

        service.registerFails = true
        #expect(throws: LoginItemError.self) { try controller.setEnabled(true) }
        #expect(controller.status == .disabled)
    }

    /// ADR-0008: a registration that needs the user's approval is reported, and the
    /// controller can open System Settings › Login Items.
    @Test func testRequiresApprovalStateShown() throws {
        let service = FakeLoginItemService()
        service.statusAfterRegister = .requiresApproval
        let controller = SystemLoginItemController(service: service)

        try controller.setEnabled(true)
        #expect(controller.status == .requiresApproval)
        controller.openSystemSettings()
        #expect(service.openCount == 1)
    }

    /// F-54 default Off: creating and refreshing the controller never registers.
    @Test func testDefaultOffNeverAutoRegisters() {
        let service = FakeLoginItemService()
        let controller = SystemLoginItemController(service: service)
        controller.refresh()
        controller.refresh()
        #expect(controller.status == .disabled)
        #expect(service.registerCount == 0)
        #expect(service.unregisterCount == 0)
    }

    /// The user can change login items in System Settings; `refresh()` picks it up.
    @Test func testRefreshReflectsExternalChange() {
        let service = FakeLoginItemService()
        let controller = SystemLoginItemController(service: service)
        service.status = .enabled
        #expect(controller.status == .disabled)
        controller.refresh()
        #expect(controller.status == .enabled)
        service.status = .notFound
        controller.refresh()
        #expect(controller.status == .notFound)
    }

    @Test func testMapsServiceManagementStatus() {
        #expect(LoginItemStatus(.enabled) == .enabled)
        #expect(LoginItemStatus(.notRegistered) == .disabled)
        #expect(LoginItemStatus(.requiresApproval) == .requiresApproval)
        #expect(LoginItemStatus(.notFound) == .notFound)
    }
}
