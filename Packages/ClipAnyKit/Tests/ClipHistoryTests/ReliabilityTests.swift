import ClipShared
import ClipTestSupport
import Darwin
import Foundation
import GRDB
import os
import Testing
@testable import ClipHistory

/// NFR-18: a crash or `kill -9` during rapid copies never damages the history.
///
/// `StoreStressHelper` (a test-only executable of this package) records copies into
/// a store in a `TempDataDirectory` and reports each one on stdout. The test sends
/// `SIGKILL` to that one process, by its PID, at a seeded random point (logged),
/// then reopens the store the way the app does (`openOnDisk`: `integrity_check`,
/// migrations, the orphan sweep) and checks what survived.
@Suite(.serialized)
struct ReliabilityTests {
    /// The kill points come from this seed unless `CLIPANY_RELIABILITY_SEED` gives one
    /// (decimal or 0x-hex), to reproduce a logged run.
    static let defaultSeed: UInt64 = 0x0D15_EA5E_0081
    static let rounds = 8
    static let copies = 100
    /// Kill points stay well before the last copy: a copy takes about 0.7 ms, so
    /// the helper can't finish the remaining ones within the delay.
    static let latestKillPoint = 90
    static let maxKillDelayMicroseconds = 1500
    /// Every 7th copy is a 400 KB text, stored as a blob file (> 256 KB, ADR-0010).
    static let blobEvery = 7
    static let blobBytes = 400_000
    private static let logger = Logger(subsystem: "com.clipany.app.tests", category: "reliability")

