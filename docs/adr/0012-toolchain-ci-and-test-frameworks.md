# ADR-0012: Toolchain baseline (Swift 6.0 features, macOS 14 APIs), CI on `macos-14` with local parity, and test framework split

- **Status:** Accepted, 2026-11-14 (amended in Stage 2 attempt 1 after Gate 2 review: local CI parity, Xcode override)
- **Note, 2026-11-27 (T-115):** GitHub retired its macOS 14 runners on 2026-11-02, so CI and the release workflow run on `macos-15`. The Swift 6.0 baseline stands: on CI, `scripts/select-xcode.sh` picks Xcode 16.0, 16.1 or 16.2 (Swift 6.0.x) and never 16.3 or 16.4 (Swift 6.1; 16.4 is the image's default). macOS 14 stays the deployment target, but CI no longer runs the tests on it; the release checklist has a row for a run on a real macOS 14 Mac (B-4). The text below describes the decision as made on 2026-11-14.
- **Note, 2026-11-27 (T-116):** the CI toolchain floor is now **Swift 6.1** (Xcode 16.3 or 16.4 on `macos-15`; `select-xcode.sh` picks the newest of them and never 16.0–16.2 or 26.x). The first CI runs showed that the pinned GRDB 7.12.0 and KeyboardShortcuts 2.4.0 declare `swift-tools-version:6.1`: with Xcode 16.2 (Swift 6.0.3), SwiftPM quietly resolved GRDB 7.8.0 and KeyboardShortcuts 2.3.0 instead, and the build failed. So Swift 6.0 was never a toolchain these pins could build with. Language features newer than Swift 6.1 stay forbidden; our own manifest keeps `swift-tools-version: 6.0` and Swift 6 language mode. Every build now uses only the pinned versions (`--only-use-versions-from-resolved-file`, the pins copied into the generated project) and `scripts/check-resolved-pins.py` fails if a build checked out anything else.
- **Requirements weighed:** NFR-16, the fixed constraints (Swift 6 strict concurrency, Swift Testing / XCTest / XCUITest split, zero lint warnings), NFR-01–07 and NFR-19 (performance tests).

## Context

The build has to work in two environments that differ:
- **Developer host:** Swift 6.4 and the macOS 27 SDK (Xcode 27.x).
- **CI:** GitHub Actions `macos-14` (arm64), which ships Xcode 16 (Swift 6.0.x).

Forces and constraints:
- **Deployment target.** It stays at macOS 14 (NFR-16, Coordinator). Code must compile on both toolchains and must not use newer APIs without `if #available` guards.
- **Test frameworks.** Swift Testing for unit and integration tests, XCTest for performance, XCUITest for UI flows. Lint and format must have zero warnings.
- **Performance budgets** (NFR-01–07, NFR-19) need measurement, but shared CI VMs are noisier than a bare M1.
- **TCC-dependent flows** (a real Accessibility grant, real global hotkeys) can't run on hosted runners.
- **No GitHub remote yet.** Creating one is a human decision, so a "CI is green" claim can't be checked during implementation. The CI pipeline must therefore be **reproducible locally, step for step**, and the workflow file must be validated statically.

## Decision

1. **Language baseline = Swift 6.0.**
   - `swift-tools-version: 6.0`, `swiftLanguageModes: [.v6]`, `SWIFT_VERSION = 6.0`, `SWIFT_STRICT_CONCURRENCY = complete`.
   - Code must compile with **both** the CI toolchain (Xcode 16.x, Swift 6.0.x) and the host toolchain (Swift 6.4).
   - Not allowed: language or stdlib features newer than 6.0. That includes the 6.2 "approachable concurrency" settings (`defaultIsolation`, `nonisolated(nonsending)` by default, `@concurrent`), `InlineArray`, `Span`, `isolated deinit`, and Swift Testing exit tests or attachments.
   - `Synchronization.Mutex` and `Atomic` require macOS 15, so we use `OSAllocatedUnfairLock` (macOS 13) instead.
2. **API baseline = macOS 14.0.** `MACOSX_DEPLOYMENT_TARGET = 14.0` makes any unguarded newer API a **compile error**, so availability is compiler-enforced. Newer APIs are only used behind `if #available(macOS 15, *)` with a macOS 14 fallback. v1 needs none.
3. **Xcode selection: `scripts/select-xcode.sh`.**
   - **In CI** (`CI=true`), it picks the newest installed `/Applications/Xcode_16*.app`, exports `DEVELOPER_DIR`, and prints `xcodebuild -version` and `swift --version`. If no Xcode 16 is present, it fails clearly.
   - **Locally**, `CLIPANY_ALLOW_ANY_XCODE=1` accepts the currently selected Xcode (the host's 27.x). It prints a warning that this isn't the CI toolchain and continues.
   - The override is **ignored when `CI=true`**, so CI always runs on Xcode 16.
   - Without the override, a local run on a non-16 Xcode exits non-zero and explains how to set the override.
4. **Pinned tools:** `scripts/bootstrap.sh` downloads release artefacts of XcodeGen, SwiftLint, SwiftFormat and **actionlint**, and verifies their SHA-256 against `scripts/tool-versions.env`.
5. **Compiler warnings:** CI builds with `SWIFT_TREAT_WARNINGS_AS_ERRORS = YES` and `-warnings-as-errors` for the package. Local builds on newer SDKs may show deprecation warnings, so the flag is CI-only (`CI=true`).
6. **Test frameworks:**
   - **Swift Testing** (`import Testing`, `@Suite`, `@Test`) for all unit and integration tests in the package and in `ClipAnyAppTests`.
   - **XCTest** for performance (`measure(metrics:options:)`, plus explicit timing loops when we need a median or p95), in `ClipPerfKitTests` (package) and `ClipAnyPerfTests` (app-hosted).
   - **XCUITest** for UI flows (`ClipAnyUITests`).
   - Test names follow `<TypeName>Tests.test<Behaviour>` in both frameworks, so traceability can quote them consistently.
7. **One step list, two runners.**
   - `scripts/ci-local.sh` is the single source of the CI step sequence:
     1. `select-xcode`
     2. `bootstrap`
     3. `generate` (`xcodegen generate`)
     4. `lint` (`swiftlint --strict`)
     5. `format-lint` (`swiftformat --lint .`)
     6. `build` (`swift build` and `xcodebuild build`)
     7. `lipo` (`check-architectures.sh`, T-090)
     8. `test-unit` (`swift test --enable-code-coverage` and `xcodebuild test -testPlan Unit`)
     9. `coverage` (`coverage-gate.sh`)
     10. `module-deps` (`check-module-deps.sh`)
     11. `release-dry-run` (`build-release.sh --dry-run`, T-085 to T-089)
   - `scripts/ci-local.sh --step <name>` runs one step. With no arguments it runs all of them in order. `--list-steps` prints the order.
   - **`.github/workflows/ci.yml` runs each step as `scripts/ci-local.sh --step <name>`**, in the same order. `make ci` runs `scripts/ci-local.sh`.
   - `scripts/ci-local.sh --check-parity` fails if the steps in `ci.yml` (in order) differ from `--list-steps`.
   - `scripts/ci-local.sh --self-test` copies the repository to a temporary directory, seeds a lint violation (a `print(` in a source file), and asserts that the `lint` step exits non-zero.
   - `actionlint .github/workflows/*.yml` validates the workflow files statically.
8. **CI jobs** (`.github/workflows/ci.yml`):
   1. `lint`: steps 1–2 and 4–5.
   2. `build-test` (needs lint): steps 1–3 and 6–11. It uploads the `.xcresult` and the lcov report.
   3. `perf` (needs build-test): the `Performance` test plan with `PERF_BUDGET_MULTIPLIER=1.5`. GitHub's macOS VMs are noisier than a bare M1, so budgets are relaxed by 1.5× in CI only. **Gating** on `main` and on PRs labelled `perf`. Locally the multiplier is 1.0 (the real NFR budget).
   4. `nightly` (cron): the 10-minute idle-CPU test (NFR-03 full duration) and the 9,999-item startup test (NFR-19). (Cron suspended since 2026-11-30 while the repository is private; see `ci.yml`.)
   - Until a GitHub remote exists, `actionlint` plus `make ci` are the verifiable checks. "CI is green on the first push to a GitHub remote" is a manual item in the release checklist (T-089).
9. **TCC-dependent UI tests** (real Accessibility grant, real global hotkey) can't run on hosted runners. They live in the `Manual` test plan and appear in the release checklist (T-089). Everything else uses fakes or DEBUG-only launch arguments (`-ClipAnyUITestMode YES`, plus the `CLIPANY_DATA_DIR` environment variable, honoured only in DEBUG builds).

## Alternatives considered

- **Raise the language baseline to Swift 6.2 to match the host:** CI's `macos-14` images don't ship a toolchain that new. Rejected.
- **`macos-15` runners:** the Coordinator fixed `macos-14`. macOS 14 is also the deployment floor, so CI exercises the minimum OS (NFR-16 "tests pass on macOS 14").
- **Running the workflow locally with `act`:** `act` can't run macOS runners. Rejected in favour of the shared `ci-local.sh` step list.
- **Duplicating the commands in `ci.yml` and a separate local script:** they would drift apart. Rejected. The workflow calls the script, and a parity check enforces the order.

## Consequences

- Some newer conveniences are off-limits. Lint and the CI compiler catch accidental use.
- The real perf budgets (multiplier 1.0) are only verified on developer M1+ machines and in the release checklist. CI enforces 1.5× to catch regressions.
- A local `make ci` under the host's Xcode 27.x proves the pipeline and its gates work, but **not** Xcode 16 compatibility. That is proven on the first push to a GitHub remote (T-089 checklist). Until then, rule 1 (Swift 6.0 features only) and rule 2 (macOS 14 deployment target) are the safeguards.
