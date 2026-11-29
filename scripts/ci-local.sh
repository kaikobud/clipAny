#!/usr/bin/env bash
# The single source of clipAny's CI step sequence (architecture §12.2, ADR-0012 §7).
# .github/workflows/ci.yml runs every step as `scripts/ci-local.sh --step <name>`;
# `make ci` runs all of them, in order, through this same script.
#
#   scripts/ci-local.sh                  run every step in order; stop at the first failure
#   scripts/ci-local.sh --step <name>    run one step
#   scripts/ci-local.sh --list-steps     print the step order
#   scripts/ci-local.sh --check-parity [workflow.yml]
#                                        compare the workflow's steps with --list-steps
#   scripts/ci-local.sh --self-test      a seeded lint violation must fail the run at `lint`
#
# Locally, a non-16 Xcode needs CLIPANY_ALLOW_ANY_XCODE=1 (scripts/select-xcode.sh).
# With CI=true, builds treat warnings as errors.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SELF="$ROOT/scripts/ci-local.sh"
cd "$ROOT"
export PATH="$ROOT/.tools/bin:$PATH"

STEPS=(select-xcode bootstrap generate lint format-lint build lipo test-unit coverage module-deps release-dry-run)

PACKAGE="Packages/ClipAnyKit"
DESTINATION="platform=macOS,arch=arm64"
# Outside the checkout on purpose: when the repository lives in a TCC-protected
# folder (~/Documents), the ad-hoc signed XCUITest runner blocks on a privacy
# prompt while loading the app from there. CI caches this path.
DERIVED_DATA="${CLIPANY_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/clipAny}"
RESULT_BUNDLE="TestResults.xcresult"

is_ci() { [[ "${CI:-}" == "true" ]]; }

# Every step resolves Xcode the same way (cheap). Diagnostics are shown by the
# select-xcode step itself, or here only if the selection fails.
use_xcode() {
    local log selected
    log="$(mktemp)"
    if ! selected="$(scripts/select-xcode.sh 2>"$log")"; then
        cat "$log" >&2
        rm -f "$log"
        return 1
    fi
    rm -f "$log"
    export DEVELOPER_DIR="$selected"
}

xcodebuild_app() {
    local -a extra=()
    if is_ci; then
        # Read by project.yml for clipAny's own targets only (not the remote packages).
        extra+=(CLIPANY_WARNINGS_AS_ERRORS=YES)
    fi
    xcodebuild -scheme clipAny -destination "$DESTINATION" -derivedDataPath "$DERIVED_DATA" \
        "$@" ${extra[@]+"${extra[@]}"} -quiet
}

step_select_xcode() {
    local selected
    selected="$(scripts/select-xcode.sh)"
    export DEVELOPER_DIR="$selected"
}

step_bootstrap() { scripts/bootstrap.sh; }

# T-116: the generated project starts from the package's pins, so xcodebuild resolves
# the same versions as `swift build` (the project folder isn't tracked).
PROJECT_RESOLVED="clipAny.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"

step_generate() {
    xcodegen generate
    mkdir -p "$(dirname "$PROJECT_RESOLVED")"
    cp "$PACKAGE/Package.resolved" "$PROJECT_RESOLVED"
}

step_lint() {
    use_xcode
    scripts/lint.sh swiftlint
}

step_format_lint() { scripts/lint.sh swiftformat; }

step_build() {
    use_xcode
    # With CI=true the package manifest adds -warnings-as-errors to our own targets.
    # T-116: only the pinned versions, and a check that each build checked them out
    # (SwiftPM otherwise resolves again, quietly, when a pin needs a newer Swift).
    scripts/check-resolved-pins.py --self-test
    swift build --package-path "$PACKAGE" --only-use-versions-from-resolved-file
    scripts/check-resolved-pins.py "$PACKAGE/.build/workspace-state.json"
    xcodebuild_app build
    scripts/check-resolved-pins.py "$DERIVED_DATA/SourcePackages/workspace-state.json"
}

