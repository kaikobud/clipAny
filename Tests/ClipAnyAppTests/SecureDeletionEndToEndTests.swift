import AppKit
import ClipHistory
import ClipShared
import Foundation
import Testing
@testable import ClipAnyApp

/// F-65 AC1, NFR-13, EC-24 through the real composition root: "ZZ-SECRET-123" is copied
/// as text and inside an image stored as a blob (and "recognised" in it, F-18), removed on
/// each deletion path, and after the quit path no file in the data directory contains it.
/// The files are searched when the app would exit, before the harness is torn down.
@MainActor
@Suite(.serialized, .timeLimit(.minutes(2)))
struct SecureDeletionEndToEndTests {
    private static let secret = "ZZ-SECRET-123"
    private static let needle = Data(secret.utf8)

    private struct Session {
        let directory: TempDataDirectory
        let harness: EnvironmentHarness
        let text: ItemID
        let image: ItemID
    }

    /// A running app on an empty temporary history with a neighbour, the secret text and
    /// the secret image. The probe must find the secret in the database and in a blob.
    private func start() async throws -> Session {
        let directory = try TempDataDirectory()
        let harness = EnvironmentHarness(dataPaths: directory.paths, recognizer: SpyRecognizer(text: "read: \(Self.secret)"))
        await harness.start()
        harness.environment.settings.confirmBeforeClearing = false
        await harness.copy("neighbour before")
        await harness.copy("password: \(Self.secret)")
        let image = try #require(await harness.copyImage(Self.secretImage()))
        let history = harness.environment.history
        let text = try #require(try await history.summaries(sort: .lastCopied).first { $0.title.contains(Self.secret) }?.id)
        let recognized = await Self.eventually {
            let documents = await (try? history.searchDocuments()) ?? []
            return documents.contains { $0.id == image && $0.ocrText?.contains(Self.secret) == true }
        }
        #expect(recognized, "the OCR text was stored")
        let files = try directory.filesContaining(Self.needle).map(\.pathExtension)
        #expect(files.contains("bin"), "the probe finds the image's blob")
        #expect(files.contains { $0 != "bin" }, "the probe finds the database")
        return Session(directory: directory, harness: harness, text: text, image: image)
    }

    /// A valid PNG with the secret after its end, which ImageIO ignores; above 256 KB, so
    /// it becomes a blob file.
    private static func secretImage() throws -> Data {
        let png = try #require(PerfFixtures.png(size: PixelSize(width: 64, height: 64), seed: 92))
        return png + Data(String(repeating: "\(secret)/", count: 30000).utf8)
    }

    private static func eventually(_ condition: () async -> Bool) async -> Bool {
        for _ in 0 ..< 300 {
            if await condition() {
                return true
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    /// Quits as `applicationShouldTerminate` does, right away (the debounced checkpoint
    /// after a deletion hasn't run), and searches every file when the app may exit.
    private func expectSecretGoneAfterQuit(_ session: Session, keeping titles: [String]) async throws {
        let harness = session.harness
        #expect(harness.environment.lifecycle.shouldTerminate() == .terminateLater)
        await harness.waitUntil { !harness.terminationReplies.isEmpty }
        #expect(harness.terminationReplies == [true])
        #expect(try session.directory.filesContaining(Self.needle).isEmpty)
        #expect(session.directory.allFiles().contains { $0.lastPathComponent == "history.sqlite" }, "the history itself is still there")

        await harness.tearDown()
        let reopened = try await HistoryStore.openOnDisk(paths: session.directory.paths)
        #expect(try await reopened.summaries(sort: .lastCopied).map(\.title) == titles)
        try await reopened.close()
        session.directory.remove()
    }

    @Test func testZZSecretGoneAfterDeleteAndQuit() async throws {
        let session = try await start()
        await session.harness.openPopup()
        for id in [session.text, session.image] {
            session.harness.environment.viewModel.select(id)
            await session.harness.environment.viewModel.handle(.deleteSelected)
        }
        try await expectSecretGoneAfterQuit(session, keeping: ["neighbour before"])
    }

    /// Newer copies push both secrets out of the history.
    @Test func testZZSecretGoneAfterEvictionAndQuit() async throws {
        let session = try await start()
        session.harness.environment.settings.historySize = 2
        await session.harness.copy("newer 1")
        await session.harness.copy("newer 2")
        try await expectSecretGoneAfterQuit(session, keeping: ["newer 2", "newer 1"])
    }

    /// "Clear" keeps the pin.
    @Test func testZZSecretGoneAfterClearAndQuit() async throws {
        let session = try await start()
        let neighbour = try #require(try await session.harness.environment.history.summaries(sort: .lastCopied).last?.id)
        _ = try await session.harness.environment.history.pin(neighbour)
        await session.harness.environment.popupCoordinator.clearHistory(.unpinned)
        try await expectSecretGoneAfterQuit(session, keeping: ["neighbour before"])
    }

    /// "Clear all" removes pinned secrets too, under a custom title that has the secret.
    @Test func testZZSecretGoneAfterClearAllAndQuit() async throws {
        let session = try await start()
        _ = try await session.harness.environment.history.pin(session.text)
        _ = try await session.harness.environment.history.pin(session.image)
        try await session.harness.environment.history.setCustomTitle("title \(Self.secret)", for: session.text)
        await session.harness.environment.popupCoordinator.clearHistory(.all)
        try await expectSecretGoneAfterQuit(session, keeping: [])
    }

    /// F-42: the secret's app clears the pasteboard while its copy is still current.
    @Test func testZZSecretGoneAfterForgetAndQuit() async throws {
        let session = try await start()
        try await session.harness.environment.history.delete([session.text])
        let handled = session.harness.environment.capture.handledEventCount
        _ = session.harness.pasteboard.externalClear()
        await session.harness.poll()
        await session.harness.waitUntil { session.harness.environment.capture.handledEventCount > handled }
        try await expectSecretGoneAfterQuit(session, keeping: ["neighbour before"])
    }

    /// F-63 AC2: expired by their own times to live.
    @Test func testZZSecretGoneAfterExpiryAndQuit() async throws {
        let session = try await start()
        for id in [session.text, session.image] {
            try await session.harness.environment.history.setExpiry(Date().addingTimeInterval(-1), for: id)
        }
        await session.harness.waitUntil { session.harness.titles == ["neighbour before"] }
        try await expectSecretGoneAfterQuit(session, keeping: ["neighbour before"])
    }

    /// F-44: "Clear history on quit" removes them while quitting.
    @Test func testZZSecretGoneAfterClearOnQuit() async throws {
        let session = try await start()
        session.harness.environment.settings.clearOnQuit = true
        try await expectSecretGoneAfterQuit(session, keeping: [])
    }
}
