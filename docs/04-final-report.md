# clipAny: Final verification report (Stage 4)

Stage 4, **attempt 2**, 2026-11-30. Commit under test: `22c3a5d` (`main`, cloned from the local repository); attempt 1 ran on `51130b7`. Host: Apple M5, macOS 27.2.1, Xcode 27.2, Swift 6.4.2. The CI toolchain (Xcode 16.3–16.4, Swift 6.1, `macos-15`) wasn't run for this commit (see §8).

## Verdict

**Attempt 2: done. No unresolved P0 or P1 gap.**

Attempt 1 (on `51130b7`) found three gaps, all now fixed and verified, each with tests that failed first:

| Gap | Severity | What | Fixed by |
|---|---|---|---|
| D-1 | P1 | "Quit clipAny" in the popup footer deadlocked the app; Erase all data's final quit hung the same way | T-117 (`a2b742a`) |
| D-2 | P2 | The Ignore tab's text fields had no visible box | T-118 (`00ca9fe`) |
| D-3 | P2 | The number fields in Storage and Advanced had no visible box (found during T-118) | T-119 (`22c3a5d`) |

Attempt 2 re-ran, on the final commit:
- the clean build and the full test suite (§3);
- the traceability audit (§1);
- the smoke-test steps the fixes touch (§4).

The performance numbers (§5) and the security review (§6) stand; no performance path changed.

The open manual checks (†) in `docs/release-checklist.md` are unchanged and stay open. So do B-1 (a CI pass on Xcode 16 / Swift 6.1 for the final commit) and the other before-tag checks.

## 1. Traceability audit

The audit takes every test named in `docs/traceability.md` and matches it to the sources and to the results of the clean clone's `make ci`. It covers 68 F-rows and 19 NFR-rows. The audit script is a scratch tool and isn't in the repository.

Attempt 2 named 595 tests, 11 more than attempt 1's 584: the T-117 to T-119 tests, some listed in several rows. The table shows attempt 2; attempt 1's numbers are in brackets.

| Result | Tests |
|---|---|
| Named test exists in the sources | 595 of 595 (584 of 584) |
| Passed in the clean clone's `make ci` (package tests and the Unit plan, including the UI suite) | 571 (560) |
| Performance plan or package performance tests, which `make ci` skips by design; they passed in the last `make perf` (combined gate attempt 2, 14/0/0, same app code) | 20 |
| Manual plan (`ManualUITests`, run only with `CLIPANY_MANUAL=1`): release checklist R-8, R-9, R-10 | 3 |
| `LaunchUITests.testAppLaunchesWithoutDockIconAndOneStatusItem`: skipped on macOS 26 and later; passed on CI's macOS 15 (runs 46172853846 and 46302273332). Its "one icon, no Dock icon" check also passed live (§4, step 1) | 1 |
| Failed, or named but missing | 0 |

Every F-ID and NFR-ID names at least one test, and every one of those tests is accounted for. The Status column in `docs/traceability.md` was stale (F-rows: 26 "In progress", 42 "Done"; NFR-rows: 6 "In progress", 12 "Done", 1 "Done with placeholders"). It now records this audit.

**Gap found outside the matrix (attempt 1):** no test exercised the popup footer's Quit. `LaunchUITests.testQuitMenuItemTerminatesTheApp` quits from the menu bar menu, a plain AppKit action, and is skipped on macOS 26 and later. That is how D-1 slipped through. Since T-117, `QuitUITests` covers the footer's Quit and Erase all data's quit, and runs on every macOS.

## 2. Parity with Maccy

The Maccy column comes from public sources only (`docs/01-requirements.md` §2, clean room). Totals after attempt 2: **58 Done, 9 Improved, 1 Partial, 0 Not done.**

- The Partial row is F-56: English only, the maintainer's decision (T-103). F-53 was Partial in attempt 1 because of D-1; it is Done since T-117.
- Live checks still open in the release checklist are named in the Notes column.

