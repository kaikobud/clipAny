import ClipShared

/// A scriptable `LoginItemControlling` (architecture §11). Records every call.
@MainActor
public final class FakeLoginItemController: LoginItemControlling {
    public struct Failure: Error, Equatable {
        public init() {}
    }

    public var status: LoginItemStatus
    /// The status `setEnabled(true)` moves to (e.g. `.requiresApproval`).
    public var statusAfterEnabling: LoginItemStatus = .enabled
    public var failsNextChange = false
    public private(set) var setEnabledCalls: [Bool] = []
    public private(set) var refreshCount = 0
    public private(set) var openSettingsCount = 0

    public init(status: LoginItemStatus = .disabled) {
        self.status = status
    }

    public func setEnabled(_ enabled: Bool) throws {
        setEnabledCalls.append(enabled)
        if failsNextChange {
            failsNextChange = false
            throw Failure()
        }
        status = enabled ? statusAfterEnabling : .disabled
    }

    public func refresh() {
        refreshCount += 1
    }

    public func openSystemSettings() {
        openSettingsCount += 1
    }
}
