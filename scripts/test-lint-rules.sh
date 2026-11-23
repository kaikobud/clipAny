#!/usr/bin/env bash
# Proves that every project custom SwiftLint rule fires: each fixture in
# scripts/lint-fixtures/<rule>.swift must produce exactly one violation of <rule>,
# and the same code at an allowed path (scripts/lint-fixtures/allowed/…) none.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
export PATH="$ROOT/.tools/bin:$PATH"
FIXTURES="scripts/lint-fixtures"

RULES=(
    no_print
    no_global_key_monitor
    ax_prompt_single_site
    no_network_outside_updates
    no_html_attributed_string
    no_userdefaults_standard
    todo_without_task_id
    no_hardcoded_ui_strings
)

# rule|allowed fixture path
ALLOWED=(
    "ax_prompt_single_site|$FIXTURES/allowed/Sources/ClipPermissions/AccessibilityPrompter.swift"
    "no_network_outside_updates|$FIXTURES/allowed/Sources/ClipUpdates/Network.swift"
    "no_userdefaults_standard|$FIXTURES/allowed/Sources/ClipSettings/Defaults.swift"
    "no_userdefaults_standard|$FIXTURES/allowed/App/Defaults.swift"
    "no_hardcoded_ui_strings|$FIXTURES/allowed/Tests/ViewFixture.swift"
)

# Counts violations of one rule in one file. Explicit paths are linted even though
# the fixtures folder is in `excluded` (no --force-exclude).
count_violations() {
    local rule="$1" file="$2" output
    output="$(swiftlint lint --config .swiftlint.yml --quiet "$ROOT/$file" 2>/dev/null || true)"
    grep -c "($rule)\$" <<<"$output" || true
}

failures=0
for rule in "${RULES[@]}"; do
    file="$FIXTURES/$rule.swift"
    n="$(count_violations "$rule" "$file")"
    if [[ "$n" == "1" ]]; then
        echo "ok    $rule fires once on $file"
    else
        echo "FAIL  $rule fired $n times on $file (expected 1)"
        failures=$((failures + 1))
    fi
done

for entry in "${ALLOWED[@]}"; do
    rule="${entry%%|*}"
    file="${entry#*|}"
    n="$(count_violations "$rule" "$file")"
    if [[ "$n" == "0" ]]; then
        echo "ok    $rule is silent at the allowed path $file"
    else
        echo "FAIL  $rule fired $n times at the allowed path $file (expected 0)"
        failures=$((failures + 1))
    fi
done

if ((failures > 0)); then
    echo "test-lint-rules: $failures check(s) failed" >&2
    exit 1
fi
echo "test-lint-rules: all ${#RULES[@]} custom rules fire, ${#ALLOWED[@]} allowed sites stay silent"