| ID | Feature | Priority | Maccy | clipAny | Notes |
|---|---|---|---|---|---|
| F-01 | Menu bar app & clipboard monitoring | P0 | Present | Done |  |
| F-02 | Plain-text capture | P0 | Present | Done |  |
| F-03 | Rich-text capture (RTF/HTML) | P0 | Present | Done |  |
| F-04 | Image capture | P0 | Present | Done |  |
| F-05 | File-URL capture | P0 | Present | Done |  |
| F-06 | Colours | P1 (swatch) / P2 (native colour type) | Present (HEX) / Assumption (native colour) | Improved | HEX swatch as in Maccy, plus a native colour item type (T-099). |
| F-07 | Saved content-type filter | P1 | Present | Done |  |
| F-08 | Global popup hotkey | P0 | Present | Done | Over a full-screen app: R-4 (open). |
| F-09 | History cycling | P1 | Present | Done |  |
| F-10 | "Paste previous item" second hotkey | P2 | Not present | Improved | Not in Maccy: a second hotkey that pastes the previous item (T-098). |
| F-11 | Popup position | P0 | Present | Done |  |
| F-12 | Display selection & on-screen clamping | P1 | Present | Done | Two-display check is R-10 (open); this Mac has one display. |
| F-13 | Open from menu bar icon | P0 | Present | Done |  |
| F-14 | Type-to-search | P0 | Present | Done |  |
| F-15 | Search modes | P1 | Present | Done |  |
| F-16 | Highlight matches | P1 | Present | Done |  |
| F-17 | Search-field behaviour | P1 | Present | Done | Japanese IME commit: R-9 (open). |
| F-18 | OCR search in images | P1 | Present | Done |  |
| F-19 | List navigation | P0 | Present | Done |  |
| F-20 | Quick select ⌘1…⌘9 | P0 | Present | Done |  |
| F-21 | Copy selected item | P0 | Present | Done |  |
| F-22 | Paste selected item | P0 | Present | Done |  |
| F-23 | Paste without formatting | P0 | Present | Done |  |
| F-24 | Paste automatically (auto-paste) | P0 | Present | Done | Real TCC flow: R-5 (open). |
| F-25 | Delete item | P0 | Present | Done |  |
| F-26 | Pin / unpin | P0 | Present | Done |  |
| F-27 | Pin placement | P1 | Present | Done |  |
| F-28 | Pin shortcut keys | P1 | Present | Done |  |
| F-29 | Pin rename / edit / reorder | P1 | Present | Done |  |
| F-30 | Pins survive "Clear" | P0 | Present | Done |  |
| F-31 | Preview panel | P1 | Present | Done |  |
| F-32 | Source-app tracking & icon | P1 | Present | Done |  |
| F-33 | Open Preferences | P0 | Present | Done |  |
| F-34 | Close popup | P0 | Assumption | Done |  |
| F-35 | History size limit | P0 | Present | Done |  |
| F-36 | Sort order | P1 | Present | Done |  |
| F-37 | De-duplication & copy count | P0 | Present | Done |  |
| F-38 | Ignore by application | P0 | Present | Done |  |
| F-39 | Ignore by pasteboard type | P0 | Present | Done | A concealed copy left no trace on disk (smoke step 15). |
| F-40 | Ignore by regex | P1 | Present | Done | Works (smoke step 14); the pattern field has a visible box since T-118 (D-2). |
| F-41 | Pause recording / ignore next copy | P0 (pause) / P1 (next copy) | Present | Done |  |
| F-42 | Forget cleared secrets | P0 | Present | Done |  |
| F-43 | Clear history | P0 | Present | Done |  |
| F-44 | Clear on quit | P1 | Present | Done | Works with the menu's Quit (smoke step 18) and, since T-117, the footer's Quit (attempt 2). |
| F-45 | Clear system clipboard on clear | P1 | Present | Done |  |
| F-46 | Show/hide menu bar icon | P1 | Present | Done |  |
| F-47 | Menu bar icon style | P1 | Present | Done |  |
| F-48 | Recent copy in menu bar | P1 | Present | Done |  |
| F-49 | Popup size | P1 | Present | Done |  |
| F-50 | Visible item count / text truncation | P1 | Present (count replaced by resizing in 2.0) | Done | Maccy replaced the count by resizing in 2.0; clipAny has both, plus a "more lines" flag. |
| F-51 | Image row height | P1 | Present | Done |  |
| F-52 | Show special whitespace symbols | P1 | Present | Done |  |
| F-53 | Header / footer visibility | P1 | Present | Done | Clear, Settings, About and Quit shown; their shortcuts work. The footer's Quit hung in attempt 1 (D-1); fixed by T-117. |
| F-54 | Launch at login | P0 | Present | Done | Live check on a signed build is release-checklist R-3 (open). |
| F-55 | Automatic updates (Sparkle) | P1 | Present (framework: Assumption) | Done | Sparkle 2.10.1 with EdDSA. Feed URL and public key are placeholders until S-6/S-9; live update check is R-12 (open). |
| F-56 | Localization | P1 | Present | Partial | String Catalogs and pseudo-localisation in place, but English only by the maintainer's decision (T-103); Maccy ships many languages. |
| F-57 | VoiceOver accessibility | P1 | Present | Done | Automated accessibility audits pass; the VoiceOver script is R-15 (open). |
| F-58 | Create item from search text | P1 | Present | Done |  |
| F-59 | Notifications | P1 | Present | Done |  |
| F-60 | Shortcuts.app actions | P1 | Present | Done | Live check in Shortcuts.app is R-11 (open). |
| F-61 | Universal Clipboard control | P1 | Present (via type list) | Done | Live check with an iPhone is R-8 (open). |
| F-62 | JSON export / import | P2 | Not present | Improved | Not in Maccy. |
| F-63 | Per-item expiry | P2 | Not present | Improved | Not in Maccy. |
| F-64 | Favorites / snippets group | P2 | Not present | Improved | Not in Maccy. |
| F-65 | Secure deletion | P2 | Not present | Improved | Not in Maccy. |
| F-66 | Maximum item size | P2 | Not present | Improved | Not in Maccy. |
| F-67 | Protected (non-evictable) items | P2 | Not present | Improved | Not in Maccy. |
| F-68 | Save image to file | P2 | Not present | Improved | Not in Maccy (T-100). Save-panel focus check is R-17 (open). |

