import AppKit
import ClipShared
import Foundation
import Testing
@testable import ClipAnyApp

/// The DEBUG requests of UI-test mode (ADR-0012 §9) that the memory tests (T-077) drive
/// an app process with, and what they write to the launch log as proof.
@MainActor
struct UITestRequestsTests {
    /// Opening marks what the popup lists, toggling the preview marks the image that
    /// is shown (the original's size), and closing marks that the popup is closed;
    /// requests addressed to another app are ignored.
    @Test func testRequestsMarkListPreviewAndClose() async throws {
        let directory = try TempDataDirectory()
        defer { directory.remove() }
        let url = directory.url.appendingPathComponent("launch.log")
        let log = try #require(LaunchSignpostLog.current(
            arguments: ["-ClipAnyUITestMode", "YES"],
            environment: [LaunchSignpostLog.environmentKey: url.path]
        ))
        func lines() -> [String] {
            ((try? String(contentsOf: url, encoding: .utf8)) ?? "").split(separator: "\n").map { line in
                let words = line.split(separator: " ")
                // Times differ on every run; a `value` line's number is kept.
                return (words.first == "value" ? words : words.dropLast()).joined(separator: " ")
            }
        }

        let harness = EnvironmentHarness()
        await harness.start()
        await harness.copy("text item")
        let png = try #require(PerfFixtures.png(size: PixelSize(width: 1920, height: 1080), seed: 78))
        #expect(await harness.copyImage(png) != nil)
        await harness.waitUntil { harness.environment.viewModel.rows.count == 2 }

        let token = "test-\(UUID().uuidString)"
        let requests = UITestRequests(token: token, environment: harness.environment, log: log)
        post(UITestRequests.openPopup, to: "another app")
        post(UITestRequests.openPopup, to: token)
        await harness.waitUntil { lines().count >= 2 }
        #expect(harness.popup.isOpen)
        #expect(lines() == ["mark popup.items", "value rows 2"])

        post(UITestRequests.togglePreview, to: token)
        await harness.waitUntil { lines().count >= 5 }
        #expect(lines().dropFirst(2) == [
            "value previewPixelWidth 1920", "value previewPixelHeight 1080", "mark preview.image",
        ])

        post(UITestRequests.closePopup, to: token)
        await harness.waitUntil { lines().count >= 6 }
        #expect(!harness.popup.isOpen)
        #expect(lines().last == "mark popupClosed")
        #expect(lines().count == 6)
        requests.stop()
        await harness.tearDown()
    }

    private func post(_ name: Notification.Name, to token: String) {
        DistributedNotificationCenter.default().postNotificationName(name, object: token, userInfo: nil, deliverImmediately: true)
    }
}
