import ClipHistory
import ClipSettings
import ClipShared
import Foundation
import Testing
@testable import ClipAnyApp

/// Erase all data (T-041, NFR-10) through the real composition root, against an
/// on-disk history in a temporary directory and a throwaway defaults suite. The
/// relaunch and the termination are recorded, never performed.
@MainActor
@Suite(.serialized)
struct EraseAllDataTests {
    private static let secret = "ZZ-ERASE-SECRET-41"

    /// NFR-10: afterwards the data directory is gone, every file in it was zero-filled
    /// before it was unlinked, the defaults suite has no keys, and a relaunch starts
    /// with the defaults and an empty history.
    @Test func testDeletesDataDirectoryAndPreferences() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let (harness, paths) = try await makeHarness(temp)
        let defaults = try #require(UserDefaults(suiteName: harness.suiteName))
        #expect(!keys(defaults, harness.suiteName).isEmpty)
        let blobs = try blobNames(paths)
        #expect(blobs.count == 1)
        #expect(try !temp.filesContaining(Data(Self.secret.utf8)).isEmpty)

        let advanced = harness.environment.settingsWindow.advanced
        advanced.requestErase()
        #expect(advanced.isConfirmingErase)
        await advanced.confirmErase()

        #expect(!FileManager.default.fileExists(atPath: paths.dataDirectory.path))
        #expect(temp.allFiles().isEmpty)
        #expect(keys(defaults, harness.suiteName).isEmpty)
        #expect(advanced.eraseFailure == nil)
        // Scrubbed, not just unlinked: the database and the blob held only zeros
        // before they were removed.
        let scrubbed = harness.zeroFills.entries
        #expect(Set(scrubbed.map(\.name)).isSuperset(of: ["history.sqlite"] + blobs))
        let allZero = scrubbed.allSatisfy(\.allZero)
        #expect(allZero)

