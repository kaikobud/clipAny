import ClipShared
import ClipTestSupport
import Foundation
import os
import Testing
@testable import ClipHistory

struct BlobStoreTests {
    private func mode(_ url: URL) throws -> Int {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        return (attributes[.posixPermissions] as? NSNumber)?.intValue ?? -1
    }

    @Test func testWritesFile0600() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let blobs = BlobStore(directory: temp.paths.blobsDirectory)
        let payload = Data((0 ..< 300_000).map { UInt8($0 % 251) })

        let name = try await blobs.write(payload)
        #expect(BlobStore.isBlobName(name))
        let file = temp.paths.blobsDirectory.appendingPathComponent(name)
        #expect(try mode(file) == 0o600)
        #expect(try mode(temp.paths.blobsDirectory) == 0o700)
        #expect(try await blobs.read(name) == payload)
        // Only the renamed file is left; no temp file.
        #expect(try await blobs.storedNames() == [name])

        // Two writes of the same bytes get unrelated random names.
        let second = try await blobs.write(payload)
        #expect(second != name)
    }

    @Test func testScrubZeroFillsThenUnlinks() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let observed = OSAllocatedUnfairLock<[Data]>(initialState: [])
        let blobs = BlobStore(directory: temp.paths.blobsDirectory) { url in
            // Called after the zero-fill and fsync, before truncation and unlink.
            if let bytes = try? Data(contentsOf: url) {
                observed.withLock { $0.append(bytes) }
            }
        }
        let secret = Data(String(repeating: "ZZ-SECRET-123 ", count: 200_000).utf8) // about 2.8 MB, several chunks
        let name = try await blobs.write(secret)
        let file = temp.paths.blobsDirectory.appendingPathComponent(name)
        // A second hard link keeps the inode reachable after the unlink.
        let link = temp.url.appendingPathComponent("link")
        try FileManager.default.linkItem(at: file, to: link)

        try await blobs.scrub(name)

        let zeroFilled = try #require(observed.withLock { $0 }.first)
        #expect(zeroFilled.count == secret.count)
        #expect(zeroFilled.allSatisfy { $0 == 0 })
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(try Data(contentsOf: link).isEmpty) // truncated
        #expect(try temp.filesContaining(Data("ZZ-SECRET-123".utf8)).isEmpty)

        // Scrubbing a missing blob is not an error; a bad name is.
        try await blobs.scrub(name)
        await #expect(throws: HistoryStoreError.self) { try await blobs.scrub("../history.sqlite") }
        await #expect(throws: HistoryStoreError.self) { _ = try await blobs.read("nope.bin") }
    }

    @Test func testSweepOrphansRemovesUnreferencedAndTmp() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let blobs = BlobStore(directory: temp.paths.blobsDirectory)
        let kept = try await blobs.write(Data("keep".utf8))
        let orphan = try await blobs.write(Data("orphan".utf8))
        let leftover = temp.paths.blobsDirectory.appendingPathComponent(".tmp-\(UUID().uuidString)")
        try Data("half written".utf8).write(to: leftover)
        let unrelated = temp.paths.blobsDirectory.appendingPathComponent("README")
        try Data("not a blob".utf8).write(to: unrelated)

        let removed = try await blobs.sweepOrphans(referenced: [kept])
        #expect(removed == 2)
        #expect(try await blobs.storedNames() == ["README", kept].sorted())
        #expect(!FileManager.default.fileExists(atPath: leftover.path))
        #expect(try await !(blobs.storedNames()).contains(orphan))

        // A missing directory sweeps nothing.
        let empty = BlobStore(directory: temp.url.appendingPathComponent("absent"))
        #expect(try await empty.sweepOrphans(referenced: []) == 0)
    }
}