    @Test func testKill9DuringRapidCopiesLeavesIntactDatabase() async throws {
        let seed = Self.seed()
        var generator = SeededGenerator(seed: seed)
        for round in 1 ... Self.rounds {
            let killAfter = generator.next(in: 1 ... Self.latestKillPoint)
            let delayMicroseconds = generator.next(in: 0 ... Self.maxKillDelayMicroseconds)
            let label = "seed 0x\(String(seed, radix: 16)) round \(round): SIGKILL after commit \(killAfter) + \(delayMicroseconds) µs"
            let directory = try TempDataDirectory()
            defer { directory.remove() }
            let helper = try StressHelper.launch(
                store: directory,
                ["--copies", "\(Self.copies)", "--blob-every", "\(Self.blobEvery)", "--blob-bytes", "\(Self.blobBytes)"],
                killAfterCommit: killAfter,
                killDelayMicroseconds: delayMicroseconds
            )
            defer { helper.cleanUp() }
            #expect(await helper.waitForExit(), "\(label): the helper ended")

            let output = helper.output
            #expect(helper.wasKilled, "\(label): the helper was killed, not finished")
            #expect(!output.lines.contains("done"), "\(label): killed during the copies")
            let inFlight = output.begun.subtracting(output.committed)
            #expect(inFlight.count <= 1, "\(label): one copy at a time")

            // Reopening runs integrity_check before anything else; it throws if damaged.
            let store = try await HistoryStore.openOnDisk(paths: directory.paths)
            #expect(try await store.integrityCheck(), "\(label)")
            let summaries = try await store.summaries(sort: .lastCopied)
            let stored = Set(summaries.compactMap { StressHelper.copyNumber(title: $0.title) })
            #expect(stored.count == summaries.count, "\(label): only the helper's copies")
            #expect(stored.isSuperset(of: output.committed), "\(label): every committed copy survives")
            #expect(stored.subtracting(output.committed).isSubset(of: inFlight), "\(label): the in-flight copy is all or nothing")
            #expect(
                stored.count == output.committed.count || stored.count == output.committed.count + 1,
                "\(label): \(stored.count) items for \(output.committed.count) committed copies"
            )
            try await Self.assertEveryItemReadsBackWhole(store, summaries, label)
            try await Self.assertNoOrphans(store, directory, label)
            Self.log("\(label): committed \(output.committed.count), in flight \(inFlight.sorted()), stored \(stored.count)")
            try await store.close()
        }
    }

    @Test func testReopenAfterCrashSweepsOrphanBlobs() async throws {
        // 32 MB blobs: each copy spends milliseconds writing and fsyncing its blob
        // file, and the kill lands while a `.tmp-` file is still being written.
        let bigBlob = 32 * 1_048_576
        for attempt in 1 ... 3 {
            let directory = try TempDataDirectory()
            defer { directory.remove() }
            let helper = try StressHelper.launch(store: directory, [
                "--copies", "100", "--blob-every", "1", "--blob-bytes", "\(bigBlob)",
            ])
            defer { helper.cleanUp() }
            let blobs = directory.paths.blobsDirectory
            let sawTemporary = await helper.waitUntil(interval: .microseconds(100)) { _ in
                Self.files(in: blobs).contains { $0.name.hasPrefix(".tmp-") }
            }
            await helper.kill()
            #expect(sawTemporary, "attempt \(attempt): a blob write was seen in progress")
            #expect(helper.wasKilled)

            let before = Self.files(in: blobs)
            let partials = before.filter { $0.name.hasPrefix(".tmp-") }
            let store = try await HistoryStore.openOnDisk(paths: directory.paths)
            let referenced = try await Self.referencedBlobs(store)
            let orphans = before.filter { $0.name.hasPrefix(".tmp-") || !referenced.contains($0.name) }
            let after = Self.files(in: blobs)
            let sizes = partials.map(\.size)
            Self.log("orphans attempt \(attempt): \(orphans.count) orphan files swept, .tmp- sizes \(sizes) of \(bigBlob)")
            #expect(try await store.integrityCheck())
            #expect(Set(after.map(\.name)) == referenced, "only referenced blobs remain after the sweep")
            #expect(after.allSatisfy { !$0.name.hasPrefix(".tmp-") })
            try await store.close()
            if !partials.isEmpty {
                #expect(orphans.count >= partials.count)
                #expect(partials.allSatisfy { $0.size < Int64(bigBlob) + 64 }, "partial writes")
                return
            }
        }
        Issue.record("no attempt was killed while a blob was being written")
    }

    /// The helper refuses to run without a store path, and refuses a clipAny data
    /// directory (checked here with a stand-in home, so the real one is never named)
    /// or any path outside the temporary directory. Nothing is created.
    @Test func testHelperRefusesMissingOrForeignPaths() async throws {
        let home = try TempDataDirectory()
        defer { home.remove() }
        let lookalike = home.url.appendingPathComponent("Library/Application Support/clipAny/store", isDirectory: true)
        try FileManager.default.createDirectory(at: lookalike, withIntermediateDirectories: true)
        let cases = [
            RefusalCase(arguments: [], environment: [:], status: 64),
            RefusalCase(arguments: ["--store", ""], environment: [:], status: 64),
            RefusalCase(arguments: ["--store", lookalike.path], environment: ["HOME": home.url.path], status: 77),
            RefusalCase(arguments: ["--store", "/"], environment: [:], status: 77),
        ]
        for refusal in cases {
            let helper = try StressHelper.launch(arguments: refusal.arguments, environment: refusal.environment)
            defer { helper.cleanUp() }
            #expect(await helper.waitForExit(), "\(refusal.arguments)")
            #expect(helper.exitStatus == refusal.status, "\(refusal.arguments)")
        }
        #expect((try? FileManager.default.contentsOfDirectory(atPath: lookalike.path)) == [], "the lookalike stays empty")
    }

    /// One way to run the helper that it must refuse, and its exit status.
    private struct RefusalCase {
        let arguments: [String]
        let environment: [String: String]
        let status: Int32
    }

    // MARK: Checks

    /// The run's seed, kill points and outcome: in the unified log and on stderr
    /// (the `swift test` output), so a failure can be reproduced.
    static func log(_ line: String) {
        logger.notice("\(line, privacy: .public)")
        FileHandle.standardError.write(Data(("RELIABILITY " + line + "\n").utf8))
    }

    /// Every item's representation reads back in full: its byte count is the one
    /// recorded, and it starts with its own first line (no torn or missing blob).
    static func assertEveryItemReadsBackWhole(_ store: HistoryStore, _ summaries: [ClipSummary], _ label: String) async throws {
        for summary in summaries {
            let content = try await store.content(for: summary.id)
            let data = try #require(content.representations.first?.data, "\(label)")
            #expect(Int64(data.count) == summary.byteSize, "\(label): \(summary.title)")
            let head = String(bytes: data.prefix(64), encoding: .utf8) ?? ""
            #expect(head.hasPrefix(summary.title + "\n"), "\(label): \(summary.title)")
        }
    }

    /// After the reopen's sweep, `blobs/` holds exactly the referenced blob files.
    static func assertNoOrphans(_ store: HistoryStore, _ directory: TempDataDirectory, _ label: String) async throws {
        let referenced = try await referencedBlobs(store)
        let names = Set(files(in: directory.paths.blobsDirectory).map(\.name))
        #expect(names == referenced, "\(label): no orphan or temporary blob file remains")
    }

    static func referencedBlobs(_ store: HistoryStore) async throws -> Set<String> {
        try await store.writer.read { database in
            try Set(String.fetchAll(database, sql: "SELECT blobName FROM representation WHERE blobName IS NOT NULL"))
        }
    }

    static func files(in directory: URL) -> [(name: String, size: Int64)] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.map { name in
            let attributes = try? FileManager.default.attributesOfItem(atPath: directory.appendingPathComponent(name).path)
            return (name, (attributes?[.size] as? NSNumber)?.int64Value ?? 0)
        }
    }

    static func seed() -> UInt64 {
        guard let raw = ProcessInfo.processInfo.environment["CLIPANY_RELIABILITY_SEED"], !raw.isEmpty else { return defaultSeed }
        return raw.hasPrefix("0x") ? UInt64(raw.dropFirst(2), radix: 16) ?? defaultSeed : UInt64(raw) ?? defaultSeed
    }
}

