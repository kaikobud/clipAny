import Foundation
import os

/// Which copied files are gone (EC-03): moved, renamed or deleted since the copy.
///
/// Checks run on their own serial utility queue, never on the main thread or in Swift's
/// cooperative pool, because a file on a slow or unreachable volume can block for long.
/// A check that takes longer than the timeout answers "nothing is missing": the caller
/// goes on as if the files were there. At most one thread is ever blocked; a check that
/// timed out before its turn is skipped.
public final class FileAvailability: Sendable {
    /// Whether the file at a URL is missing; tests inject their own.
    public typealias Probe = @Sendable (URL) -> Bool

    private let probe: Probe
    private let timeout: DispatchTimeInterval
    private let queue = DispatchQueue(label: "clipAny.fileAvailability", qos: .utility)

    public init(timeout: DispatchTimeInterval = .seconds(1), probe: @escaping Probe = FileAvailability.isMissing) {
        self.timeout = timeout
        self.probe = probe
    }

    /// Nothing is at the URL's path. An answer other than "no such file" (no permission,
    /// an I/O error) isn't taken for missing, and a symbolic link counts as itself.
    public static func isMissing(_ url: URL) -> Bool {
        var info = stat()
        let found = url.withUnsafeFileSystemRepresentation { path in
            path.map { lstat($0, &info) == 0 } ?? true
        }
        return !found && (errno == ENOENT || errno == ENOTDIR)
    }

    /// The missing files among `urls`; empty after the timeout.
    public func missing(among urls: [URL]) async -> Set<URL> {
        guard !urls.isEmpty else { return [] }
        let answer = OneAnswer()
        let probe = probe
        return await withCheckedContinuation { continuation in
            answer.wait(with: continuation)
            queue.async {
                guard !answer.isGiven else { return }
                answer.give(Set(urls.filter(probe)))
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeout) {
                answer.give([])
            }
        }
    }
}

/// Resumes a continuation once, with the first answer given.
private final class OneAnswer: Sendable {
    private struct State {
        var continuation: CheckedContinuation<Set<URL>, Never>?
        var isGiven = false
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    var isGiven: Bool {
        state.withLock { $0.isGiven }
    }

    func wait(with continuation: CheckedContinuation<Set<URL>, Never>) {
        state.withLock { $0.continuation = continuation }
    }

    func give(_ missing: Set<URL>) {
        let continuation = state.withLock { state -> CheckedContinuation<Set<URL>, Never>? in
            guard !state.isGiven else { return nil }
            state.isGiven = true
            defer { state.continuation = nil }
            return state.continuation
        }
        continuation?.resume(returning: missing)
    }
}

public extension ClipContent {
    /// The content without the pasteboard items of `missing` files (EC-03): pasting
    /// leaves those files out. `nil` when no file is left.
    func removingFiles(_ missing: Set<URL>) -> ClipContent? {
        let gone = Set(representations.filter { representation in
            representation.type == PasteboardType.fileURL
                && URL(dataRepresentation: representation.data, relativeTo: nil).map(missing.contains) == true
        }.map(\.pasteboardItemIndex))
        guard !gone.isEmpty else { return self }
        // Finder's legacy list names every file, the missing ones too.
        let kept = representations.filter { !gone.contains($0.pasteboardItemIndex) && $0.type != PasteboardType.legacyFilenames }
        let content = ClipContent(id: id, kind: kind, representations: kept, ocrText: ocrText)
        return content.fileURLs.isEmpty ? nil : content
    }
}
