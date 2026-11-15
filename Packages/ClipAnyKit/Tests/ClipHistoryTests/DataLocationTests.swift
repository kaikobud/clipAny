import ClipShared
import ClipTestSupport
import Foundation
import Testing
@testable import ClipHistory

/// NFR-09: everything the history writes stays in its data directory (T-043).
struct DataLocationTests {
    /// 100 copies, every tenth one a > 256 KB image (a blob file), into
    /// `<tmp>/root/data`, with deletes, a clear and a reopen on the way: every file
    /// below `<tmp>/root` is under `data/`.
    @Test func testAllFilesWrittenUnderDataDirectory() async throws {
        let temp = try TempDataDirectory()
        defer { temp.remove() }
        let root = temp.url.appendingPathComponent("root", isDirectory: true)
        let paths = AppPaths.rooted(at: root.appendingPathComponent("data", isDirectory: true))
        let store = try await HistoryStore.openOnDisk(paths: paths, clock: ManualClock())
        var images = 0
        for index in 0 ..< 100 {
            if index.isMultiple(of: 10) {
                var bytes = Data(repeating: UInt8(index), count: 300 * 1024)
                bytes.append(contentsOf: Array("image \(index)".utf8))
                _ = try await store.record(Fixtures.data(bytes, title: "image \(index)", at: Double(index)), policy: Fixtures.policy200)
                images += 1
            } else {
                _ = try await store.record(Fixtures.text("copy \(index)", at: Double(index)), policy: Fixtures.policy200)
            }
        }
        #expect(images == 10)
        let blobs = try FileManager.default.contentsOfDirectory(atPath: paths.blobsDirectory.path).filter { $0.hasSuffix(".bin") }
        #expect(blobs.count == 10)
        let first = try #require(try await store.summaries(sort: .lastCopied).last?.id)
        try await store.delete([first])
        _ = try await store.clear(.unpinned)
        try await store.close()
        let reopened = try await HistoryStore.openOnDisk(paths: paths, clock: ManualClock())
        _ = try await reopened.record(Fixtures.text("after reopen", at: 500), policy: Fixtures.policy200)
        try await reopened.close()

        let files = allFiles(below: root)
        #expect(!files.isEmpty)
        let dataPrefix = paths.dataDirectory.standardizedFileURL.path + "/"
        let outside = files.filter { !$0.hasPrefix(dataPrefix) }
        #expect(outside.isEmpty, "written outside the data directory: \(outside)")
        // Nothing but the database files and blobs/ lives in the directory.
        let names = Set(files.map { String($0.dropFirst(dataPrefix.count)) }.map { $0.hasPrefix("blobs/") ? "blobs/" : $0 })
        #expect(names.isSubset(of: ["history.sqlite", "history.sqlite-wal", "history.sqlite-shm", "blobs/"]), "\(names)")
    }

    /// Calls that resolve the real data directory or the real preferences.
    private static let productionCalls = [
        #"AppPaths\s*\.\s*production\s*\("#,
        #"AppDependencies\s*\.\s*production\s*\("#,
        #"\.production\s*\(\s*defaults"#,
    ]

    /// Architecture §11: tests never resolve the production data directory. Nothing in
    /// this process has called `AppPaths.production`, and no test source calls it.
    @Test func testTestsNeverUseProductionPaths() throws {
        #expect(AppPaths.productionResolutionCount == 0)
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        var scanned = 0
        var callers: [String] = []
        for directory in ["Packages/ClipAnyKit/Tests", "Tests"] {
            for file in allFiles(below: root.appendingPathComponent(directory, isDirectory: true)) where file.hasSuffix(".swift") {
                scanned += 1
                let text = try String(contentsOf: URL(fileURLWithPath: file), encoding: .utf8)
                if Self.productionCalls.contains(where: { text.range(of: $0, options: .regularExpression) != nil }) {
                    callers.append(URL(fileURLWithPath: file).lastPathComponent)
                }
            }
        }
        #expect(scanned > 50)
        #expect(callers.isEmpty, "test sources resolving the production paths: \(callers)")
    }

    /// Every regular file below `url`, as standardized paths.
    private func allFiles(below url: URL) -> [String] {
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey]) else {
            return []
        }
        return enumerator.compactMap { element in
            guard let file = element as? URL,
                  (try? file.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { return nil }
            return file.standardizedFileURL.path
        }
    }
}
