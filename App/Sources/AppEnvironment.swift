import Foundation

/// The composition root (ADR-0009, architecture §3.12).
///
/// Stub until T-038: for now it only knows the app's identity, read from the
/// bundle (whose values come from `APP_PRODUCT_NAME` in `project.yml`). Services
/// are added to it task by task.
@MainActor
final class AppEnvironment {
    /// The user-visible app name (`CFBundleName`).
    let productName: String

    init(bundle: Bundle) {
        productName = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? ProcessInfo.processInfo.processName
    }
}
