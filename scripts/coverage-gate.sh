#!/usr/bin/env bash
# Coverage report and gate for ClipAnyKit (architecture §11, ADR-0012 §7 step `coverage`).
#
#   scripts/coverage-gate.sh                       export coverage.lcov, print the llvm-cov report,
#                                                  write coverage-summary.txt, then apply the gate
#   scripts/coverage-gate.sh --check-summary FILE  apply the gate to an existing summary
#   scripts/coverage-gate.sh --self-test           a 79% fixture must fail with COVERAGE_ENFORCE=1 and by default
#
# Needs `swift test --enable-code-coverage` to have run first (the test-unit step).
# COVERAGE_ENFORCE=1 (the default since T-044, M1 close) fails when a gated target is
# below COVERAGE_THRESHOLD (default 80) percent line coverage; COVERAGE_ENFORCE=0 only
# reports (for local experiments, never in CI).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PACKAGE="$ROOT/Packages/ClipAnyKit"
LCOV="$ROOT/coverage.lcov"
SUMMARY="$ROOT/coverage-summary.txt"
GATED_TARGETS=(ClipMonitor ClipHistory ClipSearch ClipPaster)
THRESHOLD="${COVERAGE_THRESHOLD:-80}"
ENFORCE="${COVERAGE_ENFORCE:-1}"

