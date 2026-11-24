#!/usr/bin/env bash
# Verifies the signature of a built clipAny.app (T-085, ADR-0003, NFR-12, NFR-17).
#
#   CLIPANY_TEAM_ID=… scripts/verify-signature.sh <clipAny.app>   a release build
#   scripts/verify-signature.sh --adhoc <clipAny.app>             a local or CI build without certificates
#   scripts/verify-signature.sh --self-test                       every check must catch its own defect
#
# Both modes: the seal of the app and of everything in it, the Hardened Runtime flag
# and no entitlements on the app, arm64 only, the Hardened Runtime on every nested
# executable, and no get-task-allow or Hardened Runtime exception anywhere.
# Release mode also: everything is signed with a Developer ID Application certificate
# of team CLIPANY_TEAM_ID and has a secure timestamp (notarization needs both).
# --adhoc leaves those three out and checks nothing less otherwise.
#
# The app is only read, never started.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SELF="$ROOT/scripts/verify-signature.sh"

problems=0
problem() {
    echo "verify-signature: FAIL: $*" >&2
    problems=$((problems + 1))
}

# "key key …" of a signature's entitlements, empty when there are none.
entitlement_keys() {
    local xml
    xml="$(codesign -d --entitlements - --xml "$1" 2>/dev/null)" || return 0
    [[ -n "$xml" ]] || return 0
    python3 -I -c 'import plistlib, sys; print(" ".join(sorted(plistlib.loads(sys.stdin.buffer.read()))))' <<<"$xml"
}

has_runtime() { grep -Eq 'flags=0x[0-9a-f]+\(([a-z-]+,)*runtime(,[a-z-]+)*\)' <<<"$1"; }

# Developer ID, team and timestamp of one signature.
check_release_identity() {
    local name="$1" info="$2"
    grep -q '^Authority=Developer ID Application: ' <<<"$info" ||
        problem "$name: not signed with a Developer ID Application certificate"
    grep -qx "TeamIdentifier=$CLIPANY_TEAM_ID" <<<"$info" ||
        problem "$name: the Team ID is not CLIPANY_TEAM_ID ($(grep '^TeamIdentifier=' <<<"$info" || echo none))"
    grep -q '^Timestamp=' <<<"$info" || problem "$name: no secure timestamp"
}

verify() {
    local mode="$1" app="$2" output info keys executable archs file name kind key
    [[ -d "$app" && -f "$app/Contents/Info.plist" ]] || {
        echo "verify-signature: no application at $app" >&2
        return 2
    }
    if [[ "$mode" == release ]] && ! [[ "${CLIPANY_TEAM_ID:-}" =~ ^[A-Z0-9]{10}$ ]]; then
        echo "verify-signature: set CLIPANY_TEAM_ID to the 10-character Team ID (or use --adhoc)" >&2
        return 2
    fi

    output="$(codesign --verify --deep --strict --verbose=2 "$app" 2>&1)" ||
        problem "codesign --verify --deep --strict: $(grep -v -- '^--' <<<"$output" | tr '\n' ' ')"

    info="$(codesign -d --verbose=4 "$app" 2>&1 || true)"
    has_runtime "$info" || problem "the app has no Hardened Runtime flag"
    keys="$(entitlement_keys "$app")"
    [[ -z "$keys" ]] || problem "the app's entitlements are not empty: $keys"
    [[ "$mode" == adhoc ]] || check_release_identity "$(basename "$app")" "$info"

    executable="$app/Contents/MacOS/$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist")"
    archs="$(lipo -archs "$executable" 2>/dev/null || echo none)"
    [[ "$archs" == arm64 ]] || problem "the app's architectures are '$archs', not 'arm64'"

    while IFS= read -r -d '' file; do
        kind="$(file -b "$file")"
        [[ "$kind" == *Mach-O* && "$file" != "$executable" ]] || continue
        name="${file#"$app"/}"
        info="$(codesign -d --verbose=4 "$file" 2>&1 || true)"
        if [[ "$kind" == *executable* ]]; then
            has_runtime "$info" || problem "$name: no Hardened Runtime flag"
        fi
        for key in $(entitlement_keys "$file"); do
            case "$key" in
                com.apple.security.get-task-allow | com.apple.security.cs.*) problem "$name: entitlement $key" ;;
            esac
        done
        [[ "$mode" == adhoc ]] || check_release_identity "$name" "$info"
    done < <(find "$app/Contents" -type f -print0)

    if ((problems > 0)); then
        echo "verify-signature: $problems problem(s) in $app" >&2
        return 1
    fi
    echo "verify-signature: ok ($mode, $archs, Hardened Runtime, no entitlements): $app"
}

# MARK: Self-test

# make_app <folder> [clang -arch …]: a tiny app with one helper, signed ad hoc as a
# correct build would be. Each case below then breaks one thing.
make_app() {
    local app="$1/Sample.app"
    shift
    mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
    plutil -create xml1 "$app/Contents/Info.plist"
    plutil -insert CFBundleExecutable -string Sample "$app/Contents/Info.plist"
    plutil -insert CFBundleIdentifier -string com.example.verify-signature "$app/Contents/Info.plist"
    plutil -insert CFBundlePackageType -string APPL "$app/Contents/Info.plist"
    echo "resource" >"$app/Contents/Resources/file.txt"
    printf 'int main(void) { return 0; }\n' >"$app/../main.c"
    xcrun clang "$@" -o "$app/Contents/MacOS/Sample" "$app/../main.c"
    xcrun clang -arch arm64 -o "$app/Contents/Helpers/helper" "$app/../main.c"
    codesign --force --sign - --options runtime "$app/Contents/Helpers/helper" 2>/dev/null
    codesign --force --sign - --options runtime "$app" 2>/dev/null
}