# NFR-16 (T-090): the app just built is arm64 only.
step_lipo() {
    use_xcode
    scripts/check-architectures.sh --self-test
    scripts/check-architectures.sh "$DERIVED_DATA/Build/Products/Debug/clipAny.app"
}

step_test_unit() {
    use_xcode
    # T-112: the test suites must leave no test-<UUID> or cycling-<UUID> preferences
    # file, and no test source may create a real UserDefaults suite. Both are reported
    # after the tests, so one run shows everything. The guard only reads.
    # The guard reports even when a test fails, so its counts are never lost.
    local listing scan_status=0 files_status=0 package_status=0 app_status=0
    scripts/check-test-preferences.py --self-test
    listing="$(mktemp)"
    scripts/check-test-preferences.py --snapshot "$listing"
    scripts/check-test-preferences.py --scan || scan_status=$?

    swift test --package-path "$PACKAGE" --only-use-versions-from-resolved-file --enable-code-coverage || package_status=$?
    rm -rf "$RESULT_BUNDLE"
    xcodebuild_app -testPlan Unit -resultBundlePath "$RESULT_BUNDLE" test || app_status=$?
    xcrun xcresulttool get test-results summary --path "$RESULT_BUNDLE" 2>/dev/null |
        python3 -I -c 'import json, sys; d = json.load(sys.stdin); print("xcodebuild test (Unit plan): {result}: {passedTests} passed, {failedTests} failed, {skippedTests} skipped of {totalTestCount}".format(**d))' ||
        true

    # A test process writes its preferences out as it exits, after the tools return.
    sleep 5
    scripts/check-test-preferences.py --compare "$listing" || files_status=$?
    rm -f "${listing:?}"
    if ((scan_status != 0 || files_status != 0)); then
        echo "ci-local: test-unit FAILED the preferences guard (T-112): see the check-test-preferences lines above" >&2
    fi
    if ((package_status != 0)); then
        echo "ci-local: test-unit FAILED: swift test exited $package_status" >&2
    fi
    if ((app_status != 0)); then
        echo "ci-local: test-unit FAILED: xcodebuild test (Unit plan) exited $app_status" >&2
    fi
    ((scan_status == 0 && files_status == 0 && package_status == 0 && app_status == 0))
}

step_coverage() {
    use_xcode
    # Exports coverage.lcov, writes coverage-summary.txt and applies the ≥80% gate
    # (on since T-044: COVERAGE_ENFORCE defaults to 1, and ci.yml sets it too).
    COVERAGE_ENFORCE="${COVERAGE_ENFORCE:-1}" scripts/coverage-gate.sh
}

step_module_deps() {
    use_xcode
    scripts/check-module-deps.sh
    # T-105: About's third-party notices are the resolved packages' licence files,
    # unchanged (the checkouts exist since the build step's swift build).
    scripts/check-notices.py --self-test
    scripts/check-notices.py
    # T-115: the workflows still run every step, in order, on runners GitHub offers.
    check_parity
}

# The release scripts with everything that needs no credentials (T-085 to T-089, T-114):
# the ad-hoc release (ADR-0016) as a tag would build it, with placeholders: a Release
# build signed ad hoc with only disable-library-validation (never started), checked
# with verify-signature.sh --adhoc-release (including that Sparkle loads under that
# signature), then packaged as ZIP and DMG and checked again.
step_release_dry_run() {
    use_xcode
    scripts/verify-signature.sh --self-test
    scripts/build-release.sh --self-test
    scripts/notarize.sh --self-test
    scripts/check-release-checklist.py --self-test
    scripts/check-release-checklist.py
    CLIPANY_DERIVED_DATA="$DERIVED_DATA" CLIPANY_DIST_DIR="$DERIVED_DATA/dist" scripts/build-release.sh --dry-run --adhoc-release "${RELEASE_DRY_RUN_VERSION:-0.0.0}"
    # After the build: it needs Sparkle's tools, which come with the resolved packages.
    CLIPANY_DERIVED_DATA="$DERIVED_DATA" scripts/make-appcast.sh --self-test
}