## 3. Clean build from scratch

### Attempt 2 (`22c3a5d`)

A fresh `git clone` of the local repository at `22c3a5d`, with its own DerivedData. `CLIPANY_ALLOW_ANY_XCODE=1 make ci` ran twice:

- **First run, 16:52–17:07: failed in `test-unit`.** 4 of 180 tests failed, all accessibility audits: `testPopupPassesAudit`, `testDiskFullNoticePassesAudit`, `testMissingFileBadgeAndNoticePassAudit`, `testPasteboardAccessNoticePassesAudit`.
  - Every finding was the same element: an unlabelled "dialog" of 84 × 77 pt inside clipAny's process, near the popup search field's caret. It isn't one of clipAny's controls.
  - The same element appeared in the seventh session (T-112).
  - The 4 tests alone on the clone's build failed again at 17:12, with the Mac idle.
  - At 17:15, one of them passed on the repository's build of the same commit, which had passed the whole suite twice at 16:24–16:51 (T-119 gate).
  - At 17:20 all 4 passed on the clone's build.

  So it was transient and not caused by the code. It is most likely a system overlay near the text cursor, such as the input-source indicator (this Mac has U.S., Bangla and ABC enabled); that is not proven. No test was changed or skipped.
- **Second run, 17:21–17:35: exit 0, all 11 steps passed.**
  - Package tests: 666.
  - Unit plan: 178 passed, 0 failed, 2 skipped, of 180, including `QuitUITests` and the four audits.
  - Coverage: ClipHistory 95.73 %, ClipMonitor 95.00 %, ClipPaster 95.38 %, ClipSearch 99.45 %.
  - module-deps ok; release-dry-run ok.
  - Bootstrap downloaded and hash-checked all four pinned tools; the only warnings were select-xcode's local-Xcode notes.

