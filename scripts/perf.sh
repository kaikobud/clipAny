#!/usr/bin/env bash
# The performance tests (architecture §10–12, ADR-0012 §8): `make perf` runs this.
# Not part of `make ci`: CI runs it in its own `perf` job (and `nightly`).
#
#   1. Package timing tests (ClipPerfKitTests: search, NFR-02) with `swift test` in
#      the release configuration, CLIPANY_PERF=1. Without CLIPANY_PERF they skip, so
#      the coverage-instrumented `swift test` of `make ci` never times anything.
#   2. The Performance test plan (scheme clipAny-Perf): the app-hosted ClipAnyPerfTests
#      (popup open, idle CPU, footprint, main-thread hangs, large copy, cold start)
#      and ClipAnyUITests/LaunchPerformanceUITests (XCTApplicationLaunchMetric). XCTest
#      metrics from the result bundle are printed after the report.
#
# Environment (each optional):
#   PERF_BUDGET_MULTIPLIER  scales every budget; 1.0 (the real NFR budget) by default,
#                           1.5 in CI. Never raise it to make a local run pass.
#   IDLE_CPU_SECONDS        NFR-03 window: 60 by default, 600 nightly.
#   PERF_ONLY               xcodebuild -only-testing values for step 2, separated by
#                           spaces (e.g. ClipAnyPerfTests/IdleCPUTests); also skips step 1.
#   CLIPANY_DERIVED_DATA    DerivedData path (outside the checkout, see the Makefile).
#
# Every test isolates itself: a uniquely named private pasteboard, a temporary
# history directory and a throwaway defaults suite (Tests/ClipAnyPerfTests/PerfHarness.swift).
# The measured values are collected in $DERIVED_DATA/perf-report.txt and printed.
# The run fails if it leaves a `com.clipany.app.perftests.*.plist` file in
# ~/Library/Preferences (T-104); it only counts them and never removes any.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
export PATH="$ROOT/.tools/bin:$PATH"

DERIVED_DATA="${CLIPANY_DERIVED_DATA:-$HOME/Library/Developer/Xcode/DerivedData/clipAny}"
REPORT="$DERIVED_DATA/perf-report.txt"
RESULT_BUNDLE="$DERIVED_DATA/PerfResults.xcresult"
MULTIPLIER="${PERF_BUDGET_MULTIPLIER:-1.0}"
IDLE_SECONDS="${IDLE_CPU_SECONDS:-60}"

DEVELOPER_DIR="$(scripts/select-xcode.sh)"
export DEVELOPER_DIR

mkdir -p "$DERIVED_DATA"
rm -rf "$REPORT" "$RESULT_BUNDLE"

# The perf suites' preferences files (PerfHarness): counted, never removed here.
perf_preferences_files() {
    find "$HOME/Library/Preferences" -maxdepth 1 -type f -name 'com.clipany.app.perftests.*.plist' | wc -l | tr -d ' '
}
preferences_before="$(perf_preferences_files)"
echo "perf: PERF_BUDGET_MULTIPLIER=$MULTIPLIER IDLE_CPU_SECONDS=$IDLE_SECONDS"

status=0
if [[ -z "${PERF_ONLY:-}" ]]; then
    echo "==> perf [1/2] package timing tests (swift test -c release, ClipPerfKitTests)"
    CLIPANY_PERF=1 PERF_BUDGET_MULTIPLIER="$MULTIPLIER" PERF_REPORT_FILE="$REPORT" \
        swift test --package-path Packages/ClipAnyKit --only-use-versions-from-resolved-file -c release -Xswiftc -enable-testing \
        --filter ClipPerfKitTests || status=$?
fi

echo "==> perf [2/2] app-hosted Performance test plan (scheme clipAny-Perf)"
only=()
for test in ${PERF_ONLY:-}; do
    only+=(-only-testing:"$test")
done
# TEST_RUNNER_<name> reaches the test host's environment as <name>.
TEST_RUNNER_PERF_BUDGET_MULTIPLIER="$MULTIPLIER" \
    TEST_RUNNER_IDLE_CPU_SECONDS="$IDLE_SECONDS" \
    TEST_RUNNER_PERF_REPORT_FILE="$REPORT" \
    xcodebuild -scheme clipAny-Perf -destination 'platform=macOS,arch=arm64' \
    -derivedDataPath "$DERIVED_DATA" -testPlan Performance -resultBundlePath "$RESULT_BUNDLE" \
    ${only[@]+"${only[@]}"} test -quiet || status=$?

xcrun xcresulttool get test-results summary --path "$RESULT_BUNDLE" 2>/dev/null |
    python3 -I -c 'import json, sys; d = json.load(sys.stdin); print("xcodebuild test (Performance plan): {result}: {passedTests} passed, {failedTests} failed, {skippedTests} skipped of {totalTestCount}".format(**d))' ||
    true
echo "==> perf report ($REPORT)"
cat "$REPORT" 2>/dev/null || echo "(no measurements recorded)"
# XCTest's own metrics (e.g. XCTApplicationLaunchMetric), one line per metric.
xcrun xcresulttool get test-results metrics --path "$RESULT_BUNDLE" 2>/dev/null |
    python3 -I -c '
import json, sys
for test in json.load(sys.stdin):
    for run in test.get("testRuns", []):
        for metric in run.get("metrics", []):
            values = metric.get("measurements", [])
            if values:
                print("METRIC {} {}: average {:.3f} {} over {} ({})".format(
                    test["testIdentifier"], metric["displayName"], sum(values) / len(values),
                    metric.get("unitOfMeasurement", ""), len(values), ", ".join("{:.3f}".format(v) for v in values)))
' || true
# A test host writes its preferences out as it exits, after xcodebuild has returned
# (T-104 found them a second later): wait before counting.
sleep 5
preferences_after="$(perf_preferences_files)"
if ((preferences_after > preferences_before)); then
    echo "perf: FAILED: the run left $((preferences_after - preferences_before)) com.clipany.app.perftests.*.plist file(s) in ~/Library/Preferences ($preferences_before before, $preferences_after after)"
    status=1
else
    echo "perf: no preferences file left behind ($preferences_after com.clipany.app.perftests.*.plist before and after)"
fi
exit "$status"
