import ClipShared
import ServiceManagement

public extension LoginItemStatus {
    /// Maps `SMAppService.Status` (ADR-0008).
    init(_ status: SMAppService.Status) {
        switch status {
        case .enabled: self = .enabled
        case .requiresApproval: self = .requiresApproval
        case .notFound: self = .notFound
        case .notRegistered: self = .disabled
        @unknown default: self = .disabled
        }
    }
}