The archived binary is unchanged in kind:
- `lipo -info` arm64 (thin); `file` Mach-O 64-bit executable arm64;
- `codesign`: `flags=0x10002(adhoc,runtime)`, `Signature=adhoc`, `TeamIdentifier=not set`; the only entitlement is `disable-library-validation`;
- `LSMinimumSystemVersion` 14.0; the placeholder feed;
- the ZIP and DMG checksums verify.

### Attempt 1 (`51130b7`)

The run used a fresh `git clone` of the local repository at `51130b7`, with its own DerivedData. The command was `CLIPANY_ALLOW_ANY_XCODE=1 make ci`, 03:06–03:23. It exited 0 with **all 11 steps passed**. The only warnings were select-xcode's two notes that the local Xcode isn't the CI toolchain.

| Step | Result |
|---|---|
| bootstrap | All four pinned tools downloaded from GitHub and matched their pinned SHA-256 (XcodeGen 2.46.0, SwiftLint 0.65.1, SwiftFormat 0.64.6, actionlint 1.7.12) |
| generate, lint, format-lint, build | Passed. Packages resolved to the pinned versions (GRDB 7.12.0, KeyboardShortcuts 2.4.0, Sparkle 2.10.1) |
| lipo (Debug app) | `check-architectures: ok`: 3 files, arm64 only |
| Package tests | 664 passed |
| Unit plan (app tests and the whole UI suite) | 174 passed, 0 failed, 2 skipped, of 176. The 2 skips are the `LaunchUITests` tests skipped on macOS 26 and later |
| Coverage | ClipHistory 95.62 %, ClipMonitor 95.00 %, ClipPaster 95.38 %, ClipSearch 99.59 % (gate 80 %) |
| module-deps | ok: 14 targets; UI targets never reach ClipHistory or GRDB |
| release-dry-run | Archived the ad-hoc Release build (version 0.0.0, placeholders) and never started it. `verify-signature --adhoc-release` ok on the app, the ZIP and the DMG. The checksum file verifies |

The checks on the archived binary (`clipAny.xcarchive/Products/Applications/clipAny.app`):

- `lipo -info`: `Non-fat file … is architecture: arm64`. `file`: `Mach-O 64-bit executable arm64`.
- `codesign -dv --entitlements -`: `flags=0x10002(adhoc,runtime)`, `Signature=adhoc`, `TeamIdentifier=not set`. The only entitlement is `com.apple.security.cs.disable-library-validation`.
- `Info.plist`: `com.clipany.app`, `LSMinimumSystemVersion` 14.0, `SUFeedURL` still the placeholder `https://updates.example.invalid/appcast.xml`.
- Sparkle's prebuilt binaries in `Contents/Frameworks` are universal (x86_64 and arm64), as Sparkle ships them; clipAny's own binary is arm64 only.

## 4. Manual smoke test

### Attempt 2 re-run (`22c3a5d`, the clean clone's Debug build)

Only the steps the fixes touch were re-run, live, with data in the scratchpad. The Debug preferences were backed up and restored afterwards.

