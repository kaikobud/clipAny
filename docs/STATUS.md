# clipAny — Pipeline Status

Maintained by the Coordinator. One row per gate attempt.

## Current state

| Stage | Owner | State |
|---|---|---|
| 1 — Requirements | info-gatherer | **PASS** (attempt 2) |
| 2 — Architecture & backlog | architect | **PASS** (attempt 2) |
| 3 — Implementation (M0–M5) | task-executor | In progress — M0 |
| 4 — Final verification | Coordinator | Not started |

## Gate log

| Timestamp (local) | Stage / Task | Attempt | Result | Defects / notes |
|---|---|---|---|---|
| 2026-11-14 | Setup | 1 | PASS | Repo initialised, agent definitions and STATUS.md created |
| 2026-11-14 | Stage 1 — Gate 1 | 1 | FAIL | Structure, coverage, sources, privacy and edge cases all pass. Defects: (1) Accessibility-request rule contradicts itself across F-22 AC2 / F-24 AC3 / NFR-12 / EC-29 and isn't aligned with prompt §1.3; (2) pin shortcut modifier unspecified — bare-letter keys conflict with F-14 type-to-search, and the A/V/W/Z exclusion implies ⌘+letter; (3) F-50 visible-row cap has no AC; (4) F-47 AC "renders correctly" not testable; (5) F-35 AC3 "rejected or clamped" ambiguous; (6) F-53 header toggle has no AC; (7) F-60 "get selected item" / "delete item" actions have no AC; (8) F-15 AC5 expected result not stated for "a.c"; (9) pin-key exclusion labelled (A) in §5 but sourced as fact in §2 |
| 2026-11-14 | Stage 1 — Gate 1 | 2 | PASS | All 9 defects verified fixed: Accessibility rule unified (F-22 AC2, F-24 AC3/AC4, NFR-12, EC-29); pin shortcuts = ⌘+key (ASSUMPTION, reasoned) with search-vs-pin AC; F-50 AC3/4; F-47 testable; F-35 clamp; F-53 AC2; F-60 AC3/4; F-15 AC5–7; §5 labels consistent. 68 F-IDs (28 P0 / 32 P1 / 8 P2), 19 NFRs, 32 ECs. |
| 2026-11-14 | Stage 2 — Gate 2 | 1 | FAIL | Passed (scripted + reviewed): 68/68 F-IDs and 19/19 NFRs → T-IDs; 100/100 T-IDs → F/NFR/INFRA; traceability rows complete; deps acyclic, all backward, M0 self-contained; UI modules never import ClipHistory (protocols in ClipShared, SwiftPM-enforced); Swift 6 isolation table sound; privacy (T-018/T-022/T-041/T-042/T-043), AX policy (T-039) and per-budget perf tasks (T-074–T-081) have named tests. Defects: (1) T-007 DoD "workflow green on a PR" not checkable — repo has no GitHub remote; (2) ADRs 0004, 0006, 0007, 0010, 0012, 0013 lack the required Context section. |
| 2026-11-14 | Stage 2 — Gate 2 | 2 | PASS | Both defects verified fixed: T-007 DoD is locally checkable (actionlint, ci-local.sh parity + self-test, `make ci` with CLIPANY_ALLOW_ANY_XCODE=1); first-push CI check moved to T-089 checklist; ADRs 0004/0006/0007/0010/0012/0013 now have Context. Scripted checks re-run: all pass. 100 tasks (M0 8 · M1 36 · M2 28 · M3 12 · M4 6 · M5 10), 14 ADRs. |

## Blockers

1. ~~**Xcode not installed.**~~ — **resolved 2026-11-14**: Xcode 27.2 (27B52) at /Applications/Xcode.app, licence accepted. `xcode-select` still points at CommandLineTools, so all build commands export `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.
2. ~~**Missing tools:** `xcodegen`, `swiftlint`, `swiftformat`~~ — **resolved 2026-11-14**: installed via Homebrew (xcodegen 2.46.0, swiftlint 0.65.1, swiftformat 0.64.6).
3. **GitHub remote** — none exists; creating/pushing is a human decision. Local `make ci` mirrors CI until then (T-007/T-089).
4. **Signing credentials** (Developer ID, Team ID, notarytool profile, Sparkle EdDSA key) — needed only for M4 release; placeholders will be used until then.

## Environment

- Host: macOS 27.2.1, arm64
- Swift: 6.4.2
- Xcode: 27.2 (27B52), macOS SDK 27.2 — use `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`
