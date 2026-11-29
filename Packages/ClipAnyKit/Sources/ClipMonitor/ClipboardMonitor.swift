import ClipShared
import Foundation
import os

/// Polls the pasteboard and records each new copy (ADR-0011, F-01).
///
/// One long-lived task sleeps on the injected `Clock` for the check interval (with
/// 20% tolerance, NFR-03), then runs a ``tick()``: one `changeCount` read, and only
/// on a change the pipeline `snapshot` → `CaptureFilter` → `ClipBuilder` →
/// `ClipRecording.record`. Everything runs on this actor's executor or the
/// pasteboard actor's, never on the main thread (NFR-05). Results go out through
/// ``events``.
public actor ClipboardMonitor {
    /// What happened to each change. Single consumer (the composition root).
    public nonisolated let events: AsyncStream<MonitorEvent>
    private let continuation: AsyncStream<MonitorEvent>.Continuation

    let pasteboard: any PasteboardAccessing
    let recorder: any ClipRecording
    private let frontmost: any FrontmostAppProviding
    private let clock: any Clock<Duration>
    let now: @Sendable () -> Date
    private let sourceResolver: SourceAppResolver
    private let filter = CaptureFilter()
    private let builder = ClipBuilder()
    let logger = Log.logger(.monitor)
    /// The `record` interval: one external copy from snapshot to stored (architecture §6).
    private let signposts: PerfSignposter

    private var rules: CaptureRules
    /// `rules.ignoredRegexes`, compiled once per rules update (F-40).
    private var ignorePatterns: RegexIgnoreStage
    private var runtime = RuntimeCaptureState()
    /// The polling task while running and awake.
    private var loop: Task<Void, Never>?
    /// `start()` was called and `stop()` wasn't.
    private var isStarted = false
    /// Between `pause()` (system sleep) and `resume()` (EC-13).
    private var isAsleep = false
    /// The last change count handled; `nil` until the first tick or `start()`.
    private var lastChangeCount: Int?
    /// Ticks run one after another, even when `resume()` and the loop both ask.
    private var pendingTick: Task<Void, Never>?
    /// The item recorded from the pasteboard's current contents: set when a copy is
    /// recorded, cleared by every other observed change (F-42, I-10).
    var currentItem: ItemID?
    /// Whether a copy may be read in macOS's "Default" state (T-111); the app sets it
    /// synchronously when the one-time explainer is continued.
    public nonisolated let firstRead = FirstReadPermission()
    /// The last copy was blocked (T-111): the next read reports `.accessRestored`.
    private var accessWasBlocked = false

    /// - Parameters:
    ///   - now: the wall-clock time stamped on records and touches.
    ///   - sourceResolver: resolves `org.nspasteboard.source` (F-32 AC3).
    ///   - signposts: emits the `record` interval.
    public init(
        pasteboard: any PasteboardAccessing,
        recorder: any ClipRecording,
        frontmost: any FrontmostAppProviding,
        clock: any Clock<Duration>,
        rules: CaptureRules,
        now: @escaping @Sendable () -> Date = { Date() },
        sourceResolver: SourceAppResolver = SourceAppResolver(),
        signposts: PerfSignposter = PerfSignposter()
    ) {
        self.signposts = signposts
        (events, continuation) = AsyncStream.makeStream(of: MonitorEvent.self)
        self.pasteboard = pasteboard
        self.recorder = recorder
        self.frontmost = frontmost
        self.clock = clock
        self.rules = rules
        ignorePatterns = Self.compile(rules.ignoredRegexes, logger: logger)
        self.now = now
        self.sourceResolver = sourceResolver
    }

    deinit {
        continuation.finish()
    }

    // MARK: Lifecycle

    /// Starts polling. Whatever is on the pasteboard now predates clipAny and is not
    /// a new copy, so its change count is the baseline.
    public func start() async {
        guard !isStarted else { return }
        isStarted = true
        lastChangeCount = await pasteboard.changeCount()
        if !isAsleep {
            startLoop()
        }
    }

    public func stop() {
        isStarted = false
        stopLoop()
    }

    /// Between ``start()`` and ``stop()`` (asleep or not). Erase all data checks it
    /// before scrubbing (NFR-10).
    public var isRunning: Bool {
        isStarted
    }

    /// System sleep (`NSWorkspace.willSleepNotification`): polling stops (EC-13).
    public func pause() {
        isAsleep = true
        stopLoop()
    }

    /// Wake (`NSWorkspace.didWakeNotification`): polling restarts, and the
    /// pasteboard is checked immediately rather than after one interval (EC-13).
    public func resume() async {
        guard isAsleep else { return }
        isAsleep = false
        guard isStarted else { return }
        startLoop()
        await tick()
    }

    /// New capture rules. A different check interval restarts the polling loop;
    /// a different ignore list is compiled again.
    public func update(rules newRules: CaptureRules) {
        let intervalChanged = newRules.checkInterval != rules.checkInterval
        if newRules.ignoredRegexes != rules.ignoredRegexes {
            ignorePatterns = Self.compile(newRules.ignoredRegexes, logger: logger)
        }
        rules = newRules
        if intervalChanged, loop != nil {
            startLoop()
        }
    }

    /// "Pause recording" (F-41 AC1): copies are seen but not recorded.
    public func setPaused(_ paused: Bool) {
        runtime.isPaused = paused
    }

    public var isPaused: Bool {
        runtime.isPaused
    }

    /// "Ignore next copy" (F-41 AC2): a one-shot flag consumed by the next external
    /// copy, whatever happens to it. clipAny's own writes and a cleared pasteboard
    /// don't consume it.
    public func ignoreNextCopy() {
        runtime.ignoreNext = true
    }

    /// "Ignore next copy" is armed and not yet consumed.
    public var isIgnoringNextCopy: Bool {
        runtime.ignoreNext
    }

    private func startLoop() {
        loop?.cancel()
        let interval = rules.checkInterval
        let clock = clock
        // Holds the monitor weakly between ticks, so an unstopped monitor can still go away.
        loop = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await clock.sleep(for: interval, tolerance: interval / 5)
                } catch {
                    return // cancelled: stopped, asleep, or restarted with a new interval
                }
                guard let self, !Task.isCancelled else { return }
                await tick()
            }
        }
    }

    private func stopLoop() {
        loop?.cancel()
        loop = nil
    }

    // MARK: Clipboard privacy (T-111)

    /// Lets the first read happen in macOS's "Default" state (the one-time explainer was
    /// continued). Also settable without awaiting through ``firstRead``.
    public func setFirstReadAllowed(_ allowed: Bool) {
        firstRead.set(allowed)
    }

    /// macOS's clipboard access state now; reads no content and shows no alert.
    public func pasteboardAccess() async -> PasteboardAccess {
        await pasteboard.access()
    }

    /// Whether this copy may be read. The state is asked for only here, once per new
    /// copy, never on a poll without a change. A blocked copy is reported, not read.
    private func readIsAllowed() async -> Bool {
        let access = await pasteboard.access()
        if access.blocksRecording || (access == .notYetAsked && !firstRead.isAllowed) {
            accessWasBlocked = true
            emit(.accessBlocked(access))
            return false
        }
        if accessWasBlocked {
            accessWasBlocked = false
            emit(.accessRestored)
        }
        return true
    }

    // MARK: One poll

    /// One poll: a `changeCount` read, and the capture pipeline only on a change.
    /// Concurrent calls run one after another.
    public func tick() async {
        let previous = pendingTick
        let current = Task {
            await previous?.value
            await self.handleChange()
        }
        pendingTick = current
        await current.value
    }

    private func handleChange() async {
        let count = await pasteboard.changeCount()
        guard count != lastChangeCount else { return }
        lastChangeCount = count
        if let own = await pasteboard.selfWrite(changeCount: count) {
            await handleSelfWrite(own)
            return
        }
        guard await readIsAllowed() else { return }
        let interval = signposts.begin(.record)
        defer { signposts.end(interval) }
        let result = await pasteboard.snapshot(limits: snapshotLimits)
        guard result != .empty else {
            await forgetClearedItem()
            return
        }
        // The next external copy consumes "ignore next copy", whatever happens to it.
        let copyRuntime = runtime
        runtime.ignoreNext = false
        await handleCopy(result, runtime: copyRuntime)
    }

    private var snapshotLimits: SnapshotLimits {
        // F-66: reading stops at the limit; "Truncate" keeps a text copy's text, cut (I-14).
        SnapshotLimits(maxTotalBytes: rules.maxItemBytes, truncatesText: rules.oversizeBehaviour == .truncate)
    }

    /// EC-25: clipAny wrote this item itself, so only its last-copied time moves.
    private func handleSelfWrite(_ own: SelfWrite) async {
        // The pasteboard now holds clipAny's own write, not the recorded copy.
        currentItem = nil
        guard let id = own.itemID else { return }
        do {
            try await recorder.touch(id, at: now())
            emit(.touched(id))
        } catch {
            logFailure("touch", error)
        }
    }

    private func handleCopy(_ result: SnapshotResult, runtime: RuntimeCaptureState) async {
        currentItem = nil
        switch result {
        case let .snapshot(snapshot):
            lastChangeCount = snapshot.changeCount
            await capture(snapshot, runtime: runtime)
        case let .skippedPrivate(marker):
            emit(.skipped(.privacyMarker(marker)))
        case let .tooLarge(bytes):
            emit(.tooLarge(bytes: bytes))
        case let .truncated(snapshot, bytes):
            lastChangeCount = snapshot.changeCount
            await capture(snapshot, runtime: runtime)
            emit(.truncated(bytes: bytes))
        case .unstable:
            emit(.skipped(.unstable))
        case .empty:
            break
        }
    }

    /// The pipeline for one readable copy: source → filter → builder → text stage → record.
    private func capture(_ snapshot: PasteboardSnapshot, runtime: RuntimeCaptureState) async {
        let source = sourceResolver.resolve(snapshot, frontmost: frontmost.current())
        if case let .skip(reason) = filter.evaluate(types: snapshot.types, source: source, rules: rules, runtime: runtime) {
            emit(.skipped(reason))
            return
        }
        let clip: NewClip
        do {
            guard let built = try builder.build(snapshot, source: source, now: now()) else {
                emit(.skipped(.unsupported))
                return
            }
            clip = built
        } catch {
            logFailure("build", error)
            return
        }
        let isText = clip.kind == .text || clip.kind == .richText
        if isText, case let .skip(reason) = filter.evaluate(text: clip.searchText, ignoring: ignorePatterns) {
            emit(.skipped(reason))
            return
        }
        do {
            let outcome = try await recorder.record(clip, policy: rules.retention)
            currentItem = outcome.id
            switch outcome {
            case let .inserted(id, _): emit(.recorded(id, kind: clip.kind))
            case let .merged(id, _): emit(.merged(id))
            }
            if !outcome.evicted.isEmpty {
                emit(.evicted(outcome.evicted))
            }
        } catch {
            logFailure("record", error)
            if (error as? any DiskFullReporting)?.isDiskFull == true {
                emit(.diskFull)
            }
        }
    }

    /// Compiles the ignore list; invalid entries are logged by position only and
    /// skipped (F-40 AC2).
    private static func compile(_ patterns: [String], logger: Logger) -> RegexIgnoreStage {
        let stage = RegexIgnoreStage(patterns: patterns)
        if !stage.invalidPositions.isEmpty {
            let positions = stage.invalidPositions.map(String.init).joined(separator: ", ")
            logger.notice("invalid ignore patterns at positions \(positions, privacy: .public) are skipped")
        }
        return stage
    }

    func emit(_ event: MonitorEvent) {
        continuation.yield(event)
    }

    /// Logs the failing step and the error's type only: an error description could
    /// quote content (architecture §6).
    func logFailure(_ step: String, _ error: any Error) {
        logger.error("\(step, privacy: .public) failed: \(String(reflecting: type(of: error)), privacy: .public)")
    }
}

/// Whether the first clipboard read in macOS's "Default" state is allowed (T-111).
/// Set from the main actor without awaiting, read by the monitor; lock-protected.
public final class FirstReadPermission: Sendable {
    private let allowed = OSAllocatedUnfairLock(initialState: false)

    public init() {}

    public var isAllowed: Bool {
        allowed.withLock { $0 }
    }

    public func set(_ value: Bool) {
        allowed.withLock { $0 = value }
    }
}
