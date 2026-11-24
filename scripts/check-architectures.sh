#!/usr/bin/env bash
# Checks that a built clipAny.app is arm64 only (T-090, NFR-16).
#
#   scripts/check-architectures.sh <clipAny.app>
#   scripts/check-architectures.sh --self-test     a universal, an Intel and a missing binary are caught
#
# Every file in Contents/MacOS is checked: in a Debug build the executable is a stub and
# the code is in clipAny.debug.dylib. Contents/Frameworks is not: Sparkle is universal.
# The app is only read, never started.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SELF="$ROOT/scripts/check-architectures.sh"

check() {
    local app="$1" executable file archs count=0 failed=0
    [[ -f "$app/Contents/Info.plist" ]] || {
        echo "check-architectures: no application at $app" >&2
        return 2
    }
    executable="$app/Contents/MacOS/$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist")"
    [[ -f "$executable" ]] || {
        echo "check-architectures: FAIL: no executable at $executable" >&2
        return 1
    }
    for file in "$app/Contents/MacOS/"*; do
        archs="$(lipo -archs "$file" 2>/dev/null || echo none)"
        echo "lipo -archs $(basename "$file"): $archs"
        count=$((count + 1))
        if [[ "$archs" != arm64 ]]; then
            echo "check-architectures: FAIL: $(basename "$file") is '$archs', not 'arm64'" >&2
            failed=1
        fi
    done
    ((failed == 0)) || return 1
    echo "check-architectures: ok ($count file(s), arm64 only): $app"
}

failures=0
# expect <label> <expected exit status> <expected text> <app>
expect() {
    local label="$1" want="$2" text="$3" output status=0
    output="$(bash "$SELF" "$4" 2>&1)" || status=$?
    if [[ $status -eq $want && "$output" == *"$text"* ]]; then
        echo "ok    $label"
    else
        echo "FAIL  $label (exit $status, expected $want with \"$text\"):"
        sed 's/^/        /' <<<"$output"
        failures=$((failures + 1))
    fi
}

# make_app <folder> [clang -arch …]: an app whose executable has these architectures.
make_app() {
    local app="$1/Sample.app"
    shift
    mkdir -p "$app/Contents/MacOS"
    plutil -create xml1 "$app/Contents/Info.plist"
    plutil -insert CFBundleExecutable -string Sample "$app/Contents/Info.plist"
    printf 'int main(void) { return 0; }\n' >"$app/../main.c"
    xcrun clang "$@" -o "$app/Contents/MacOS/Sample" "$app/../main.c"
}

self_test() {
    local tmp
    tmp="$(mktemp -d)"
    # shellcheck disable=SC2064
    trap "rm -rf '${tmp:?}'" EXIT

    make_app "$tmp/good" -arch arm64
    expect "an arm64 app passes" 0 "lipo -archs Sample: arm64" "$tmp/good/Sample.app"
    make_app "$tmp/universal" -arch arm64 -arch x86_64
    expect "a universal app is caught" 1 "not 'arm64'" "$tmp/universal/Sample.app"
    make_app "$tmp/intel" -arch x86_64
    expect "an Intel app is caught" 1 "is 'x86_64', not 'arm64'" "$tmp/intel/Sample.app"
    make_app "$tmp/library" -arch arm64
    xcrun clang -arch arm64 -arch x86_64 -dynamiclib -o "$tmp/library/Sample.app/Contents/MacOS/Sample.debug.dylib" "$tmp/library/main.c"
    expect "a universal library beside an arm64 stub is caught" 1 "Sample.debug.dylib is" "$tmp/library/Sample.app"
    make_app "$tmp/missing" -arch arm64
    rm "${tmp:?}/missing/Sample.app/Contents/MacOS/Sample"
    expect "a missing executable is caught" 1 "no executable at" "$tmp/missing/Sample.app"
    expect "a missing app is refused" 2 "no application at" "$tmp/none.app"

    if ((failures > 0)); then
        echo "check-architectures self-test: $failures check(s) failed" >&2
        return 1
    fi
    echo "check-architectures self-test: all checks passed"
}

case "${1:-}" in
    --self-test) self_test ;;
    "" | -*)
        echo "usage: $0 <clipAny.app> | --self-test" >&2
        exit 2
        ;;
    *) check "$1" ;;
esac
