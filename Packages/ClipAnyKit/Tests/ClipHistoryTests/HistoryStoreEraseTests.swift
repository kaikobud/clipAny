import ClipShared
import ClipTestSupport
import Foundation
import os
import Testing
@testable import ClipHistory

/// The data-directory erase behind Erase all data and Reset history (NFR-10,
/// architecture §6): every file is zero-filled before it is unlinked.
struct HistoryStoreEraseTests {
    private static let secret = "ZZ-ERASE-STORE-41"

    /// Records each scrubbed file and whether it held only zeros at that point.
    private final class ZeroFills: Sendable {
        private let state = OSAllocatedUnfairLock<[String: Bool]>(initialState: [:])

        func record(_ url: URL) {
            let allZero = (try? Data(contentsOf: url))?.allSatisfy { $0 == 0 } ?? false
            state.withLock { $0[url.lastPathComponent] = allZero }
        }

        var files: [String: Bool] {
            state.withLock { $0 }
        }
    }

    @Test func testEraseZeroFillsEveryFileThenRemovesDirectory() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let paths = AppPaths.rooted(at: temp.url.appendingPathComponent("data", isDirectory: true))
        let store = try await HistoryStore.openOnDisk(paths: paths, clock: ManualClock())
        _ = try await store.insertManualText("\(Self.secret) short", at: Date())
        _ = try await store.insertManualText(String(repeating: "\(Self.secret) long ", count: 20000), at: Date())
        try await store.close()
        // A stray file is scrubbed too: everything in the directory goes.
        try Data("\(Self.secret) stray".utf8).write(to: paths.dataDirectory.appendingPathComponent("stray.txt"))
        let blobs = try FileManager.default.contentsOfDirectory(atPath: paths.blobsDirectory.path)
        #expect(blobs.count == 1)
        #expect(try !temp.filesContaining(Data(Self.secret.utf8)).isEmpty)

        let zeroFills = ZeroFills()
        let scrubbed = try await HistoryStore.eraseOnDisk(paths: paths, afterZeroFill: zeroFills.record)

        #expect(scrubbed == zeroFills.files.count)
        #expect(Set(zeroFills.files.keys).isSuperset(of: Set(["history.sqlite", "stray.txt"] + blobs)))
        let allZero = !zeroFills.files.values.contains(false)
        #expect(allZero, "every file held only zeros before it was unlinked")
        #expect(!FileManager.default.fileExists(atPath: paths.dataDirectory.path))
        #expect(temp.allFiles().isEmpty)

        // The same location opens again as a new, empty history (Reset history).
        let reopened = try await HistoryStore.openOnDisk(paths: paths, clock: ManualClock())
        #expect(try await reopened.summaries(sort: .lastCopied).isEmpty)
        try await reopened.close()
    }

    @Test func testEraseOfMissingDirectoryIsNoOp() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let paths = AppPaths.rooted(at: temp.url.appendingPathComponent("never-created", isDirectory: true))
        #expect(try await HistoryStore.eraseOnDisk(paths: paths) == 0)
    }

    /// A symbolic link in the directory is removed, and what it points to is left alone.
    @Test func testEraseRemovesSymlinksWithoutFollowingThem() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let outside = temp.url.appendingPathComponent("outside.txt")
        try Data("keep me".utf8).write(to: outside)
        let paths = AppPaths.rooted(at: temp.url.appendingPathComponent("data", isDirectory: true))
        try paths.createDataDirectory()
        try FileManager.default.createSymbolicLink(
            at: paths.dataDirectory.appendingPathComponent("link.txt"),
            withDestinationURL: outside
        )

        #expect(try await HistoryStore.eraseOnDisk(paths: paths) == 0)

        #expect(!FileManager.default.fileExists(atPath: paths.dataDirectory.path))
        #expect(try Data(contentsOf: outside) == Data("keep me".utf8))
    }
}