/// One run of `StoreStressHelper`: its stdout lines, parsed as they arrive.
///
/// With `killAfterCommit`, the stdout handler itself sends `SIGKILL` to this helper's
/// PID as soon as it reads that many `committed` lines (after `killDelayMicroseconds`),
/// so the kill lands within microseconds of that point, never after the last copy.
final class StressHelper: Sendable {
    struct Output: Sendable {
        var lines: [String] = []
        var begun: Set<Int> = []
        var committed: Set<Int> = []
        var partial = Data()
        var processIdentifier: pid_t = 0
        var killSent = false
        var reachedEnd = false
        var exited = false
    }

    /// The helper binary, next to this test bundle in the build products.
    static var executable: URL? {
        let url = Bundle(for: StressHelper.self).bundleURL.deletingLastPathComponent().appendingPathComponent("StoreStressHelper")
        return FileManager.default.isExecutableFile(atPath: url.path) ? url : nil
    }

    private let process: Process
    private let state = OSAllocatedUnfairLock(initialState: Output())
    private let killAfterCommit: Int?
    private let killDelayMicroseconds: Int
    /// The helper's working directory (its coverage profile, if any, goes there).
    private let workDirectory: TempDataDirectory

    private init(process: Process, workDirectory: TempDataDirectory, killAfterCommit: Int?, killDelayMicroseconds: Int) {
        self.process = process
        self.workDirectory = workDirectory
        self.killAfterCommit = killAfterCommit
        self.killDelayMicroseconds = killDelayMicroseconds
    }

    /// Starts the helper on the store in `store`, with `arguments` after `--store`.
    static func launch(
        store: TempDataDirectory,
        _ arguments: [String],
        killAfterCommit: Int? = nil,
        killDelayMicroseconds: Int = 0
    ) throws -> StressHelper {
        try launch(
            arguments: ["--store", store.url.path] + arguments,
            environment: [:],
            killAfterCommit: killAfterCommit,
            killDelayMicroseconds: killDelayMicroseconds
        )
    }