export_and_summarize() {
    local codecov bundle
    local -a objects=()
    codecov="$(dirname "$(swift test --package-path "$PACKAGE" --show-codecov-path)")"
    [[ -f "$codecov/default.profdata" ]] || {
        echo "coverage-gate: no $codecov/default.profdata; run swift test --enable-code-coverage first" >&2
        return 1
    }
    # Swift 6.0 builds one ClipAnyKitPackageTests.xctest; newer SwiftPM builds one
    # bundle per test target. Every bundle's binary goes to llvm-cov.
    for bundle in "$codecov"/../*.xctest; do
        objects+=(-object "$bundle/Contents/MacOS/$(basename "$bundle" .xctest)")
    done
    ((${#objects[@]} > 0)) || {
        echo "coverage-gate: no test bundles next to $codecov" >&2
        return 1
    }
    local ignore='(\.build|/Tests/)'
    xcrun llvm-cov export -format=lcov "${objects[@]}" -instr-profile "$codecov/default.profdata" \
        -ignore-filename-regex "$ignore" >"$LCOV"
    xcrun llvm-cov report "${objects[@]}" -instr-profile "$codecov/default.profdata" \
        -ignore-filename-regex "$ignore"
    summarize "$LCOV" >"$SUMMARY"
    echo "coverage-gate: wrote $(basename "$LCOV") and $(basename "$SUMMARY")"
}

# Aggregates lcov line counts per Packages/ClipAnyKit/Sources/<Target>/ directory.
summarize() {
    local lcov="$1"
    {
        echo "# clipAny line coverage per ClipAnyKit target (from coverage.lcov)"
        echo "# gated targets: ${GATED_TARGETS[*]} (threshold ${THRESHOLD}%, COVERAGE_ENFORCE=${ENFORCE})"
        printf '%-18s %8s %8s %9s  %s\n' "# target" "lines" "hit" "coverage" "gate"
        # Every ClipAnyKit source target is listed, with n/a when it has no executable lines.
        local all_targets
        all_targets="$(find "$PACKAGE/Sources" -mindepth 1 -maxdepth 1 -type d -exec basename {} \; | sort | tr '\n' ' ')"
        awk -v gated=" ${GATED_TARGETS[*]} " -v threshold="$THRESHOLD" -v all="$all_targets" '
            /^SF:/ {
                target = ""
                if (match($0, /\/Sources\/[^\/]+\//)) {
                    target = substr($0, RSTART + 9, RLENGTH - 10)
                    seen[target] = 1
                }
            }
            /^LF:/ && target != "" { found[target] += substr($0, 4) }
            /^LH:/ && target != "" { hit[target] += substr($0, 4) }
            END {
                n = split(all, names, " ")
                for (i = 1; i <= n; i++) seen[names[i]] = 1
                for (t in seen) {
                    pct = found[t] > 0 ? sprintf("%.2f%%", 100 * hit[t] / found[t]) : "n/a"
                    gate = index(gated, " " t " ") ? ">=" threshold "%" : "-"
                    printf "%-18s %8d %8d %9s  %s\n", t, found[t], hit[t], pct, gate
                }
            }' "$lcov" | sort
    }
}

# Applies the gate to a summary file; returns non-zero only when enforcing.
check_summary() {
    local summary="$1" target line pct failures=0
    cat "$summary"
    for target in "${GATED_TARGETS[@]}"; do
        line="$(awk -v t="$target" '$1 == t' "$summary")"
        pct="$(awk '{print $4}' <<<"$line")"
        pct="${pct%\%}"
        if [[ -z "$line" || -z "$pct" || "$pct" == "n/a" ]]; then
            echo "coverage-gate: $target has no measured lines"
            failures=$((failures + 1))
        elif awk -v p="$pct" -v t="$THRESHOLD" 'BEGIN { exit !(p + 0 < t + 0) }'; then
            echo "coverage-gate: $target line coverage ${pct}% is below ${THRESHOLD}%"
            failures=$((failures + 1))
        fi
    done
    if ((failures == 0)); then
        echo "coverage-gate: ok (all gated targets at or above ${THRESHOLD}%)"
    elif [[ "$ENFORCE" == "1" ]]; then
        echo "coverage-gate: FAILED ($failures gated target(s) below ${THRESHOLD}% or unmeasured, COVERAGE_ENFORCE=1)" >&2
        return 1
    else
        echo "coverage-gate: report only ($failures gated target(s) below ${THRESHOLD}% or unmeasured; COVERAGE_ENFORCE=0)"
    fi
}

self_test() {
    local tmp status failures=0
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' RETURN
    cat >"$tmp/summary-79.txt" <<'EOF'
# fixture: ClipHistory just below the threshold
# target              lines      hit  coverage  gate
ClipHistory             100       79    79.00%  >=80%
ClipMonitor             100       90    90.00%  >=80%
ClipPaster              100       80    80.00%  >=80%
ClipSearch              100       95    95.00%  >=80%
ClipShared              100       10    10.00%  -
EOF
    sed 's/^ClipHistory             100       79    79.00%/ClipHistory             100       80    80.00%/' \
        "$tmp/summary-79.txt" >"$tmp/summary-80.txt"

    # case <name> <COVERAGE_ENFORCE> <summary> <expect zero|nonzero>
    run_case() {
        status=0
        COVERAGE_ENFORCE="$2" COVERAGE_THRESHOLD=80 bash "$ROOT/scripts/coverage-gate.sh" --check-summary "$3" \
            >"$tmp/out" 2>&1 || status=$?
        if [[ ("$4" == "zero" && $status -eq 0) || ("$4" == "nonzero" && $status -ne 0) ]]; then
            echo "ok    $1 (exit $status)"
        else
            echo "FAIL  $1 (exit $status, expected $4)"
            sed 's/^/        /' "$tmp/out"
            failures=$((failures + 1))
        fi
    }
    # The lcov → per-target aggregation (two files in one target, one elsewhere).
    printf '%s\n' "SF:$PACKAGE/Sources/ClipHistory/A.swift" "LF:60" "LH:50" "end_of_record" \
        "SF:$PACKAGE/Sources/ClipHistory/B.swift" "LF:40" "LH:29" "end_of_record" \
        "SF:$PACKAGE/Sources/ClipSearch/C.swift" "LF:10" "LH:10" "end_of_record" >"$tmp/fixture.lcov"
    summarize "$tmp/fixture.lcov" >"$tmp/summary-from-lcov.txt"
    if awk '$1 == "ClipHistory" && $2 == 100 && $3 == 79 && $4 == "79.00%"' "$tmp/summary-from-lcov.txt" | grep -q . &&
        awk '$1 == "ClipSearch" && $4 == "100.00%"' "$tmp/summary-from-lcov.txt" | grep -q . &&
        awk '$1 == "ClipPaster" && $4 == "n/a"' "$tmp/summary-from-lcov.txt" | grep -q .; then
        echo "ok    lcov is aggregated per target (ClipHistory 79/100 = 79.00%)"
    else
        echo "FAIL  lcov aggregation:"
        sed 's/^/        /' "$tmp/summary-from-lcov.txt"
        failures=$((failures + 1))
    fi
    run_case "summary built from the 79% lcov fails with COVERAGE_ENFORCE=1" 1 "$tmp/summary-from-lcov.txt" nonzero

    run_case "79% with COVERAGE_ENFORCE=1 fails" 1 "$tmp/summary-79.txt" nonzero
    run_case "79% with COVERAGE_ENFORCE=0 only reports" 0 "$tmp/summary-79.txt" zero
    run_case "80% with COVERAGE_ENFORCE=1 passes" 1 "$tmp/summary-80.txt" zero

    # The default (no COVERAGE_ENFORCE in the environment) enforces since T-044.
    status=0
    env -u COVERAGE_ENFORCE COVERAGE_THRESHOLD=80 bash "$ROOT/scripts/coverage-gate.sh" --check-summary "$tmp/summary-79.txt" \
        >"$tmp/out" 2>&1 || status=$?
    if [[ $status -ne 0 ]]; then
        echo "ok    79% with COVERAGE_ENFORCE unset fails: the gate is on by default (exit $status)"
    else
        echo "FAIL  79% with COVERAGE_ENFORCE unset passed: the gate must be on by default"
        sed 's/^/        /' "$tmp/out"
        failures=$((failures + 1))
    fi

    if ((failures > 0)); then
        echo "coverage-gate self-test: $failures case(s) failed" >&2
        return 1
    fi
    echo "coverage-gate self-test: all cases passed"
}

case "${1:-}" in
    "")
        export_and_summarize
        check_summary "$SUMMARY"
        ;;
    --check-summary) check_summary "${2:?usage: $0 --check-summary FILE}" ;;
    --self-test) self_test ;;
    *)
        echo "usage: $0 [--check-summary FILE | --self-test]" >&2
        exit 2
        ;;
esac
