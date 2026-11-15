import ClipShared
import os
import ServiceManagement

/// What `SystemLoginItemController` needs from ServiceManagement, so tests never
/// register a real login item.
@MainActor
public protocol LoginItemService: AnyObject {
    var status: LoginItemStatus { get }
    func register() throws
    func unregister() throws
    func openSystemSettingsLoginItems()
}

/// `SMAppService.mainApp` (macOS 13+).
@MainActor
public final class MainAppLoginItemService: LoginItemService {
    public init() {}

    public var status: LoginItemStatus {
        LoginItemStatus(SMAppService.mainApp.status)
    }

    public func register() throws {
        try SMAppService.mainApp.register()
    }

    public func unregister() throws {
        try SMAppService.mainApp.unregister()
    }

    public func openSystemSettingsLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

/// A failed register or unregister (shown inline in Settings, architecture §6).
public struct LoginItemError: Error, Sendable, Equatable {
    public let description: String
}

/// Launch at login over `SMAppService.mainApp` (ADR-0008, F-54). Default off: it
/// reads the status but never registers on its own.
@MainActor
public final class SystemLoginItemController: LoginItemControlling {
    public private(set) var status: LoginItemStatus
    private let service: any LoginItemService
    private let logger = Log.logger(.settings)

    public init(service: any LoginItemService = MainAppLoginItemService()) {
        self.service = service
        status = service.status
    }

    public func setEnabled(_ enabled: Bool) throws {
        defer { refresh() }
        do {
            if enabled {
                try service.register()
            } else {
                try service.unregister()
            }
            logger.info("launch at login \(enabled ? "registered" : "unregistered", privacy: .public)")
        } catch {
            logger.error("launch at login change failed: \(String(describing: error), privacy: .public)")
            throw LoginItemError(description: error.localizedDescription)
        }
    }

    public func refresh() {
        status = service.status
    }

    public func openSystemSettings() {
        service.openSystemSettingsLoginItems()
    }
}
