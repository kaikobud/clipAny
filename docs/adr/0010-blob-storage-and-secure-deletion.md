# ADR-0010: Hybrid content storage (inline ≤256 KB, file blobs above) with scrub-on-delete

- **Status:** Accepted, 2026-11-14
- **Requirements weighed:** F-03 ("rich data loads lazily"), F-04, EC-01 / EC-02 (10–100 MB items), F-65 / NFR-13 / EC-24 (scrubbing), NFR-04 (RSS), NFR-09 (single data directory), NFR-19.

## Context

Clipboard representations vary enormously in size:
- A few bytes for a short text.
- Tens of KB for RTF or HTML.
- 2–10 MB for screenshots.
- 100 MB or more for a large TIFF (EC-01, EC-02).

ADR-0001 puts metadata in SQLite with `secure_delete`. Forces and constraints:
- **Size versus SQLite.** Very large values stored inline inflate the WAL. Every scrubbing delete then rewrites as many zeroed pages as the blob occupied, which makes deletes and checkpoints slow.
- **Fast list loading.** The list must load without touching any representation bytes (NFR-19 cold start, NFR-04 memory). Rich data must load lazily (F-03).
- **Scrubbing.** Every deletion path must leave no recoverable bytes in the data directory (F-65 AC1, NFR-13, EC-24).
- **Crash safety.** A crash between writing a file and committing its row must not lose history or leave orphaned content (NFR-18).
- **One location.** Everything must stay inside the one data directory with mode 0600 files (NFR-09, NFR-13).

## Decision

- Each pasteboard representation becomes a `representation` row.
  - If `byteSize ≤ 256 KB`, the bytes go in `inlineData BLOB`.
  - Otherwise they go to `blobs/<UUIDv4>.bin` (mode 0600), and the row stores `blobName`. Names are random, not content hashes, so a file name never reveals content identity.
  - A blob is referenced by exactly one representation row. Nothing is shared, which keeps deletion simple.
- Thumbnails (PNG, longest side ≤ 400 px, so ≤200 pt @2x for F-51's maximum) live inline in `item.thumbnail`. They are created off main with `CGImageSourceCreateThumbnailAtIndex` (EC-02).
- **Writes:** blob files are written to `blobs/.tmp-<uuid>` (0600), `fsync`ed, and renamed into place **before** the DB transaction that references them commits. If the transaction fails, the temp or renamed file is scrubbed. The orphan sweep (below) deletes leftovers after a crash (NFR-18).
- **Deletes** (item delete, eviction, clear, expiry):
  1. In one transaction, read the `blobName`s of the doomed items, then `DELETE FROM item`, which cascades to `representation`. `secure_delete` zeroes the pages.
  2. After commit, `BlobStore.scrub(name)`: open the file, overwrite its full length with zeros in 1 MB chunks, `fsync`, truncate to 0, unlink.
  3. Schedule `wal_checkpoint(TRUNCATE)` (ADR-0001).
- **Orphan sweep** at launch and after `clear(.all)`: any file in `blobs/` that no row references, and any `.tmp-*` file, is scrubbed.
- **Loading:** `ClipSummary` (the list) never contains representation bytes. `content(for:)` loads representations on demand: when the user selects an item for copy or paste, or opens the preview (F-03 lazy, NFR-19).
- `NFR-11` is enforced **before** this layer: concealed, transient and auto-generated snapshots are dropped in `ClipMonitor` after reading only the type list (T-018). `BlobStore` and `HistoryStore` therefore never see them.

## Alternatives considered

- **Everything inline in SQLite:** a 100 MB TIFF inflates the WAL, and every secure-delete zeroes 100 MB of pages inside the DB file. Checkpoints become slow. Rejected.
- **Everything as files:** thousands of tiny files and no transactional link to rows. Rejected.
- **Content-hash blob names with sharing:** dedup across items is already handled at the item level (`contentHash UNIQUE`). Sharing would need reference counting, and hash names leak identity. Rejected.

## Consequences

- Blob scrubbing is best effort on APFS/SSD. The limits are documented in ADR-0001.
- The data directory contains `history.sqlite`, `history.sqlite-wal`, `history.sqlite-shm` and `blobs/`. `SecureDeletionTests` grep every one of them.
