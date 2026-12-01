import AppKit
import ClipShared
import ClipUpdates
import Foundation
import Testing
@testable import ClipAnyApp

/// Sparkle's settings in the built app and how the app uses the updater (F-55,
/// NFR-08, T-042, T-072). These tests read the built Info.plist and `project.yml`;
/// none of them creates or starts Sparkle, so nothing reaches the network.
@MainActor
struct SparkleConfigTests {
    private var configuration: UpdateConfiguration {
        UpdateConfiguration(bundle: .main)
    }

    /// No anonymous system profile is ever sent with update checks (NFR-08: no telemetry).
    @Test func testSystemProfilingDisabled() throws {
        let value = try #require(Bundle.main.object(forInfoDictionaryKey: "SUEnableSystemProfiling") as? Bool)
        #expect(value == false)
    }

    /// The appcast is fetched over HTTPS. The feed URL and the public key come from
    /// the build settings defined once in `project.yml`. The committed feed is the
    /// final appcast URL (release checklist S-9, ADR-0016); the committed key is a
    /// placeholder, so this build is not configured and never starts the updater.
    @Test func testFeedURLIsHTTPS() throws {
        let feed = try #require(configuration.feedURL)
        #expect(feed.scheme == "https")
        #expect(configuration.feedIsHTTPS)

        let projectFeed = try RepositoryFiles.projectBaseSetting("CLIPANY_APPCAST_URL")
        let projectKey = try RepositoryFiles.projectBaseSetting("CLIPANY_SPARKLE_PUBLIC_KEY")
        #expect(feed.absoluteString == projectFeed, "SUFeedURL comes from CLIPANY_APPCAST_URL")
        #expect(configuration.publicEDKey == projectKey, "SUPublicEDKey comes from CLIPANY_SPARKLE_PUBLIC_KEY")
        let yml = try RepositoryFiles.projectYML()
        #expect(yml.components(separatedBy: "CLIPANY_APPCAST_URL:").count == 2, "defined once")
        #expect(yml.components(separatedBy: "CLIPANY_SPARKLE_PUBLIC_KEY:").count == 2, "defined once")

        // The final appcast URL (it can never change once released) and a non-key.
        #expect(feed.absoluteString == "https://kaikobud.github.io/clipAny/appcast.xml")
        #expect(projectKey == UpdateConfiguration.placeholderPublicKey)
        #expect(!configuration.isConfigured, "the placeholder key keeps a local build from starting the updater")
    }

    /// Scheduled checks are 24 h apart (F-55 default), automatic until the user
    /// turns them off, and never install without asking.
    @Test func testCheckIntervalIs24h() {
        #expect(configuration.checkInterval == 86400)
        #expect(configuration.checksAutomaticallyByDefault, "F-55 default: on (requirements §5)")
        #expect(!configuration.installsAutomatically)
    }

    /// F-55 AC2, NFR-08: with "Check for updates automatically" off nothing is
    /// scheduled. Sparkle schedules checks only while the updater's
    /// `automaticallyChecksForUpdates` is on, and the toggle writes exactly that; the
    /// app itself never asks for a check except through "Check now". Through the
    /// real composition root with a spy updater: launching, copying, opening the
    /// popup and Settings, and turning the toggle off start no check; "Check now"
    /// starts exactly one. Tests and test modes never get Sparkle's updater.
    @Test func testAutoCheckOffMeansNoScheduledCheck() async throws {
        let spy = SpyUpdater(automaticallyChecksForUpdates: true)
        let harness = EnvironmentHarness(updater: spy)
        await harness.start()
        await harness.copy("one")
        await harness.openPopup()
        await harness.environment.viewModel.handle(.openSettings)
        let updates = try #require(harness.environment.settingsWindow.updates)
        #expect(updates.automaticallyChecksForUpdates)

        updates.automaticallyChecksForUpdates = false
        #expect(!spy.automaticallyChecksForUpdates, "the toggle binds to the updater's own setting")
        harness.environment.systemDidWake()
        await harness.copy("two")
        #expect(spy.checkCount == 0, "nothing checks on its own")

        updates.checkNow()
        #expect(spy.checkCount == 1, "only Check now checks")
        #expect(!spy.automaticallyChecksForUpdates)
        await harness.tearDown()

        // The test host (this process) and UI-test mode never create Sparkle's updater.
        let delegate = try #require(NSApp.delegate as? AppDelegate)
        #expect(try #require(delegate.environment).updater is InertUpdateController)
        let uiTests = try #require(DebugLaunchConfiguration.current(arguments: ["-ClipAnyUITestMode", "YES"], environment: [:]))
        #expect(uiTests.dependencies().makeUpdater() is InertUpdateController)
        let testHost = try #require(DebugLaunchConfiguration.current(arguments: [], environment: ["XCTestBundlePath": "x"]))
        #expect(testHost.dependencies().makeUpdater() is InertUpdateController)
        // Production's updater would not start with the committed placeholders either.
        #expect(!UpdateConfiguration(bundle: .main).isConfigured)
    }
}