run_step() {
    local name="$1"
    case "$name" in
        select-xcode) step_select_xcode ;;
        bootstrap) step_bootstrap ;;
        generate) step_generate ;;
        lint) step_lint ;;
        format-lint) step_format_lint ;;
        build) step_build ;;
        lipo) step_lipo ;;
        test-unit) step_test_unit ;;
        coverage) step_coverage ;;
        module-deps) step_module_deps ;;
        release-dry-run) step_release_dry_run ;;
        *)
            echo "ci-local: unknown step '$name' (see --list-steps)" >&2
            return 2
            ;;
    esac
}

# Each step runs in its own process, exactly as in GitHub Actions.
run_all() {
    local i=0 name total=${#STEPS[@]}
    for name in "${STEPS[@]}"; do
        i=$((i + 1))
        echo "==> ci-local [$i/$total] $name"
        if ! bash "$SELF" --step "$name"; then
            echo "ci-local: FAILED at step: $name" >&2
            return 1
        fi
    done
    echo "ci-local: all $total steps passed (${STEPS[*]})"
}

# Parity with the workflow: every `scripts/ci-local.sh --step X` in the workflow
# names a known step; within each job the steps keep the --list-steps order; and
# the jobs together run every step. (Each job is a fresh VM and so repeats
# select-xcode/bootstrap; that is why the check is per job.) It also checks the
# runner labels: only the ones in ALLOWED_RUNNERS, so a retired image (macos-14 was
# retired on 2026-11-02, T-115) fails here rather than on GitHub. Without an argument
# it checks ci.yml, and release.yml's labels too.
ALLOWED_RUNNERS="macos-15 ubuntu-latest"
check_parity() {
    local workflow="${1:-$ROOT/.github/workflows/ci.yml}"
    local -a label_files=("$workflow")
    [[ -n "${1:-}" ]] || label_files+=("$ROOT/.github/workflows/release.yml")
    python3 -I - "$workflow" "$ALLOWED_RUNNERS" "${label_files[*]}" "${STEPS[@]}" <<'PY'
import re
import sys

workflow, allowed, label_files, steps = sys.argv[1], sys.argv[2].split(), sys.argv[3].split(), sys.argv[4:]
order = {name: i for i, name in enumerate(steps)}
jobs, current, in_jobs = {}, None, False
for line in open(workflow, encoding="utf-8"):
    if re.match(r"^jobs:\s*$", line):
        in_jobs = True
        continue
    if in_jobs and re.match(r"^\S", line):
        in_jobs = False
    if not in_jobs:
        continue
    job = re.match(r"^  ([A-Za-z0-9_-]+):\s*$", line)
    if job:
        current = job.group(1)
        jobs[current] = []
        continue
    for name in re.findall(r"scripts/ci-local\.sh\s+--step\s+([A-Za-z0-9_-]+)", line):
        if current is None:
            continue
        jobs[current].append(name)

errors = []
for job, names in jobs.items():
    for name in names:
        if name not in order:
            errors.append(f"job {job}: unknown step '{name}'")
    known = [order[n] for n in names if n in order]
    if known != sorted(known) or len(set(known)) != len(known):
        errors.append(f"job {job}: steps {names} are not in --list-steps order")
    print(f"  {job}: {' → '.join(names) if names else '(no ci-local steps)'}")
covered = {n for names in jobs.values() for n in names}
missing = [n for n in steps if n not in covered]
if missing:
    errors.append("steps never run by the workflow: " + ", ".join(missing))
for path in label_files:
    for number, line in enumerate(open(path, encoding="utf-8"), 1):
        match = re.match(r"^\s*runs-on:\s*(\S+)\s*$", line)
        if match and match.group(1).strip("'\"") not in allowed:
            errors.append(f"{path}:{number}: runner '{match.group(1)}' is not one of: {', '.join(allowed)}")
if errors:
    print("ci-local --check-parity: FAILED", file=sys.stderr)
    for e in errors:
        print("  " + e, file=sys.stderr)
    sys.exit(1)
print(f"ci-local --check-parity: ok ({workflow} runs all {len(steps)} steps, in order within every job; runners: {', '.join(allowed)})")
PY
}

self_test() {
    local tmp copy output status=0 failures=0
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' RETURN
    copy="$tmp/repo"
    mkdir -p "$copy"
    rsync -a --exclude .git --exclude .build --exclude .tools --exclude DerivedData \
        --exclude '*.xcodeproj' --exclude '*.xcresult' --exclude '/coverage*' "$ROOT/" "$copy/"
    if [[ -d "$ROOT/.tools" ]]; then
        cp -Rc "$ROOT/.tools" "$copy/.tools" 2>/dev/null || cp -R "$ROOT/.tools" "$copy/.tools"
    fi

    # 1. A seeded lint violation fails the full run at the lint step.
    printf '\nfunc seededLintViolation() {\n    print("x")\n}\n' \
        >>"$copy/Packages/ClipAnyKit/Sources/ClipShared/ClipShared.swift"
    output="$(bash "$copy/scripts/ci-local.sh" 2>&1)" || status=$?
    if [[ $status -ne 0 && "$output" == *"FAILED at step: lint"* && "$output" == *"(no_print)"* ]]; then
        echo "ok    seeded print(\"x\") fails ci-local at the lint step (exit $status)"
    else
        echo "FAIL  seeded print(\"x\") did not fail at the lint step (exit $status):"
        sed 's/^/        /' <<<"$output" | tail -n 30
        failures=$((failures + 1))
    fi

    # 2. A workflow with two steps swapped fails the parity check.
    sed -e 's/--step build$/--step TMP_SWAP/' -e 's/--step test-unit$/--step build/' -e 's/--step TMP_SWAP$/--step test-unit/' \
        "$ROOT/.github/workflows/ci.yml" >"$tmp/swapped.yml"
    if cmp -s "$ROOT/.github/workflows/ci.yml" "$tmp/swapped.yml"; then
        echo "FAIL  could not build a swapped workflow for the parity self-test"
        failures=$((failures + 1))
    elif check_parity "$tmp/swapped.yml" >/dev/null 2>&1; then
        echo "FAIL  a workflow with build/test-unit swapped passed --check-parity"
        failures=$((failures + 1))
    else
        echo "ok    a workflow with build/test-unit swapped fails --check-parity"
    fi

    # 3. A workflow on a retired runner (macos-14, T-115) fails the parity check.
    sed -e 's/runs-on: macos-15$/runs-on: macos-14/' "$ROOT/.github/workflows/ci.yml" >"$tmp/retired.yml"
    if cmp -s "$ROOT/.github/workflows/ci.yml" "$tmp/retired.yml"; then
        echo "FAIL  could not build a macos-14 workflow for the runner self-test"
        failures=$((failures + 1))
    elif check_parity "$tmp/retired.yml" >/dev/null 2>&1; then
        echo "FAIL  a workflow on macos-14 passed --check-parity"
        failures=$((failures + 1))
    else
        echo "ok    a workflow on macos-14 fails --check-parity"
    fi

    if ((failures > 0)); then
        echo "ci-local self-test: $failures check(s) failed" >&2
        return 1
    fi
    echo "ci-local self-test: all checks passed (temporary copy removed)"
}

case "${1:-}" in
    "") run_all ;;
    --step) run_step "${2:?usage: $0 --step <name>}" ;;
    --list-steps) printf '%s\n' "${STEPS[@]}" ;;
    --check-parity) check_parity "${2:-}" ;;
    --self-test) self_test ;;
    *)
        echo "usage: $0 [--step <name> | --list-steps | --check-parity [workflow] | --self-test]" >&2
        exit 2
        ;;
esac