    static func launch(
        arguments: [String],
        environment overrides: [String: String],
        killAfterCommit: Int? = nil,
        killDelayMicroseconds: Int = 0
    ) throws -> StressHelper {
        let executable = try #require(executable, "StoreStressHelper is built with the package's tests")
        let workDirectory = try TempDataDirectory()
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = workDirectory.url
        var environment = ProcessInfo.processInfo.environment
        environment["LLVM_PROFILE_FILE"] = workDirectory.url.appendingPathComponent("helper-%p.profraw").path
        environment.merge(overrides) { _, new in new }
        process.environment = environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let helper = StressHelper(
            process: process,
            workDirectory: workDirectory,
            killAfterCommit: killAfterCommit,
            killDelayMicroseconds: killDelayMicroseconds
        )
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                // End of file: the helper's stdout is closed.
                handle.readabilityHandler = nil
                helper.state.withLock { $0.reachedEnd = true }
                return
            }
            helper.append(data)
        }
        process.terminationHandler = { _ in
            helper.state.withLock { $0.exited = true }
        }
        try process.run()
        let identifier = process.processIdentifier
        helper.state.withLock { $0.processIdentifier = identifier }
        return helper
    }

    private func append(_ data: Data) {
        let killNow = state.withLock { output -> pid_t? in
            output.partial.append(data)
            while let newline = output.partial.firstIndex(of: 0x0A) {
                let line = String(bytes: output.partial[output.partial.startIndex ..< newline], encoding: .utf8) ?? ""
                output.partial.removeSubrange(output.partial.startIndex ... newline)
                output.lines.append(line)
                let words = line.split(separator: " ")
                if words.count >= 2, let number = Int(words[1]) {
                    if words[0] == "begin" {
                        output.begun.insert(number)
                    } else if words[0] == "committed" {
                        output.committed.insert(number)
                    }
                }
            }
            guard let killAfterCommit, !output.killSent, output.committed.count >= killAfterCommit else { return nil }
            output.killSent = true
            return output.processIdentifier
        }
        if let killNow {
            usleep(useconds_t(killDelayMicroseconds))
            Darwin.kill(killNow, SIGKILL)
        }
    }

    var output: Output {
        state.withLock { $0 }
    }

    var isRunning: Bool {
        !state.withLock(\.exited)
    }

    var exitStatus: Int32? {
        isRunning ? nil : process.terminationStatus
    }

    /// Whether the helper ended by `SIGKILL`.
    var wasKilled: Bool {
        !isRunning && process.terminationReason == .uncaughtSignal && process.terminationStatus == SIGKILL
    }

    /// Waits (up to `timeout`) until `condition` holds on the output so far.
    func waitUntil(
        timeout: Duration = .seconds(60),
        interval: Duration = .milliseconds(1),
        _ condition: @Sendable (Output) -> Bool
    ) async -> Bool {
        let deadline = ContinuousClock.now + timeout
        while ContinuousClock.now < deadline {
            if condition(output) {
                return true
            }
            try? await Task.sleep(for: interval)
        }
        return condition(output)
    }

    /// Waits until the helper has exited and its output is read to the end.
    @discardableResult
    func waitForExit(timeout: Duration = .seconds(30)) async -> Bool {
        await waitUntil(timeout: timeout) { $0.exited && $0.reachedEnd }
    }

    /// `SIGKILL` to this helper's own PID only (if still running), then waits for it.
    func kill() async {
        let identifier = state.withLock { output -> pid_t? in
            guard !output.exited, output.processIdentifier > 0 else { return nil }
            output.killSent = true
            return output.processIdentifier
        }
        if let identifier {
            Darwin.kill(identifier, SIGKILL)
        }
        await waitForExit()
    }

    /// Kills the helper if it still runs (its own PID only) and removes its working directory.
    func cleanUp() {
        let identifier = state.withLock { $0.exited ? 0 : $0.processIdentifier }
        if identifier > 0 {
            Darwin.kill(identifier, SIGKILL)
        }
        workDirectory.remove()
    }

    /// `n` from the title "stress copy n".
    static func copyNumber(title: String) -> Int? {
        let prefix = "stress copy "
        guard title.hasPrefix(prefix) else { return nil }
        return Int(title.dropFirst(prefix.count))
    }
}