| Check | Result |
|---|---|
| A footer button (Settings…), then ⇧⌘C (the D-1 symptom) | **Pass.** Settings opened and closed; ⇧⌘C opened the popup |
| Settings › Ignore: type a pattern into the boxed regex field and add it (step 14, D-2) | **Pass.** The pattern was saved |
| Settings › Storage: type 150 into the boxed History size field (step 17, D-3) | **Pass.** `historySize = 150` |
| "Clear history on quit" on, a pin, then the footer's Quit (steps 6 and 18, D-1) | **Pass.** It quit at once ("cleared 1 items (unpinned)", exit 0); only the pin remained; `integrity_check` ok |
| Erase all data's quit (D-1) | **Not run live:** it would relaunch outside test mode, on the real data folder. Covered by `QuitUITests.testEraseAllDataTerminatesTheApp` (UI-test mode skips the relaunch) |

T-117's own live check, on the T-117 gate build, also passed: the footer's Quit with clear on quit, twice.

### Attempt 1 (`51130b7`)

The test used the clean clone's **Debug** build, started from the scratchpad with `CLIPANY_DATA_DIR` in the scratchpad. It used the real clipboard and hotkeys, with "Paste automatically" off. The maintainer did the steps; Claude checked the data folder (read-only), the clipboard and the app's log.

- The Debug preferences (`com.clipany.app.debug`) were backed up first and restored afterwards, with the maintainer's OK.
- The real `com.clipany.app` preferences stayed byte-identical to the backup, and `~/Library/Application Support/clipAny` stayed absent.

| # | Step | Result | Covered by |
|---|---|---|---|
| 1 | First launch | **Pass.** One menu bar icon, no Dock icon. The data folder was created 0700, its files 0600. No clipboard explainer and no macOS prompt appeared: this Mac's state for `com.clipany.app.debug` wasn't "Default" (noted for R-18) | `AppLaunchTests.testActivationPolicyIsAccessory`, `StatusItemControllerTests.testCreatesExactlyOneStatusItem` |
| 2 | Copy plain text | **Pass.** A `text` item with only `public.utf8-plain-text` (put on the clipboard with `pbcopy`). A repeated copy of the same rich text raised its copy count to 2 (F-37) | `ClipBuilderTests.testPlainTextItem` |
| 3 | Copy rich text | **Pass.** `richText` with the RTF (bold run) and plain text | `ClipBuilderTests.testRTFKeepsRTFAndPlain` |
| 4 | Copy an image | **Pass.** 1107 × 1421 PNG, 2.06 MB, stored as a blob file (0600) with a thumbnail | `ClipBuilderTests.testImageItemHasThumbnailAndPixelSize` |
| 5 | Copy two files | **Pass.** One `file` item, `fileCount` 2, title "… +1" | `ClipBuilderTests.testThreeFilesOneItemTitlePlusTwo` |
| 6 | Open the popup by hotkey and by the menu bar icon | **Pass** (⇧⌘C at the pointer; a click under the icon) after a restart. **Found D-1 here:** after the footer's Quit had been clicked, ⇧⌘C, every footer button and a quit Apple event stopped working | `HotkeyServiceTests.testDefaultTogglePopupIsShiftCommandC`, `PopupCoordinatorTests.testStatusClickOpensAnchoredPopup` |
| 7 | Search in all four modes | **Pass.** Exact, Fuzzy, Regex and Mixed listed what they should, with matches highlighted | `ExactSearchEngineTests.testExactDoesNotFuzzyMatch`, `FuzzySearchEngineTests.testHloMatchesHelloWorld`, `RegexSearchEngineTests.testAnchoredPhonePattern` |
| 8 | ⌘1–9 | **Pass.** ⌘2 copied the second item (the file item) | `LocalShortcutMatcherTests.testCommandDigitsQuickSelect` |
| 9 | Pin and unpin | **Pass** (as seen by the maintainer; the final state is unpinned) | `HistoryStorePinTests.testPinMovesToPinnedGroup` |
| 10 | Delete | **Pass.** ⌥⌫ removed the image item and its blob file. The pin kept key B | `HistoryStoreDeleteTests.testDeleteRemovesItemAndRepresentations` |
| 11 | Paste; paste without formatting | **Pass.** ↩ then ⌘V pasted bold text. After ⌥⇧↩ the clipboard held only UTF-8 and UTF-16 text, no RTF | `PasterTests.testPastePlainWritesOnlyPlainText` |
| 12 | Auto-paste permission flow | **Pass with Accessibility faked** (`-ClipAnyFakeAccessibility untrusted`). With "Paste automatically" on, ↩ copied only and clipAny showed its explanation; no system prompt. The real TCC flow is R-5 | `AccessibilityPromptPolicyTests.testEnablingAutoPasteUntrustedShowsExplanationAndPrompts` |
| 13 | Ignore an app | **Pass.** A copy in TextEdit while it was ignored wasn't recorded | `CaptureFilterTests.testIgnoredAppNotRecorded` |
| 14 | Ignore a regular expression | **Pass.** `clipany-secret-123` wasn't recorded; `clipany-secret-x` was. **Found D-2 here** | `CaptureFilterTests.testRegexIgnoresMatchingText` |
| 15 | Concealed copy (password manager style) | **Pass.** "skipped a copy marked org.nspasteboard.ConcealedType"; the payload is in 0 files of the data folder | `PrivacyOnDiskTests.testConcealedPayloadNeverWrittenToDisk` |
| 16 | Clear history | **Pass.** Cancel kept everything; confirming cleared 11 unpinned items and kept the pin | `ClearHistoryTests.testClearUnpinnedWithConfirmationKeepsPins` |
| 17 | Settings kept after relaunch | **Pass.** History size 123 and "Screen centre" kept (the popup opened centred), and so were the items | `SettingsStoreTests.testValuesPersistAcrossInstances` |
| 18 | Clear on quit | **Pass** with the menu's Quit: "cleared 1 items (unpinned)" at quit; only the pin remained; `integrity_check` ok | `LifecycleCoordinatorTests.testClearOnQuitKeepsPins` |
| — | Launch at login | **Not run here:** needs a signed build in /Applications and a logout. See R-3 | `LoginItemControllerTests` |
| — | Real Accessibility (TCC) flow | **Not run here.** See R-5 | `AccessibilityPromptPolicyTests` |
| — | Multiple displays | **Not run here:** this Mac has one display. See R-10 | `PopupPlacementTests.testScreenCentreActiveScreenFollowsMouse` |
| — | Sleep/wake | **Not run here.** See R-14 | `ClipboardMonitorTests.testPauseOnSleepResumeChecksImmediately` |

