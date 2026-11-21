import Foundation

/// Sparkle's settings as the built app's Info.plist carries them (architecture
/// §3.11). The feed URL and the EdDSA public key come from build settings defined
/// once in `project.yml` (`CLIPANY_APPCAST_URL`, `CLIPANY_SPARKLE_PUBLIC_KEY`).
public struct UpdateConfiguration: Sendable, Equatable {
    public static let feedURLKey = "SUFeedURL"
    public static let publicKeyKey = "SUPublicEDKey"
    public static let checkIntervalKey = "SUScheduledCheckInterval"
    public static let automaticChecksKey = "SUEnableAutomaticChecks"
    public static let automaticallyUpdateKey = "SUAutomaticallyUpdate"
    public static let systemProfilingKey = "SUEnableSystemProfiling"

    /// The placeholder key `project.yml` holds until the release pipeline sets one.
    public static let placeholderPublicKey = "SPARKLE_PUBLIC_ED_KEY_PLACEHOLDER"
    /// The reserved top-level domain of the placeholder feed (RFC 2606).
    public static let placeholderDomainSuffix = ".invalid"

    public let feedURL: URL?
    public let publicEDKey: String?
    /// Seconds between scheduled checks.
    public let checkInterval: TimeInterval?
    /// Whether checks are automatic until the user changes it (F-55 default).
    public let checksAutomaticallyByDefault: Bool
    /// Sparkle may install updates without asking.
    public let installsAutomatically: Bool
    /// Sparkle may send an anonymous system profile (NFR-08: never).
    public let sendsSystemProfile: Bool

    public init(infoDictionary: [String: Any]) {
        feedURL = (infoDictionary[Self.feedURLKey] as? String).flatMap(URL.init(string:))
        publicEDKey = infoDictionary[Self.publicKeyKey] as? String
        checkInterval = (infoDictionary[Self.checkIntervalKey] as? NSNumber)?.doubleValue
        checksAutomaticallyByDefault = (infoDictionary[Self.automaticChecksKey] as? Bool) ?? false
        installsAutomatically = (infoDictionary[Self.automaticallyUpdateKey] as? Bool) ?? false
        sendsSystemProfile = (infoDictionary[Self.systemProfilingKey] as? Bool) ?? false
    }

    /// The configuration in `bundle`'s Info.plist.
    public init(bundle: Bundle) {
        self.init(infoDictionary: bundle.infoDictionary ?? [:])
    }

    /// The feed is fetched over HTTPS only.
    public var feedIsHTTPS: Bool {
        feedURL?.scheme?.lowercased() == "https" && !(feedURL?.host ?? "").isEmpty
    }

    /// The public key decodes to a 32-byte Ed25519 key.
    public var hasValidPublicKey: Bool {
        guard let publicEDKey, let data = Data(base64Encoded: publicEDKey) else { return false }
        return data.count == 32
    }

    /// The release values are in place: an HTTPS feed outside the reserved placeholder
    /// domain and a real EdDSA key. Only then may the updater start; a placeholder
    /// build never makes a network request.
    public var isConfigured: Bool {
        guard feedIsHTTPS, let host = feedURL?.host?.lowercased(), hasValidPublicKey else { return false }
        return !host.hasSuffix(Self.placeholderDomainSuffix) && publicEDKey != Self.placeholderPublicKey
    }
}