entitlements_file() {
    plutil -create xml1 "$1"
    /usr/libexec/PlistBuddy -c "Add :$2 bool true" "$1" >/dev/null
}

failures=0
# expect <label> <expected exit status> <expected text> <verify-signature arguments…>
expect() {
    local label="$1" want="$2" text="$3" output status=0
    shift 3
    output="$(CLIPANY_TEAM_ID="${SELF_TEST_TEAM_ID:-}" bash "$SELF" "$@" 2>&1)" || status=$?
    if [[ $status -eq $want && "$output" == *"$text"* ]]; then
        echo "ok    $label"
    else
        echo "FAIL  $label (exit $status, expected $want with \"$text\"):"
        sed 's/^/        /' <<<"$output"
        failures=$((failures + 1))
    fi
}

self_test() {
    local tmp helper=Sample.app/Contents/Helpers/helper
    tmp="$(mktemp -d)"
    # shellcheck disable=SC2064
    trap "rm -rf '${tmp:?}'" EXIT
    local -a arm=(-arch arm64)

    make_app "$tmp/good" "${arm[@]}"
    expect "a correct ad-hoc build passes" 0 "verify-signature: ok (adhoc, arm64" --adhoc "$tmp/good/Sample.app"
    SELF_TEST_TEAM_ID=ABCDE12345 \
        expect "release mode refuses an ad-hoc build" 1 "not signed with a Developer ID" "$tmp/good/Sample.app"
    SELF_TEST_TEAM_ID=ABCDE12345 \
        expect "release mode checks the Team ID" 1 "the Team ID is not CLIPANY_TEAM_ID" "$tmp/good/Sample.app"
    SELF_TEST_TEAM_ID=ABCDE12345 \
        expect "release mode checks the timestamp" 1 "no secure timestamp" "$tmp/good/Sample.app"
    SELF_TEST_TEAM_ID=ABCDE12345 \
        expect "release mode checks nested code" 1 "Contents/Helpers/helper: not signed with" "$tmp/good/Sample.app"
    expect "release mode needs CLIPANY_TEAM_ID" 2 "set CLIPANY_TEAM_ID" "$tmp/good/Sample.app"
    SELF_TEST_TEAM_ID=TEAM_ID_PLACEHOLDER \
        expect "release mode refuses the placeholder Team ID" 2 "set CLIPANY_TEAM_ID" "$tmp/good/Sample.app"
    expect "a missing app is refused" 2 "no application at" --adhoc "$tmp/none.app"

    make_app "$tmp/no-runtime" "${arm[@]}"
    codesign --force --sign - "$tmp/no-runtime/Sample.app" 2>/dev/null
    expect "a missing Hardened Runtime is caught" 1 "the app has no Hardened Runtime" --adhoc "$tmp/no-runtime/Sample.app"

    local key
    for key in com.apple.security.get-task-allow com.apple.security.cs.disable-library-validation com.apple.security.app-sandbox; do
        make_app "$tmp/$key" "${arm[@]}"
        entitlements_file "$tmp/$key.plist" "$key"
        codesign --force --sign - --options runtime --entitlements "$tmp/$key.plist" "$tmp/$key/Sample.app" 2>/dev/null
        expect "entitlement $key is caught" 1 "entitlements are not empty: $key" --adhoc "$tmp/$key/Sample.app"
    done

    make_app "$tmp/universal" -arch arm64 -arch x86_64
    expect "a universal binary is caught" 1 "not 'arm64'" --adhoc "$tmp/universal/Sample.app"
    make_app "$tmp/intel" -arch x86_64
    expect "an Intel binary is caught" 1 "architectures are 'x86_64'" --adhoc "$tmp/intel/Sample.app"

    make_app "$tmp/tampered" "${arm[@]}"
    echo "changed" >"$tmp/tampered/Sample.app/Contents/Resources/file.txt"
    expect "a resource changed after signing is caught" 1 "codesign --verify" --adhoc "$tmp/tampered/Sample.app"

    make_app "$tmp/unsigned" "${arm[@]}"
    codesign --remove-signature "$tmp/unsigned/Sample.app"
    expect "an unsigned app is caught" 1 "codesign --verify" --adhoc "$tmp/unsigned/Sample.app"

    make_app "$tmp/helper-runtime" "${arm[@]}"
    codesign --force --sign - "$tmp/helper-runtime/$helper" 2>/dev/null
    codesign --force --sign - --options runtime "$tmp/helper-runtime/Sample.app" 2>/dev/null
    expect "a helper without Hardened Runtime is caught" 1 "Contents/Helpers/helper: no Hardened Runtime" --adhoc "$tmp/helper-runtime/Sample.app"

    make_app "$tmp/helper-debug" "${arm[@]}"
    entitlements_file "$tmp/debug.plist" com.apple.security.get-task-allow
    codesign --force --sign - --options runtime --entitlements "$tmp/debug.plist" "$tmp/helper-debug/$helper" 2>/dev/null
    codesign --force --sign - --options runtime "$tmp/helper-debug/Sample.app" 2>/dev/null
    expect "get-task-allow on a helper is caught" 1 "Contents/Helpers/helper: entitlement com.apple.security.get-task-allow" --adhoc "$tmp/helper-debug/Sample.app"

    if ((failures > 0)); then
        echo "verify-signature self-test: $failures check(s) failed" >&2
        return 1
    fi
    echo "verify-signature self-test: all checks passed"
}

case "${1:-}" in
    --self-test) self_test ;;
    --adhoc) verify adhoc "${2:?usage: $0 --adhoc <app>}" ;;
    "" | -*)
        echo "usage: $0 [--adhoc] <clipAny.app> | --self-test" >&2
        exit 2
        ;;
    *) verify release "$1" ;;
esac
