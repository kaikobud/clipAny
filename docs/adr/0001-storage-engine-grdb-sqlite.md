# ADR-0001: Storage engine is GRDB 7 (SQLite with `secure_delete`), not SwiftData

- **Status:** Accepted, 2026-11-14 (Stage 2, attempt 1)
- **Requirements weighed:** F-65 (secure deletion), NFR-13 (scrubbed content, 0600/0700), NFR-18 (transactional, crash-safe), NFR-19 (cold start with 9,999 items), NFR-04 (RSS), NFR-11 (no disk writes for secrets), EC-02 (100 MB images), EC-24 (evicted content left in the file), Open Question 13.
- **Extra dependency:** yes. This ADR is the required justification for adding `groue/GRDB.swift` (see also ADR-0004).

## Context

clipAny keeps up to 9,999 unpinned items plus pins, snippets and image originals of up to about 100 MB. The store must:

1. **Scrub deleted bytes** (F-65, NFR-13, EC-24). Acceptance test F-65 AC1: after delete, evict or clear, `grep -a "ZZ-SECRET-123"` over every file in `~/Library/Application Support/clipAny/` finds nothing once the app has quit. With plain SQLite a deleted row stays in a free page, and in WAL mode it also stays in old WAL frames until the next checkpoint.
2. **Be crash-safe and transactional** (NFR-18: kill -9 during 100 rapid copies leaves an intact database).
3. **Start fast** (NFR-19: status item in <1 s, first popup in <300 ms with 9,999 items) by loading only lightweight row summaries and never loading blobs eagerly.
4. **Fit Swift 6 strict concurrency.** Storage runs off the main actor, and only `Sendable` values cross actor boundaries.
5. **Be testable** with a fast in-memory store, and offer an explicit **migration story**: P2 columns are added in M5 by a real migration (T-091).

## Decision

Use **GRDB 7.x** over the **system SQLite**, configured like this:

- A `DatabasePool` in **WAL** mode for the on-disk store. Readers (popup list, search-index build) never block the writer (monitor).
- These run on **every connection** through `Configuration.prepareDatabase`:
  - `PRAGMA secure_delete = ON`: SQLite overwrites deleted content with zeros in b-tree pages and freelist pages.
  - `PRAGMA foreign_keys = ON`: representation rows cascade with their item.
- **WAL scrubbing:** after every transaction that deletes content (delete, evict, clear, expiry, import-replace), `HistoryStore` schedules `PRAGMA wal_checkpoint(TRUNCATE)`, debounced to 1 s and run unconditionally on quit. That moves the zeroed pages into the main file and truncates the `-wal` file to 0 bytes, so no older WAL frame holding the deleted payload survives. The truncation needs every running read to end, so connections have a 5 s busy timeout (T-092); without one SQLite refuses it at once.
- Large representations (>256 KB) live in files under `blobs/`. They are overwritten with zeros, then unlinked, inside the same use case (ADR-0010).
- File modes: the directory is `0700`. The database, `-wal`, `-shm` and blobs are `0600`. They are set at creation and re-asserted at every launch.
- Schema changes go through GRDB's `DatabaseMigrator`, with named, append-only migrations (`v1_initial`, `v2_p2Extras`, …). In DEBUG, `eraseDatabaseOnSchemaChange` stays **off**: migrations are tested against fixture databases instead.
- Records are `Sendable` structs (`ItemRecord`, `RepresentationRecord`) that conform to `FetchableRecord & PersistableRecord`. They never leave the `ClipHistory` module. Callers receive the `Sendable` DTOs from `ClipShared` (`ClipSummary`, `ClipContent`).
- Concurrency: `HistoryStore` is a `final class HistoryStore: HistoryStoring, Sendable` that wraps a `DatabaseWriter` (which is `Sendable` in GRDB 7) and uses GRDB's `async` `read`/`write`. No `ModelContext`-style non-Sendable context exists, so nothing needs an actor hop to isolate it. Change streams use `ValueObservation` and are exposed as `AsyncThrowingStream<[ClipSummary], Error>`.
- Tests use `DatabaseQueue()` (in-memory) with the same migrator. Integration tests that grep the disk use a temporary directory.
- Version pinning: `.upToNextMajor(from: "7.0.0")`, with `Package.resolved` committed. CI builds with the oldest supported toolchain (ADR-0012), so a GRDB bump that needs a newer Xcode fails CI before merge.

## Alternatives considered

| Option | Secure deletion (F-65) | Swift 6 fit | Large blobs | Migrations | Testability | Verdict |
|---|---|---|---|---|---|---|
| **SwiftData** | Not controllable. `ModelConfiguration` has no SQLite pragma option. `@Attribute(.externalStorage)` writes blobs to a hidden `_EXTERNAL_DATA` folder that Core Data garbage-collects lazily, so deleted image files linger after a delete. Persistent history keeps tombstones. The WAL can't be checkpointed or truncated from the public API. | `ModelContext` and `@Model` objects are not `Sendable`. Would need a `@ModelActor` plus mapping every model to DTOs before crossing actors, and `PersistentIdentifier` hand-offs. | External storage works, but the timing of deletion is opaque. | `VersionedSchema` / `SchemaMigrationPlan`. Workable, but custom stages are hard to test in isolation, and macOS 14.0–14.x had several migration and predicate defects. | In-memory config is available. | **Rejected.** It cannot meet F-65 / NFR-13, which is the deciding factor. |
| Core Data (SQLite store) + `NSSQLitePragmasOption ["secure_delete": "ON"]` | Pragma possible. The external binary data files have the same lazy-deletion problem. WAL truncation needs a private-ish `journal_mode` dance. | `NSManagedObject` not `Sendable`. Same DTO mapping cost. | Same as SwiftData. | Mapping models / lightweight migration. | OK | Rejected: same blob problem and more ceremony for no gain. |
| Raw SQLite C API | Full control | We would write our own Sendable wrapper, statement cache, migrations and observation. | Full control | Hand-written | OK | Rejected: reimplements GRDB with more risk. |
| One JSON / plist file per item | Delete = unlink. No free-page problem. | Easy | Fine | Ad hoc | OK | Rejected: no transactions (NFR-18), slow sorted queries and eviction at 9,999 items, no indexes. |

## Consequences

- **Positive:** F-65 / NFR-13 are achievable and testable from M1, without waiting for the P2 milestone. Exact SQL control over indexes keeps NFR-19 cold-start reads to an indexed summary query that excludes blob columns. Swift 6 fit is natural. In-memory tests are fast. Migrations are explicit and fixture-tested.
- **Negative:** one more third-party dependency (MIT, no transitive dependencies, no networking; verified by `DependencyAuditTests`, T-042). We write SQL and record mappings ourselves. `secure_delete` and the TRUNCATE checkpoint add write I/O on deletes. The cost is bounded: deletes are rare and checkpoints are debounced.
- **Residual risk:** SSD wear-levelling and APFS copy-on-write mean a scrubbed page or blob can survive in unallocated flash or snapshots. That is outside what an app can control. Settings › Advanced › "About secure deletion" says so, and the F-65 acceptance test (grep over files) is what we guarantee. Time Machine copies taken before a delete can't be scrubbed either. We exclude the data directory from backups (`URLResourceValues.isExcludedFromBackup = true`) so that this doesn't happen by default.
