# ADR-0011: One `PasteboardService` actor owns `NSPasteboard`, and `ClipboardMonitor` polls with an injected `Clock`

- **Status:** Accepted, 2026-11-14
- **Requirements weighed:** F-01 AC1 / AC3, NFR-03 (idle CPU <1%), NFR-05 (polling and reads off the main thread; 0 hangs >250 ms), NFR-06 (10 MB copy, no hang), EC-13 (sleep/wake), EC-25 (own writes), EC-32 (changeCount changes mid-read), F-42, Swift 6 strict concurrency.

## Context

`NSPasteboard` isn't `Sendable`, and Apple documents no thread-confinement rule for it. In practice it can be used from any **single** thread at a time, because it is an IPC client. Polling `changeCount` is the only public change signal, since macOS has no pasteboard notification. Reading a 10 MB copy on the main thread would hang the UI.

## Decision

- **`actor PasteboardService: PasteboardAccessing`** (`ClipMonitor`) is the **only** code that touches `NSPasteboard.general`.
  - It receives a `@Sendable () -> any RawPasteboard` factory, and creates the adapter inside its own isolation. The non-Sendable object therefore never crosses a boundary.
  - Reads (`changeCount()`, `types()`, `snapshot(limits:)`) and writes (`write(_:mode:)`, `clear()`) are serialized on the actor's executor, which is off main.
  - `Paster` writes through the same actor.
  - Each write records the resulting `changeCount` in `selfWrittenChangeCounts` (a ring of 8), so the monitor can recognise clipAny's own writes (EC-25).
- **`snapshot(limits:)` reads all types in one pass:**
  - It checks the privacy markers **first** from `types` and returns `.skippedPrivate` without reading any data when one is present (NFR-11).
  - For each `NSPasteboardItem` it reads every type except known-huge or irrelevant ones (`com.apple.pasteboard.promised-file-url`, dynamic `dyn.*`).
  - It compares `changeCount` before and after. If the count moved, it retries once, and after the second mismatch it returns `.unstable` and gives up (EC-32).
  - The result is a `Sendable` `PasteboardSnapshot` value (`[[TypedData]]` plus the type set plus `changeCount`).
- **`actor ClipboardMonitor`** runs one long-lived `Task` that loops:
  ```swift
  while !Task.isCancelled {
      try await clock.sleep(for: interval, tolerance: interval / 5)   // coalesced wakeups → idle CPU
      await tick()                                                     // changeCount compare; read & pipeline only on change
  }
  ```
  - `clock` is `any Clock<Duration>`: `ContinuousClock` in production, `ManualClock` in tests (`ClipTestSupport`).
  - `interval` comes from settings (100–2,000 ms, default 500). Changing it restarts the loop.
  - Sleep/wake: the App forwards `NSWorkspace.willSleepNotification` → `pause()` and `didWakeNotification` → `resume()`. `resume()` runs an immediate `tick()` (EC-13).
- **Pipeline per change**, all off main: `snapshot` → `CaptureFilter.evaluate(snapshot, rules, source)` (a pure function) → `ClipBuilder.build(snapshot)` (hashing, title, thumbnail) → `HistoryStoring.record`. Each stage returns `Sendable` values. Results go out as an `AsyncStream<MonitorEvent>` (`.recorded(ItemID)`, `.merged(ItemID)`, `.skipped(SkipReason)`, `.forgotten(ItemID)`, `.tooLarge(bytes)`), which the App forwards to notifications (F-59), the menu bar title (F-48) and OCR (F-18).
- **Source app:** `FrontmostAppTracker` (`@MainActor`) observes `NSWorkspace.didActivateApplicationNotification` and publishes the latest `AppIdentity` into an `OSAllocatedUnfairLock<AppIdentity?>` (macOS 13+). The monitor reads it from its own isolation without hopping to main. The `org.nspasteboard.source` type in the snapshot overrides it (F-32 AC3).

## Alternatives considered

- **Polling on the main run loop with a `Timer`:** violates NFR-05. Rejected.
- **A `DispatchSourceTimer` on a private queue with `@unchecked Sendable` state:** works, but is harder to test deterministically than `Clock`, and goes around actor isolation. Rejected.
- **Separate pasteboard handles for reader and writer:** two objects could talk to the pasteboard server concurrently, so self-write detection becomes racy. Rejected.

## Consequences

- Deterministic tests: advance `ManualClock`, mutate `FakePasteboard`, and assert on the events.
- Every pasteboard call is an `await`. `Paster` (`@MainActor`) awaits the actor's `write`, which is cheap because only write calls happen there. Data was already loaded from the store off main.
