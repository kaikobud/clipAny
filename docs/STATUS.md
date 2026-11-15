# clipAny — Pipeline Status

Maintained by the Coordinator. One row per gate attempt.

## Current state

| Stage | Owner | State |
|---|---|---|
| 1 — Requirements | info-gatherer | **PASS** (attempt 2) |
| 2 — Architecture & backlog | architect | **PASS** (attempt 2) |
| 3 — Implementation (M0–M5) | task-executor | M0 **PASS**; M1 in progress (batches 1–3 PASS; batch 4: T-033…T-039) |
| 4 — Final verification | Coordinator | Not started |

## Gate log

| Timestamp (local) | Stage / Task | Attempt | Result | Defects / notes |
|---|---|---|---|---|
| 2026-11-14 | Setup | 1 | PASS | Repo initialised, agent definitions and STATUS.md created |
| 2026-11-14 | Stage 1 — Gate 1 | 1 | FAIL | Structure, coverage, sources, privacy and edge cases all pass. Defects: (1) Accessibility-request rule contradicts itself across F-22 AC2 / F-24 AC3 / NFR-12 / EC-29 and isn't aligned with prompt §1.3; (2) pin shortcut modifier unspecified — bare-letter keys conflict with F-14 type-to-search, and the A/V/W/Z exclusion implies ⌘+letter; (3) F-50 visible-row cap has no AC; (4) F-47 AC "renders correctly" not testable; (5) F-35 AC3 "rejected or clamped" ambiguous; (6) F-53 header toggle has no AC; (7) F-60 "get selected item" / "delete item" actions have no AC; (8) F-15 AC5 expected result not stated for "a.c"; (9) pin-key exclusion labelled (A) in §5 but sourced as fact in §2 |
| 2026-11-14 | Stage 1 — Gate 1 | 2 | PASS | All 9 defects verified fixed: Accessibility rule unified (F-22 AC2, F-24 AC3/AC4, NFR-12, EC-29); pin shortcuts = ⌘+key (ASSUMPTION, reasoned) with search-vs-pin AC; F-50 AC3/4; F-47 testable; F-35 clamp; F-53 AC2; F-60 AC3/4; F-15 AC5–7; §5 labels consistent. 68 F-IDs (28 P0 / 32 P1 / 8 P2), 19 NFRs, 32 ECs. |
| 2026-11-14 | Stage 2 — Gate 2 | 1 | FAIL | Passed (scripted + reviewed): 68/68 F-IDs and 19/19 NFRs → T-IDs; 100/100 T-IDs → F/NFR/INFRA; traceability rows complete; deps acyclic, all backward, M0 self-contained; UI modules never import ClipHistory (protocols in ClipShared, SwiftPM-enforced); Swift 6 isolation table sound; privacy (T-018/T-022/T-041/T-042/T-043), AX policy (T-039) and per-budget perf tasks (T-074–T-081) have named tests. Defects: (1) T-007 DoD "workflow green on a PR" not checkable — repo has no GitHub remote; (2) ADRs 0004, 0006, 0007, 0010, 0012, 0013 lack the required Context section. |
| 2026-11-14 | Stage 2 — Gate 2 | 2 | PASS | Both defects verified fixed: T-007 DoD is locally checkable (actionlint, ci-local.sh parity + self-test, `make ci` with CLIPANY_ALLOW_ANY_XCODE=1); first-push CI check moved to T-089 checklist; ADRs 0004/0006/0007/0010/0012/0013 now have Context. Scripted checks re-run: all pass. 100 tasks (M0 8 · M1 36 · M2 28 · M3 12 · M4 6 · M5 10), 14 ADRs. |
| 2026-11-14 | Stage 3 — M0 (T-001…T-008) Gate 3 | 1 | PASS | Coordinator re-ran `CLIPANY_ALLOW_ANY_XCODE=1 make ci`: exit 0, 9/9 steps (lint clean, format clean, build 0 warnings, Unit plan 5 passed/0 failed/2 skipped, swift test 13 Swift Testing + 1 XCTest passed, module-deps ok). Code scan: no print / try! / as! / force-unwrap / untracked TODO / swiftlint:disable / @unchecked. Disabled lint rules (trailing_comma, todo) justified in config. 8 commits, 8 tasks ticked, traceability §4.1 updated. Launched Debug app: arm64-only, LSUIElement, bundle id com.clipany.app, runs as background-only agent. **Deferred (cannot verify on this host, tracked in T-089 manual checklist):** Xcode 16 build (T-002); outside-process status-item count + Quit click-through UI tests skip on macOS 27 (T-004); CI coverage upload (T-008). Menu bar screenshot not possible — session lacks Screen Recording permission. |
| 2026-11-14 | Stage 3 — M1 batch 1 (T-009…T-016) Gate 3 | 1 | PASS | Coordinator re-ran `make ci` on fc01ea3: exit 0, 9/9, 0 warnings; swift test 120 Swift Testing + 1 XCTest passed; Unit plan 5/0/2 (known macOS 27 UI skips). Scripted check: all 65 DoD-named tests exist; 8/8 tasks ticked, no unticked DoD items. Coverage: ClipHistory 95.97% (gate 80%), ClipSettings 92.45%, ClipShared 91.47%. Scan clean (no print/try!/as!/fatalError/@unchecked/disable; logs carry error descriptions only). No UI target imports ClipHistory/GRDB. Spot-checked SecureDeletionTests: positive control before delete, byte-search of DB/WAL/blobs after close. Accepted deviations: CaptureRules in ClipShared (module graph); AppKit import for RTF in ClipContent+Derived; early tested store impls of setPinKey/movePin/replaceText/insertManualText (UI work stays with T-057/58/60/69). |
| 2026-11-14 | Stage 3 — M1 batch 2 (T-017…T-024) Gate 3 | 1 | PASS | Coordinator re-ran `make ci` on 085722e: exit 0, 9/9, 0 warnings; swift test 192 Swift Testing + 1 XCTest; Unit plan 5/0/2. All 58 DoD-named tests exist and are in traceability; 8/8 ticked. Coverage: ClipMonitor 95.18%, ClipSearch 98.72%, ClipHistory 95.97% (gates 80%). Scan clean; TODOs all task-linked (T-045/046/048/049/093); monitor logs only ids/counts/marker names. Spot-checked PrivacyMarkerTests (dataReadCount == 0, secret absent from result) and testPollingNeverRunsOnMainThread. Accepted deviations: RawPasteboard in ClipShared (module graph); PasteboardAccessing.selfWrite(changeCount:) added; ClipMonitorTests test-only dependency on ClipHistory. |
| 2026-11-15 | Stage 3 — M1 batch 3 (T-025…T-032) Gate 3 | 1 | PASS | Coordinator re-ran `make ci` on 2099c6d: exit 0, 9/9, 0 warnings; swift test 301 Swift Testing passed, 0 failed; Unit plan 13/0/2 (interactive PopupPanel key-focus tests ran and passed; skips = known macOS 27 LaunchUITests). All 69 DoD-named tests exist and are in traceability; 8/8 ticked. Coverage: ClipPaster 94.29% (gated); ClipHotkeys 78.92%, ClipPopupUI 76.96%, ClipPermissions 69.87% (not gated). Verified: AXIsProcessTrustedWithOptions only in AccessibilityPrompter.swift; untrusted paste posts 0 key events, 0 key-code lookups, 0 prompts and returns .copiedNeedsAccessibility; no global key monitors; scan clean. Reviewed T-030 fix 2099c6d: production logic unchanged (only key-window lookup injected); resign-key assertions kept and extended, not weakened. Noted: edb6355 commit message carried a wrong claim, corrected by 93a2c39 (no history rewrite). Accepted deviations: KeyStroke/KeyEventPosting/KeyCodeResolving/KeyboardLayout in ClipShared; PopupActions.closePopup(); ClipPasterTests test-only dep on ClipMonitor. |

## Blockers

1. ~~**Xcode not installed.**~~ — **resolved 2026-11-14**: Xcode 27.2 (27B52) at /Applications/Xcode.app, licence accepted. `xcode-select` still points at CommandLineTools, so all build commands export `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.
2. ~~**Missing tools:** `xcodegen`, `swiftlint`, `swiftformat`~~ — **resolved 2026-11-14**: installed via Homebrew (xcodegen 2.46.0, swiftlint 0.65.1, swiftformat 0.64.6).
3. **GitHub remote** — **decided 2026-11-14 by the human: no GitHub for now.** No remote, no pushes. Local `CLIPANY_ALLOW_ANY_XCODE=1 make ci` is the CI gate; the "green on first push" item stays open in the T-089 release checklist.
4. **Signing credentials** (Developer ID, Team ID, notarytool profile, Sparkle EdDSA key) — needed only for M4 release; placeholders will be used until then.

## Environment

- Host: macOS 27.2.1, arm64
- Swift: 6.4.2
- Xcode: 27.2 (27B52), macOS SDK 27.2 — use `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`
