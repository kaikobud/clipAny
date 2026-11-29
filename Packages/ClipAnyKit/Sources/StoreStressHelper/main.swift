// StoreStressHelper: a test-only executable for the NFR-18 reliability tests (T-081).
// It is in no product. It records rapid copies into the history store at a temporary
// path given on the command line, reporting each one on stdout, so that a test can
// SIGKILL it at any moment and check what survives.
//
//   StoreStressHelper --store <dir> [--copies N] [--blob-every K] [--blob-bytes B]
//                     [--kill-after-commit N [--kill-delay-us D]]
//
// With --kill-after-commit, the helper sends SIGKILL to its own PID from a second
// thread D microseconds after copy N's commit, while the copies go on: the kill
// lands during the copies however late the test reads this output (CI run
// 46302273332 read it too late to kill in time from the test's side).
//
// Output, one line each, flushed at once:
//   ready                 the store is open
//   begin <n>             copy n (1-based) is about to be recorded
//   committed <n> <id>    copy n's transaction committed as item <id>
//   done                  every copy was recorded
//
// Safety (architecture §11): it refuses to run without a store path (exit 64), and
// refuses any path that is, or is inside, a clipAny data directory in the user's
// Library, or that isn't inside the temporary directory (exit 77). Both checks run
// before anything touches the file system.

import ClipHistory
import ClipShared
import Darwin
import Foundation

enum Exit {
    static let usage: Int32 = 64
    static let refused: Int32 = 77
    static let failed: Int32 = 70
}

struct Options {
    var store: String?
    var copies = 100
    var blobEvery = 10
    var blobBytes = 300_000
    var killAfterCommit: Int?
    var killDelayMicroseconds = 0

    init(_ arguments: [String]) {
        var index = 0
        while index < arguments.count {
            let value = index + 1 < arguments.count ? arguments[index + 1] : nil
            switch arguments[index] {
            case "--store": store = value
            case "--copies": copies = value.flatMap(Int.init) ?? copies
            case "--blob-every": blobEvery = value.flatMap(Int.init) ?? blobEvery
            case "--blob-bytes": blobBytes = value.flatMap(Int.init) ?? blobBytes
            case "--kill-after-commit": killAfterCommit = value.flatMap(Int.init)
            case "--kill-delay-us": killDelayMicroseconds = value.flatMap(Int.init) ?? killDelayMicroseconds
            default:
                index += 1
                continue
            }
            index += 2
        }
    }
}

/// Writes one line to stdout and flushes it (the test reads it while this runs).
func say(_ line: String) {
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
}

/// Sends `SIGKILL` to this process from a new thread after `microseconds`, while the
/// calling thread goes on recording copies.
func killSelf(afterMicroseconds microseconds: Int) {
    Thread.detachNewThread {
        usleep(useconds_t(max(microseconds, 0)))
        kill(getpid(), SIGKILL)
    }
}

func fail(_ message: String, _ code: Int32) -> Never {
    FileHandle.standardError.write(Data(("StoreStressHelper: " + message + "\n").utf8))
    exit(code)
}

/// The clipAny data directories this must never write to: `<home>/Library/Application
/// Support/clipAny` for the home in `HOME` and the account's home directory.
func forbiddenRoots() -> [String] {
    var homes: [String] = []
    if let home = ProcessInfo.processInfo.environment["HOME"], !home.isEmpty {
        homes.append(home)
    }
    if let entry = getpwuid(getuid()), let directory = entry.pointee.pw_dir {
        homes.append(String(cString: directory))
    }
    return homes.map { home in
        URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/clipAny").standardizedFileURL.path
    }
}

/// Whether `path` is `root` or inside it (case-insensitively, as APFS compares by default).
func isInside(_ path: String, _ root: String) -> Bool {
    let path = path.lowercased()
    let root = root.lowercased()
    return path == root || path.hasPrefix(root.hasSuffix("/") ? root : root + "/")
}

/// The store directory, or the process exits: refused before any file-system use.
func validatedStoreDirectory(_ argument: String?) -> URL {
    guard let argument, !argument.isEmpty else {
        fail("refusing to run without --store <temporary directory>", Exit.usage)
    }
    let given = URL(fileURLWithPath: argument).standardizedFileURL
    let roots = forbiddenRoots()
    if roots.contains(where: { isInside(given.path, $0) }) {
        fail("refusing a path inside the clipAny data directory: \(given.path)", Exit.refused)
    }
    // Symbolic links resolved (a read only), then checked again.
    let resolved = given.resolvingSymlinksInPath()
    let resolvedRoots = roots.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path }
    if (roots + resolvedRoots).contains(where: { isInside(resolved.path, $0) }) {
        fail("refusing a path inside the clipAny data directory: \(resolved.path)", Exit.refused)
    }
    let temporary = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().standardizedFileURL.path
    guard isInside(resolved.path, temporary), resolved.path.lowercased() != temporary.lowercased() else {
        fail("refusing a path outside the temporary directory (\(temporary)): \(resolved.path)", Exit.refused)
    }
    var isDirectory: ObjCBool = false
    guard FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isDirectory), isDirectory.boolValue else {
        fail("the store directory must already exist: \(resolved.path)", Exit.refused)
    }
    return resolved
}

/// Copy `number`'s text: distinct per copy, a blob (> 256 KB) every `blobEvery` copies.
func copyText(_ number: Int, _ options: Options) -> String {
    let head = "stress copy \(number)\n"
    guard options.blobEvery > 0, number.isMultiple(of: options.blobEvery) else {
        return head + String(repeating: "word\(number) ", count: 1 + number % 7)
    }
    let filler = String(repeating: "blob\(number % 10)", count: max(options.blobBytes / 5, 1))
    return head + filler
}

func clip(_ text: String, number: Int) -> NewClip {
    NewClip(
        kind: .text,
        title: TitleSanitizer.title(from: text),
        searchText: String(text.prefix(NewClip.searchTextLimit)),
        contentHash: .text(text),
        representations: [Representation(pasteboardItemIndex: 0, type: PasteboardType.plainText, data: Data(text.utf8))],
        capturedAt: Date(timeIntervalSince1970: 1_700_000_000 + Double(number))
    )
}

let options = Options(Array(CommandLine.arguments.dropFirst()))
let directory = validatedStoreDirectory(options.store)
do {
    let store = try await HistoryStore.openOnDisk(paths: AppPaths.rooted(at: directory))
    say("ready")
    let policy = RetentionPolicy(historyLimit: 1_000_000, sort: .lastCopied)
    for number in 1 ... max(options.copies, 1) {
        say("begin \(number)")
        let outcome = try await store.record(clip(copyText(number, options), number: number), policy: policy)
        say("committed \(number) \(outcome.id.rawValue)")
        if number == options.killAfterCommit {
            killSelf(afterMicroseconds: options.killDelayMicroseconds)
        }
    }
    try await store.close()
    say("done")
} catch {
    fail("failed: \(error)", Exit.failed)
}