### D-1 (P1): the footer's Quit deadlocks the app (fixed by T-117)

**What happens.** Clicking "Quit clipAny" in the popup footer leaves clipAny running, and from then on it does nothing that needs the main actor:
- ⇧⌘C does nothing (the hotkey's events are handled in a main-actor task);
- every footer button does nothing;
- a quit Apple event does nothing;
- only menu-bar-icon clicks still open and close the popup.

The app had to be ended with SIGTERM. The data was intact: `integrity_check` ok.

**Cause.** A `sample` of the hung app shows the chain: `FooterView`'s action runs as `Task { await viewModel.perform(action) }` → `PopupCoordinator.quit()` → `NSApp.terminate(nil)` → `applicationShouldTerminate`. `LifecycleCoordinator.shouldTerminate()` returns `.terminateLater` and starts a main-actor `Task` that finishes the history and then replies. AppKit waits for that reply in a nested event loop *inside the running main-actor job*. The main queue isn't drained recursively, so the finishing task never runs and the reply never comes. The menu's Quit works because AppKit calls `terminate:` from event dispatch, not from inside a main-actor job.

**Fix (T-117).** The production `terminate` hook (`AppTermination.request`) starts `NSApp.terminate` from the main run loop (`RunLoop.main.perform`), outside any main-actor job. The footer's Quit, Erase all data and the failed-open quit all go through it. Before the fix, `QuitUITests.testFooterQuitTerminatesTheApp` and `testEraseAllDataTerminatesTheApp` failed (no termination within 10 s), which confirmed the Erase all data hang.

**Same pattern (attempt 1, not run then):** `EraseAllDataService.eraseAllData()` calls `terminate()` at the end of an async main-actor function (after relaunching), and so does the failed-history-open path (`AppEnvironment.swift:352`). Both very likely hang the same way.

**Also:** `PopupController.toggle` logs a close by the menu bar icon as "popup closed (hotkey)", which is misleading in logs.

### D-3 (P2, found during T-118): the number fields in Storage and Advanced have no visible box (fixed by T-119)

Found while fixing D-2. These fields use `TextField(…).labelsHidden()` inside a labelled row, which the grouped form also draws as a borderless typing area:

- Storage: History size, Maximum age, Maximum item size;
- Advanced: Clipboard check interval.

In the smoke test (step 17) the maintainer still found History size, but nothing marks the field. Proposed as T-119.

### D-2 (P2): the Ignore tab's text fields have no visible box (fixed by T-118)

In Settings › Ignore, the grouped form shows "Regular expression" as a label at the left, with a borderless typing area to its right. Nothing marks where to click, and the maintainer couldn't find the field until told to click the empty space. The pasteboard-type field in the same tab is built the same way. The UI tests type into the field by its identifier, so they don't notice.

## 5. Performance

These numbers come from combined gate attempt 2 (2026-11-30, Apple M5, multiplier 1.0, `make perf` 14/0/0), with the maintainer's agreement. Since then only a package test and `ci.yml` changed before `51130b7`. T-117 to T-119 changed only the quit path and two Settings tabs, none of which a budget measures. **Every budget is met.**

| Budget | Measured | Limit |
|---|---|---|
| NFR-01 popup visible, 1,000 items | median 13.65 ms, p95 17.73 ms | 100 ms median |
| NFR-02 search p95 per keystroke | Exact 3.91, Fuzzy 0.65, Regex 20.62, Mixed 3.91 ms | 50 ms |
| NFR-03 idle CPU | 0.296 % | 1 % |
| NFR-04 RSS, 1,000 texts | 57.41 MB | 80 MB |
| EC-02 RSS after an 8K image (human decision 2026-11-23) | 107.77 MB | 110 MB |
| NFR-05/06 main-thread gap (100 copies / 10 MB copy) | 12.61 / 15.27 ms | 250 ms |
| NFR-19 first popup window, cold, 9,999 items | 252 ms | 300 ms |
| NFR-19 history listed, cold | 788 ms | 1,000 ms |
| NFR-19 status item | 187 ms | 1,000 ms |

CI's last `perf` job (run 46172853846, `macos-15`) also passed. The budgets are defined for an M1: on this M5, **B-2 (`make perf` on an M1, with 600 s idle CPU) stays open**.

## 6. Security review

| Area | Finding |
|---|---|
| Entitlements | `App/clipAny.entitlements` is empty. The ad-hoc release adds only `com.apple.security.cs.disable-library-validation` (`App/clipAny-AdHoc.entitlements`, passed on the command line), confirmed on the archived binary. Not sandboxed, by design (ADR-0003) |
| Hardened Runtime | On for the app (`ENABLE_HARDENED_RUNTIME: YES`; `flags=…runtime` on the archive). Off only for the UI-test runner, which isn't shipped |
| Signing | Ad hoc, not notarized (ADR-0016, no Developer ID). No Team ID, key, certificate or identity in the repository; only placeholders |
| Network | No network API in clipAny's code (`URLSession`, `NWConnection`, `URLRequest`, WebKit: none). The only URLs open System Settings. Sparkle is the only network user, and with the placeholder feed and key it stays stopped ("updates not configured … the updater stays stopped", seen live). No analytics or crash-reporting SDK; `DependencyAuditTests` allows only GRDB, KeyboardShortcuts and Sparkle. Live `nettop` over 24 h is R-6 |
| Data location | One folder, `~/Library/Application Support/clipAny/`: database, WAL and `blobs/`. Directory 0700, files 0600 (seen live), excluded from backups. `CLIPANY_DATA_DIR` is honoured only in DEBUG builds. Live `fs_usage` is R-7 |
| Concealed data | Concealed, transient and auto-generated copies are skipped before any data is read (seen live, §4 step 15) |
| Data wipe | `PRAGMA secure_delete = ON`. Deleted blobs are zero-filled before unlinking. Erase all data stops capture, scrubs and removes the folder, removes the preferences, then relaunches and quits; that quit hung in attempt 1 (D-1) and works since T-117 (`QuitUITests.testEraseAllDataTerminatesTheApp`) |
| Accessibility | The prompt is only asked for from `AccessibilityPrompter.swift`, after the user turns on auto-paste or clicks Grant access (seen with Accessibility faked, §4 step 12) |

## 7. Release readiness

| Item | State |
|---|---|
| README | Features, Download (with the not-notarized "Open Anyway" and Accessibility re-grant steps), Keyboard shortcuts, Privacy and data location, Build from source, Licence and third-party software, Security. Website URL is a placeholder (S-9) |
| LICENSE | MIT, "Copyright (c) 2026 Binary Code Lab" |
| CHANGELOG | Keep a Changelog format; everything is under "Unreleased". The first version and its entry are B-3 |
| CONTRIBUTING, SECURITY | Present; SECURITY's contact is a placeholder (private vulnerability reporting is one of the maintainer's repository settings) |
| App icon | Original, drawn by `scripts/make-app-icon.swift` |
| Release steps | Automated in `.github/workflows/release.yml` and `scripts/build-release.sh` / `verify-signature.sh` / `make-appcast.sh`, described in architecture §12.3, ADR-0016 and `docs/release-checklist.md`, with placeholders for the appcast URL and the Sparkle key. There's no single maintainer guide for the one-time setup (Sparkle keys, GitHub environments and variables, `gh-pages`); that is release-preparation item 4 |
| Release checklist | 34 rows. All open except R-1 (not used: no Developer ID). S-1 to S-4 have CI evidence but aren't signed off |

