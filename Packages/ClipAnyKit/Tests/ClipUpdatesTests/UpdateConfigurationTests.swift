import Foundation
import Testing
@testable import ClipUpdates

/// Sparkle's Info.plist configuration (F-55, NFR-08), from dictionaries; no updater
/// is created and nothing touches the network.
struct UpdateConfigurationTests {
    /// 32 zero bytes, base64: the shape of an EdDSA public key (not a real key).
    static let wellFormedKey = Data(count: 32).base64EncodedString()

    static func info(feed: String, key: String) -> [String: Any] {
        [
            "SUFeedURL": feed, "SUPublicEDKey": key, "SUScheduledCheckInterval": 86400,
            "SUEnableAutomaticChecks": true, "SUAutomaticallyUpdate": false, "SUEnableSystemProfiling": false,
        ]
    }

    /// The committed placeholders (a reserved `.invalid` domain, a non-key string)
    /// are never "configured", so a placeholder build never starts the updater.
    @Test func testPlaceholdersAreNotConfigured() {
        let placeholder = UpdateConfiguration(infoDictionary: Self.info(
            feed: "https://updates.example.invalid/appcast.xml",
            key: UpdateConfiguration.placeholderPublicKey
        ))
        #expect(placeholder.feedIsHTTPS)
        #expect(!placeholder.hasValidPublicKey)
        #expect(!placeholder.isConfigured)
        #expect(placeholder.checkInterval == 86400)
        #expect(placeholder.checksAutomaticallyByDefault)
        #expect(!placeholder.installsAutomatically)
        #expect(!placeholder.sendsSystemProfile)

        // A real-looking key on the placeholder domain, or the placeholder key on a
        // real-looking domain: still not configured.
        #expect(!UpdateConfiguration(infoDictionary: Self.info(feed: "https://updates.example.invalid/a.xml", key: Self.wellFormedKey))
            .isConfigured)
        #expect(!UpdateConfiguration(infoDictionary: Self.info(feed: "https://example.org/a.xml", key: "SPARKLE_PUBLIC_ED_KEY_PLACEHOLDER"))
            .isConfigured)
    }

    /// Only HTTPS feeds with a host count; plain HTTP never does.
    @Test func testOnlyHTTPSFeedsWithAKeyAreConfigured() {
        #expect(UpdateConfiguration(infoDictionary: Self.info(feed: "https://example.org/appcast.xml", key: Self.wellFormedKey))
            .isConfigured)
        let http = UpdateConfiguration(infoDictionary: Self.info(feed: "http://example.org/appcast.xml", key: Self.wellFormedKey))
        #expect(!http.feedIsHTTPS)
        #expect(!http.isConfigured)
        #expect(!UpdateConfiguration(infoDictionary: Self.info(feed: "https:///appcast.xml", key: Self.wellFormedKey)).isConfigured)
        let short = Data(count: 16).base64EncodedString()
        #expect(!UpdateConfiguration(infoDictionary: Self.info(feed: "https://example.org/appcast.xml", key: short)).hasValidPublicKey)
        let empty = UpdateConfiguration(infoDictionary: [:])
        #expect(empty.feedURL == nil && !empty.isConfigured && !empty.checksAutomaticallyByDefault)
    }

    /// The inert stand-in never checks and keeps the toggle in memory.
    @Test @MainActor func testInertUpdaterNeverChecks() {
        let inert = InertUpdateController()
        #expect(!inert.automaticallyChecksForUpdates)
        #expect(!inert.canCheckForUpdates)
        inert.automaticallyChecksForUpdates = true
        inert.checkForUpdates()
        #expect(inert.automaticallyChecksForUpdates)
        #expect(!inert.canCheckForUpdates)
    }
}
