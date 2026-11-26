#!/usr/bin/env bash
# Selects the Xcode used to build clipAny (ADR-0012 §3).
#
#   CI=true      Picks the newest /Applications/Xcode_16.3* or Xcode_16.4*: the Xcode 16
#                releases that ship Swift 6.1, the oldest Swift the pinned packages accept
#                (GRDB 7.12 and KeyboardShortcuts 2.4 declare swift-tools-version 6.1;
#                ADR-0004, ADR-0012, T-116). 16.0-16.2 (Swift 6.0) and 26.x are never
#                picked; with neither 16.3 nor 16.4 it fails (CI runs on macos-15, T-115).
#                CLIPANY_ALLOW_ANY_XCODE is ignored.
#   local        Uses the currently selected Xcode ($DEVELOPER_DIR, else xcode-select).
#                Xcode 16 is accepted as is. Any other version needs
#                CLIPANY_ALLOW_ANY_XCODE=1, which prints a "not the CI toolchain"
#                warning; without it the script exits non-zero.
#
# Output: the selected DEVELOPER_DIR on stdout (one line); diagnostics, including
# `xcodebuild -version` and `swift --version`, on stderr. In GitHub Actions the
# selection is also appended to $GITHUB_ENV for later steps.
#
# Usage: DEVELOPER_DIR="$(scripts/select-xcode.sh)" && export DEVELOPER_DIR
#        scripts/select-xcode.sh --self-test
set -euo pipefail

REQUIRED_MAJOR=16
# The Xcode 16 minor releases that ship Swift 6.1 (16.3: 6.1, 16.4: 6.1.2).
CI_MIN_MINOR=3
CI_MAX_MINOR=4
CI_RANGE="$REQUIRED_MAJOR.$CI_MIN_MINOR-$REQUIRED_MAJOR.$CI_MAX_MINOR (Swift 6.1)"
SEARCH_DIR="${CLIPANY_XCODE_SEARCH_DIR:-/Applications}"

log() { printf '%s\n' "$*" >&2; }
fail() {
    log "select-xcode: ERROR: $*"
    exit 1
}

select_xcode() {
    local developer_dir
    if [[ "${CI:-}" == "true" ]]; then
        if [[ -n "${CLIPANY_ALLOW_ANY_XCODE:-}" ]]; then
            log "select-xcode: CLIPANY_ALLOW_ANY_XCODE is ignored when CI=true; CI always uses Xcode $REQUIRED_MAJOR."
        fi
        local newest="" best="" app name version
        # Xcode_16.app is 16.0; Xcode_16.4.app and Xcode_16.4.0.app are 16.4. Links count too.
        for app in "$SEARCH_DIR"/Xcode_"$REQUIRED_MAJOR".app "$SEARCH_DIR"/Xcode_"$REQUIRED_MAJOR".*.app; do
            [[ -d "$app" ]] || continue
            name="$(basename "$app" .app)"
            version="${name#Xcode_}"
            [[ "$version" == *.* ]] || version="$version.0"
            local minor="${version#*.}"
            minor="${minor%%.*}"
            [[ "$minor" =~ ^[0-9]+$ ]] && ((minor >= CI_MIN_MINOR && minor <= CI_MAX_MINOR)) || continue
            if [[ -z "$best" ]] || [[ "$(printf '%s\n%s\n' "$best" "$version" | sort -V | tail -n 1)" == "$version" ]]; then
                best="$version"
                newest="$app"
            fi
        done
        [[ -n "$newest" ]] ||
            fail "CI=true but no Xcode $CI_RANGE is installed in $SEARCH_DIR (ADR-0012; the pinned packages need Swift 6.1)."
        developer_dir="$newest/Contents/Developer"
    else
        developer_dir="${DEVELOPER_DIR:-$(xcode-select -p 2>/dev/null || true)}"
        [[ -n "$developer_dir" ]] || fail "no Xcode is selected. Install Xcode, or export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer."
        if [[ "$developer_dir" == *CommandLineTools* ]]; then
            fail "the Command Line Tools are selected ($developer_dir), not Xcode. Export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer or run xcode-select -s."
        fi
    fi

    local version_output version major
    version_output="$(DEVELOPER_DIR="$developer_dir" xcodebuild -version 2>&1)" ||
        fail "xcodebuild -version failed for $developer_dir: $version_output"
    version="$(awk '/^Xcode /{print $2; exit}' <<<"$version_output")"
    major="${version%%.*}"
    [[ -n "$major" ]] || fail "could not parse the Xcode version from: $version_output"

    log "select-xcode: candidate DEVELOPER_DIR=$developer_dir"
    log "$version_output"
    DEVELOPER_DIR="$developer_dir" swift --version 2>&1 | sed 's/^/    /' >&2 || true

    local minor="${version#*.}"
    minor="${minor%%.*}"
    if [[ "${CI:-}" == "true" && "$major" == "$REQUIRED_MAJOR" && "$minor" =~ ^[0-9]+$ ]] &&
        ((minor < CI_MIN_MINOR || minor > CI_MAX_MINOR)); then
        fail "CI requires Xcode $CI_RANGE, found Xcode $version at $developer_dir."
    fi
    if [[ "$major" != "$REQUIRED_MAJOR" ]]; then
        if [[ "${CI:-}" == "true" ]]; then
            fail "CI requires Xcode $REQUIRED_MAJOR, found Xcode $version at $developer_dir."
        elif [[ "${CLIPANY_ALLOW_ANY_XCODE:-}" == "1" ]]; then
            log "select-xcode: WARNING: using Xcode $version at $developer_dir. This is NOT the CI toolchain (Xcode $CI_RANGE on macos-15);"
            log "select-xcode: WARNING: a local pass does not prove Xcode $REQUIRED_MAJOR compatibility (ADR-0012)."
        else
            fail "Xcode $version is selected, but clipAny's CI toolchain is Xcode $REQUIRED_MAJOR. To build locally with this Xcode anyway, set CLIPANY_ALLOW_ANY_XCODE=1 (for example: CLIPANY_ALLOW_ANY_XCODE=1 make ci)."
        fi
    fi

    log "select-xcode: selected DEVELOPER_DIR=$developer_dir"

    if [[ "${CI:-}" == "true" && -n "${GITHUB_ENV:-}" ]]; then
        echo "DEVELOPER_DIR=$developer_dir" >>"$GITHUB_ENV"
    fi
    printf '%s\n' "$developer_dir"
}

