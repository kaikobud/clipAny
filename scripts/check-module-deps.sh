#!/usr/bin/env bash
# Checks the ClipAnyKit target graph against scripts/allowed-module-deps.json (ADR-0002).
#
#   scripts/check-module-deps.sh                      describe the package and check it
#   scripts/check-module-deps.sh --describe-json F    check a saved `swift package describe --type json`
#   scripts/check-module-deps.sh --self-test          a forbidden edge (ClipPopupUI → ClipHistory)
#                                                     must make the check fail
#
# Fails when any non-test target's direct dependencies differ from the allowlist,
# when a target is missing from either side, or when a UI target reaches
# ClipHistory/GRDB through any path.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ALLOWED="$ROOT/scripts/allowed-module-deps.json"
PACKAGE="$ROOT/Packages/ClipAnyKit"

describe() {
    swift package --package-path "$PACKAGE" describe --type json 2>/dev/null
}

check() {
    local describe_json="$1"
    python3 -I - "$ALLOWED" "$describe_json" <<'PY'
import json
import sys

allowed_doc = json.load(open(sys.argv[1]))
described = json.load(open(sys.argv[2]))
allowed = allowed_doc["targets"]

actual = {}
for target in described["targets"]:
    if target.get("type") == "test":
        continue
    deps = (target.get("target_dependencies") or []) + (target.get("product_dependencies") or [])
    actual[target["name"]] = sorted(deps)

errors = []
for name in sorted(set(actual) - set(allowed)):
    errors.append(f"{name}: target is not in allowed-module-deps.json (add a row and update ADR-0002)")
for name in sorted(set(allowed) - set(actual)):
    errors.append(f"{name}: listed in allowed-module-deps.json but not in the package")
for name in sorted(set(actual) & set(allowed)):
    want, got = sorted(allowed[name]), actual[name]
    if want != got:
        extra = sorted(set(got) - set(want))
        missing = sorted(set(want) - set(got))
        detail = []
        if extra:
            detail.append("not allowed: " + ", ".join(f"{name} → {d}" for d in extra))
        if missing:
            detail.append("expected but absent: " + ", ".join(missing))
        errors.append(f"{name}: " + "; ".join(detail))

rule = allowed_doc["uiTargetsNeverReach"]
def closure(start):
    seen, stack = set(), list(actual.get(start, []))
    while stack:
        dep = stack.pop()
        if dep not in seen:
            seen.add(dep)
            stack.extend(actual.get(dep, []))
    return seen
for ui in rule["targets"]:
    reached = sorted(closure(ui) & set(rule["forbidden"]))
    if reached:
        errors.append(f"{ui}: UI target reaches {', '.join(reached)} (architecture §2: UI never touches persistence)")

if errors:
    print("check-module-deps: FAILED", file=sys.stderr)
    for e in errors:
        print("  " + e, file=sys.stderr)
    sys.exit(1)
print(f"check-module-deps: ok ({len(actual)} targets match allowed-module-deps.json; UI targets never reach {', '.join(rule['forbidden'])})")
PY
}

self_test() {
    local tmp
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' RETURN
    describe >"$tmp/describe.json"
    check "$tmp/describe.json" || {
        echo "check-module-deps self-test: FAIL: the real package does not pass" >&2
        return 1
    }
    python3 -I - "$tmp/describe.json" "$tmp/forbidden.json" <<'PY'
import json
import sys
doc = json.load(open(sys.argv[1]))
for target in doc["targets"]:
    if target["name"] == "ClipPopupUI":
        target["target_dependencies"] = (target.get("target_dependencies") or []) + ["ClipHistory"]
json.dump(doc, open(sys.argv[2], "w"))
PY
    local output status=0
    output="$(check "$tmp/forbidden.json" 2>&1)" || status=$?
    echo "$output"
    if [[ $status -ne 0 && "$output" == *"ClipPopupUI → ClipHistory"* ]]; then
        echo "check-module-deps self-test: ok (the forbidden edge ClipPopupUI → ClipHistory is rejected)"
    else
        echo "check-module-deps self-test: FAIL: the forbidden edge was not rejected (exit $status)" >&2
        return 1
    fi
}

case "${1:-}" in
    "")
        tmp="$(mktemp)"
        trap 'rm -f "$tmp"' EXIT
        describe >"$tmp"
        check "$tmp"
        ;;
    --describe-json) check "${2:?usage: $0 --describe-json FILE}" ;;
    --self-test) self_test ;;
    *)
        echo "usage: $0 [--describe-json FILE | --self-test]" >&2
        exit 2
        ;;
esac