        // What the relaunched app finds: the default settings and an empty history.
        let fresh = SettingsStore(defaults: defaults)
        #expect(fresh.historySize == SettingsDefaults.historySize)
        #expect(fresh.confirmBeforeClearing)
        let reopened = try await HistoryStore.openOnDisk(paths: paths)
        #expect(try await reopened.summaries(sort: .lastCopied).isEmpty)
        try await reopened.close()
        await harness.tearDown()
    }

    /// Steps 1–2 before 3: when the scrubbing starts, the monitor and the hotkeys are
    /// stopped, the popup is closed and the store is closed (checkpointed); the
    /// preferences are still there and are removed only afterwards.
    @Test func testStopsMonitorAndClosesStoreBeforeDeleting() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let (harness, _) = try await makeHarness(temp)
        let environment = harness.environment
        let store = try #require(environment.store)
        let monitor = try #require(environment.monitor)
        let defaults = try #require(UserDefaults(suiteName: harness.suiteName))
        #expect(await monitor.isRunning)
        #expect(environment.hotkeys.isRunning)
        await harness.openPopup()

        let observed = Observed()
        harness.beforeErase = {
            observed.ran = true
            observed.monitorRunning = await monitor.isRunning
            observed.hotkeysRunning = environment.hotkeys.isRunning || harness.registry.hasHandlers
            observed.popupOpen = harness.popup.isOpen
            observed.storeUsable = await (try? store.integrityCheck()) != nil
            observed.environmentStore = environment.store != nil
            observed.preferencesPresent = !keys(defaults, harness.suiteName).isEmpty
        }
        await environment.settingsWindow.advanced.confirmErase()

        #expect(observed.ran)
        #expect(!observed.monitorRunning)
        #expect(!observed.hotkeysRunning)
        #expect(!observed.popupOpen)
        #expect(!observed.storeUsable, "the store must be closed before its files are scrubbed")
        #expect(!observed.environmentStore)
        #expect(observed.preferencesPresent)
        #expect(harness.steps == ["erase", "relaunch", "terminate"])
        await harness.tearDown()
    }

    /// Step 4: a new instance is requested exactly once, then the app terminates.
    @Test func testRelaunchRequested() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let (harness, _) = try await makeHarness(temp)

        await harness.environment.settingsWindow.advanced.confirmErase()

        #expect(harness.steps.filter { $0 == "relaunch" }.count == 1)
        #expect(harness.steps.last == "terminate")
        #expect(harness.terminations == 1)
        // The production relauncher opens a new instance of this app.
        let configuration = AppRelauncher.configuration()
        #expect(configuration.createsNewApplicationInstance)
        await harness.tearDown()
    }

    /// Cancelling the confirmation changes nothing: files, preferences, capture.
    @Test func testCancelLeavesEverythingIntact() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let (harness, paths) = try await makeHarness(temp)
        let defaults = try #require(UserDefaults(suiteName: harness.suiteName))
        let keysBefore = keys(defaults, harness.suiteName)
        let blobs = try blobNames(paths)

        let advanced = harness.environment.settingsWindow.advanced
        advanced.requestErase()
        #expect(advanced.isConfirmingErase)
        advanced.cancelErase()

        #expect(!advanced.isConfirmingErase)
        #expect(harness.steps.isEmpty)
        #expect(harness.terminations == 0)
        #expect(FileManager.default.fileExists(atPath: paths.databaseURL.path))
        #expect(try blobNames(paths) == blobs)
        #expect(keys(defaults, harness.suiteName) == keysBefore)
        #expect(try await harness.environment.history.summaries(sort: .lastCopied).count == 2)
        let monitor = try #require(harness.environment.monitor)
        #expect(await monitor.isRunning)
        await harness.copy("still recording")
        #expect(harness.titles.first == "still recording")
        await harness.tearDown()
    }

    /// A failed scrub keeps the preferences, doesn't relaunch or quit, and reports a
    /// recovery suggestion in Settings.
    @Test func testScrubFailureKeepsPreferencesAndReports() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let (harness, _) = try await makeHarness(temp)
        let defaults = try #require(UserDefaults(suiteName: harness.suiteName))
        harness.eraseFailure = HarnessError.scrubFailed

        let advanced = harness.environment.settingsWindow.advanced
        await advanced.confirmErase()

        #expect(harness.steps == ["erase"])
        #expect(harness.terminations == 0)
        #expect(!keys(defaults, harness.suiteName).isEmpty)
        let message = try #require(advanced.eraseFailure)
        #expect(message.contains(EraseError.scrubFailed("").recoverySuggestion ?? "\u{0}"))
        await harness.tearDown()
    }

    // MARK: Helpers

    /// An on-disk history under `<temp>/data` with a short item and a > 256 KB one (a
    /// blob file), both holding the secret, and two changed settings.
    private func makeHarness(_ temp: TempDataDirectory) async throws -> (EnvironmentHarness, AppPaths) {
        let paths = AppPaths.rooted(at: temp.url.appendingPathComponent("data", isDirectory: true))
        let harness = EnvironmentHarness(dataPaths: paths)
        await harness.start()
        await harness.copy("\(Self.secret) short")
        _ = harness.pasteboard.copyText(String(repeating: "\(Self.secret) long ", count: 20000))
        await harness.poll()
        await harness.waitUntil { harness.environment.viewModel.rows.count == 2 }
        #expect(harness.environment.viewModel.rows.count == 2)
        harness.environment.settings.historySize = 42
        harness.environment.settings.confirmBeforeClearing = false
        return (harness, paths)
    }

    private func blobNames(_ paths: AppPaths) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: paths.blobsDirectory.path).filter { $0.hasSuffix(".bin") }.sorted()
    }
}

private enum HarnessError: Error {
    case scrubFailed
}

/// The preference keys in a suite's own domain.
@MainActor
private func keys(_ defaults: UserDefaults, _ suiteName: String) -> Set<String> {
    Set((defaults.persistentDomain(forName: suiteName) ?? [:]).keys)
}

/// What the scrub step saw when it started. The initial values are the failing
/// ones, so an observation that never ran can't pass.
@MainActor
private final class Observed {
    var ran = false
    var monitorRunning = true
    var hotkeysRunning = true
    var popupOpen = true
    var storeUsable = true
    var environmentStore = true
    var preferencesPresent = false
}
