# ADR-0005: In-memory search index with exact, fzf-v1-style fuzzy, ICU regex and a mixed cascade

- **Status:** Accepted, 2026-11-14
- **Requirements weighed:** F-14, F-15 AC1–AC7, F-16 (highlight ranges), F-18 (OCR text searchable), NFR-02 (<50 ms p95 per keystroke at 1,000 items), NFR-06 (index at most the first 100,000 characters), NFR-07 / EC-19 (long fuzzy queries never crash; fall back to exact), EC-21 (search runs on committed text only).

## Context

Search runs on every keystroke. The budget is 50 ms p95 at 1,000 items, including some items up to 100,000 characters. Highlighting needs character ranges inside the **row title** (the first line), while matching runs over the whole searchable text (F-14 AC2: "zebra" at position 4,500 must match). SQLite FTS5 would need a second copy of the content in shadow tables (more to scrub for F-65), has no fuzzy or ICU-regex mode, and its tokeniser would change the semantics of "exact substring".

## Decision

1. **`SearchIndex` actor** (`ClipSearch`) holds `[SearchDocument]` in memory:
   ```swift
   public struct SearchDocument: Sendable, Equatable {
       public let id: ItemID
       public let title: String      // display title (first line, sanitised), ≤ 1,000 chars
       public let text: String       // searchable text, prefix-capped at 100,000 Characters (NFR-06)
       public let ocrText: String?   // F-18, appended to the haystack
   }
   ```
   The store builds the index once at launch (off main), then updates it incrementally on record, delete and OCR completion. The index never holds blobs.
2. **One protocol, four engines:**
   ```swift
   public protocol SearchEngine: Sendable {
       /// Returns hits in document order (stable); engines that score set `score`.
       func search(_ query: String, in documents: [SearchDocument]) async throws -> [SearchHit] // throws CancellationError only
   }
   public struct SearchHit: Sendable, Equatable {
       public let id: ItemID
       public let score: Int
       public let titleHighlights: [Range<Int>]   // UTF-16 offsets into `title`
   }
   ```
   - **Exact** (`ExactSearchEngine`): case-insensitive literal substring, using `String.range(of:options: [.caseInsensitive, .literal])` on `text` and then on `ocrText`. O(n·m) worst case and close to O(n) in practice (Foundation uses a two-way search for literal options). Highlights are every non-overlapping occurrence in `title`.
   - **Fuzzy** (`FuzzySearchEngine`): our own **fzf v1-style** matcher. A forward greedy scan finds the first subsequence end, then a backward scan from that end finds the tightest start, so the work is O(n) per document. Over the tight window, the score adds +16 per match, +8 per consecutive match, +8 at a word boundary or camelCase hump, and +16 for the first character of the haystack, and subtracts 3 for opening a gap and 1 for each extra gap character. Case-folded comparison runs on `Unicode.Scalar` lowercase mappings. **Query limit:** if the query is longer than 64 scalars (`FuzzySearchEngine.maxQueryLength`), the engine delegates to `ExactSearchEngine` (NFR-07, EC-19). The matcher never allocates a matrix, so there's no O(n·m) memory blow-up. Fuzzy results are ordered by score descending, with ties broken stably by list order.
   - **Regex** (`RegexSearchEngine`): `NSRegularExpression(pattern:options: [.caseInsensitive])`, compiled once per query **inside** the engine call so the non-Sendable object never crosses an isolation boundary. An invalid pattern returns `[]` (F-15 AC4). `^`/`$` anchor to the whole string by default, without `.anchorsMatchLines`, so `^\d{3}-\d{4}$` matches "555-1234" but not "call 555-1234" (AC3). Matching runs over `text`, then `ocrText`. Highlights come from `matches(in: title)`.
   - **Mixed** (`MixedSearchEngine`): exact, then fuzzy if exact is empty, then regex if fuzzy is empty. Later stages are **not run** once a stage has results (AC5–AC7). Implemented by composition over the three engines.
3. **Grouping and order:** the engine returns hits. `PopupViewModel` keeps the pin grouping (F-27). Within a group, Exact and Regex keep the active sort order, and Fuzzy orders by score.
4. **Meeting <50 ms:**
   - Searches run on a background task, off the main actor. Each keystroke cancels the previous task (`Task.cancel` plus `try Task.checkCancellation()` every 64 documents).
   - **Incremental narrowing:** if the new query extends the previous one in Exact or Fuzzy mode, only the previous hits are searched.
   - The 100,000-character cap per document bounds the worst case.
   - `title` highlights are computed only for hits; the title is short.
   - Search uses committed text only. Marked IME text is not searched (EC-21).
   - Measured by `SearchPerformanceTests` (T-075) on the standard fixture (1,000 items: 900 text with a realistic length mix, 1% of them 100 KB, plus 100 images with OCR text).

## Alternatives considered

- **SQLite FTS5:** a second copy of the content to scrub, no fuzzy or ICU-regex mode, and tokeniser semantics differ from "contains". Rejected.
- **Smith-Waterman / fzf v2 (O(n·m) DP):** better optimal alignment, but a quadratic worst case on 100,000-character documents risks NFR-02, and long queries risk memory (EC-19). Rejected. v1 is good enough for one-line clipboard titles.
- **Swift `Regex`:** slower than ICU on large inputs, and its syntax differs from the ICU syntax that F-40 already uses for ignore rules. Rejected for consistency.
- **Third-party fuzzy library:** see ADR-0004.

## Consequences

- RAM scales with the searchable text, capped at 100,000 characters per item. At the NFR-04 fixture (1,000 text items, mostly short), the index is well under 10 MB.
- A pathological regex can still be slow on one 100,000-character document. Cancellation bounds the user-visible impact to the current keystroke.
- Highlights don't show a match that lies only beyond the first line or only in OCR text. The row is still listed, and the preview (F-31) shows the full text.
