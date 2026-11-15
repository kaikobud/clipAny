import Foundation
import Testing

/// Sparkle's Info.plist settings in the built app (NFR-08, T-042; extended in T-072).
struct SparkleConfigTests {
    /// No anonymous system profile is ever sent with update checks (NFR-08: no telemetry).
    @Test func testSystemProfilingDisabled() throws {
        let value = try #require(Bundle.main.object(forInfoDictionaryKey: "SUEnableSystemProfiling") as? Bool)
        #expect(value == false)
    }
}
