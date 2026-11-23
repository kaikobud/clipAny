import ClipShared
import ClipTestSupport
import Dispatch
import Foundation
import Testing

/// Which copied files are gone (EC-03), on real files in a temporary directory.
@Suite(.timeLimit(.minutes(1)))
struct FileAvailabilityTests {
    @Test func testFindsMovedAndDeletedFiles() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let kept = temp.url.appendingPathComponent("kept ü.txt")
        let moved = temp.url.appendingPathComponent("moved.txt")
        let underFile = kept.appendingPathComponent("child.txt")
        try Data("x".utf8).write(to: kept)
        try Data("x".utf8).write(to: moved)
        let files = FileAvailability(timeout: .seconds(30))
        #expect(await files.missing(among: [kept, moved]).isEmpty)

        try FileManager.default.moveItem(at: moved, to: temp.url.appendingPathComponent("elsewhere.txt"))

        #expect(await files.missing(among: [kept, moved, underFile]) == [moved, underFile])
        #expect(await files.missing(among: []).isEmpty)
    }

    /// A folder the app may not look into isn't taken for missing, and a symbolic link
    /// is there even when its target isn't.
    @Test func testUnreadableAndLinkedFilesAreNotMissing() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let locked = temp.url.appendingPathComponent("locked", isDirectory: true)
        try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: true)
        let link = temp.url.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: temp.url.appendingPathComponent("gone"))
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: locked.path) }

        let missing = await FileAvailability(timeout: .seconds(30)).missing(among: [locked.appendingPathComponent("secret.txt"), link])

        #expect(missing.isEmpty)
    }

    /// A file system that doesn't answer in time: nothing is reported missing.
    @Test func testSlowCheckAnswersNothingMissing() async {
        let gate = DispatchSemaphore(value: 0)
        let files = FileAvailability(timeout: .milliseconds(50)) { _ in
            gate.wait()
            return true
        }
        #expect(await files.missing(among: [URL(fileURLWithPath: "/tmp/slow")]).isEmpty)
        gate.signal()
    }

    @Test func testRemovingFilesKeepsTheOthers() throws {
        let urls = ["/tmp/a", "/tmp/b"].map { URL(fileURLWithPath: $0) }
        let content = ClipContent(id: ItemID(1), kind: .file, representations: urls.enumerated().map { index, url in
            Representation(pasteboardItemIndex: index, type: PasteboardType.fileURL, data: url.dataRepresentation)
        })
        #expect(content.removingFiles([]) == content)
        #expect(try #require(content.removingFiles([urls[0]])).fileURLs == [urls[1]])
        #expect(content.removingFiles(Set(urls)) == nil)
    }
}