## 8. Known limitations and next steps

**Gaps from this report:** all fixed and verified.

1. **T-117 (P1):** every in-app quit finishes (D-1).
2. **T-118 (P2):** visible text fields in Settings › Ignore (D-2).
3. **T-119 (P2):** visible number fields in Storage and Advanced (D-3).

**Watch item:** the transient unlabelled 84 × 77 "dialog" near the search field's caret (§3) failed four accessibility audits twice on a freshly built app, and then went away. If it comes back, find out what the element is before touching the audits. **Explained 2026-12-01 (twelfth session):** it came back in T-121's first gate; a temporary UI test (deleted afterwards) recorded it: its only child is a button with identifier `Capslock` and label "Capslock Enabled". It is macOS's **Caps Lock indicator**, which macOS draws inside the app under the caret of a focused text field while Caps Lock is on. Caps Lock is system-wide, so pressing it in another app during a UI run puts the indicator into clipAny's windows. Not clipAny's element; the audits stay as they are, and Caps Lock off is a pre-run check for local UI runs.

**Known limitations (accepted or by design):**

- English only (T-103).
- No disk-size limit for the history (accepted 2026-11-24).
- Not notarized: Gatekeeper's "Open Anyway" on first launch, and Accessibility must be granted again after each update (README, R-19, R-20).
- Apple Silicon only, macOS 14 or later.
- No iCloud sync.

**Open before any tag:**

- B-1: CI green on `macos-15` / Xcode 16 / Swift 6.1 for the final commit. `51130b7` has no CI result; Actions minutes are used up until the monthly reset.
- B-2: `make perf` on an M1.
- B-3: version and CHANGELOG.
- B-4: Unit plan on macOS 14.
- S-1 to S-9: the one-time setup.
- R-2 to R-20: the draft-release checks.
