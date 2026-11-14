# clipAny — Pipeline Status

Maintained by the Coordinator. One row per gate attempt.

## Current state

| Stage | Owner | State |
|---|---|---|
| 1 — Requirements | info-gatherer | In progress |
| 2 — Architecture & backlog | architect | Not started |
| 3 — Implementation (M0–M5) | task-executor | Not started — **blocked on toolchain** (see Blockers) |
| 4 — Final verification | Coordinator | Not started |

## Gate log

| Timestamp (local) | Stage / Task | Attempt | Result | Defects / notes |
|---|---|---|---|---|
| 2026-11-14 | Setup | 1 | PASS | Repo initialised, agent definitions and STATUS.md created |

## Blockers

1. **Xcode not installed.** Only Command Line Tools are present (`xcode-select` → `/Library/Developer/CommandLineTools`). `xcodebuild`, XCUITest and archiving require full Xcode. Needed before Stage 3.
2. **Missing tools:** `xcodegen`, `swiftlint`, `swiftformat` (installable via Homebrew). Needed before Stage 3.
3. **Signing credentials** (Developer ID, Team ID, notarytool profile, Sparkle EdDSA key) — needed only for M4 release; placeholders will be used until then.

## Environment

- Host: macOS 27.2.1, arm64
- Swift: 6.4.2 (Command Line Tools)
