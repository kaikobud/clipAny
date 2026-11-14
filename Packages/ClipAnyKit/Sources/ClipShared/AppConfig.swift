import Foundation

/// The app's identity: bundle identifier and product name (architecture §3.1).
///
/// `project.yml` defines `APP_BUNDLE_ID` and `APP_PRODUCT_NAME` once; the built
/// Info.plist carries them. ``fallback`` is the **only** Swift copy of those two
/// literals, used when no app bundle is available (package tests, tools).
/// `AppConfigConsistencyTests` keeps it equal to `project.yml`.
public struct AppConfig: Sendable, Equatable {
    public let bundleIdentifier: String
    public let productName: String

    public init(bundleIdentifier: String, productName: String) {
        self.bundleIdentifier = bundleIdentifier
        self.productName = productName
    }

    /// Mirrors `APP_BUNDLE_ID` / `APP_PRODUCT_NAME` in `project.yml`.
    public static let fallback = AppConfig(bundleIdentifier: "com.clipany.app", productName: "clipAny")

    /// The configuration of the running process: the main bundle's values, else ``fallback``.
    public static let current = AppConfig.fromBundle(.main)

    /// The bundle's `CFBundleIdentifier` and `CFBundleName`. If either is missing or
    /// empty (for example in a command-line test runner), returns ``fallback``.
    public static func fromBundle(_ bundle: Bundle) -> AppConfig {
        fromInfoDictionary(bundle.infoDictionary ?? [:])
    }

    static func fromInfoDictionary(_ info: [String: Any]) -> AppConfig {
        guard
            let identifier = info["CFBundleIdentifier"] as? String, !identifier.isEmpty,
            let name = info["CFBundleName"] as? String, !name.isEmpty
        else {
            return .fallback
        }
        return AppConfig(bundleIdentifier: identifier, productName: name)
    }
}