self_test() {
    local script tmp stub failures=0
    script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' RETURN
    stub="$tmp/bin"
    mkdir -p "$stub" "$tmp/Applications/Xcode.app/Contents/Developer"
    cat >"$stub/xcodebuild" <<'STUB'
#!/usr/bin/env bash
printf 'Xcode %s\nBuild version STUB\n' "${STUB_XCODE_VERSION:?}"
STUB
    cat >"$stub/swift" <<'STUB'
#!/usr/bin/env bash
echo "Apple Swift version (stub)"
STUB
    chmod +x "$stub/xcodebuild" "$stub/swift"
    local xcode27="$tmp/Applications/Xcode.app/Contents/Developer"

    # run <name> <expected: zero|nonzero> <must-contain or ""> <env assignments…>
    run_case() {
        local name="$1" expect="$2" needle="$3"
        shift 3
        local output status=0
        output="$(env -i HOME="$HOME" PATH="$stub:/usr/bin:/bin" CLIPANY_XCODE_SEARCH_DIR="$tmp/Applications" "$@" \
            bash "$script" 2>&1)" || status=$?
        local ok=1
        [[ "$expect" == "zero" && $status -ne 0 ]] && ok=0
        [[ "$expect" == "nonzero" && $status -eq 0 ]] && ok=0
        [[ -n "$needle" && "$output" != *"$needle"* ]] && ok=0
        if ((ok)); then
            echo "ok    ($name) exit=$status"
        else
            echo "FAIL  ($name) exit=$status, expected $expect${needle:+ and output containing '$needle'}"
            sed 's/^/        /' <<<"$output"
            failures=$((failures + 1))
        fi
    }

    run_case "a: CI=true, only Xcode 27" nonzero "(Swift 6.1) is installed" \
        CI=true STUB_XCODE_VERSION=27.2 DEVELOPER_DIR="$xcode27"
    run_case "b: CI=true + override, only Xcode 27" nonzero "ignored when CI=true" \
        CI=true CLIPANY_ALLOW_ANY_XCODE=1 STUB_XCODE_VERSION=27.2 DEVELOPER_DIR="$xcode27"
    run_case "c: local, Xcode 27, no override" nonzero "set CLIPANY_ALLOW_ANY_XCODE=1" \
        STUB_XCODE_VERSION=27.2 DEVELOPER_DIR="$xcode27"
    run_case "d: local, Xcode 27, override" zero "NOT the CI toolchain" \
        CLIPANY_ALLOW_ANY_XCODE=1 STUB_XCODE_VERSION=27.2 DEVELOPER_DIR="$xcode27"
    run_case "e: local, Command Line Tools selected" nonzero "Command Line Tools" \
        CLIPANY_ALLOW_ANY_XCODE=1 STUB_XCODE_VERSION=27.2 DEVELOPER_DIR=/Library/Developer/CommandLineTools

    mkdir -p "$tmp/Applications/Xcode_16.app/Contents/Developer" "$tmp/Applications/Xcode_16.2.app/Contents/Developer" \
        "$tmp/Applications/Xcode_26.1.app/Contents/Developer"
    run_case "f: CI=true, only Xcode 16.0, 16.2 (Swift 6.0) and 26.1" nonzero "(Swift 6.1) is installed" \
        CI=true STUB_XCODE_VERSION=16.2
    mkdir -p "$tmp/Applications/Xcode_16.3.app/Contents/Developer" "$tmp/Applications/Xcode_16.4.0.app/Contents/Developer"
    run_case "h: CI=true, Xcode 16.0, 16.2, 16.3, 16.4 and 26.1: picks 16.4" zero "selected DEVELOPER_DIR=$tmp/Applications/Xcode_16.4.0.app" \
        CI=true STUB_XCODE_VERSION=16.4
    run_case "i: CI=true refuses a 16.2 that reports itself from a 16.4 folder" nonzero "Xcode 16.3-16.4 (Swift 6.1), found Xcode 16.2" \
        CI=true STUB_XCODE_VERSION=16.2
    run_case "g: local, Xcode 16, no override" zero "" \
        STUB_XCODE_VERSION=16.2 DEVELOPER_DIR="$tmp/Applications/Xcode_16.2.app/Contents/Developer"

    if ((failures > 0)); then
        echo "select-xcode self-test: $failures case(s) failed" >&2
        return 1
    fi
    echo "select-xcode self-test: all cases passed"
}

case "${1:-}" in
    --self-test) self_test ;;
    "") select_xcode ;;
    *)
        log "usage: $0 [--self-test]"
        exit 2
        ;;
esac
