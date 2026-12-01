#!/usr/bin/env bash
# Verifies the signature of a built clipAny.app (T-085, ADR-0003, NFR-12, NFR-17).
#
#   CLIPANY_TEAM_ID=… scripts/verify-signature.sh <clipAny.app>   a release build
#   scripts/verify-signature.sh --adhoc <clipAny.app>             a local or CI build without certificates
#   scripts/verify-signature.sh --adhoc-release <clipAny.app>     the ad-hoc signed release (T-114, ADR-0016)
#   scripts/verify-signature.sh --self-test                       every check must catch its own defect
#
# Every mode: the seal of the app and of everything in it, the Hardened Runtime flag on
# the app, arm64 only, the Hardened Runtime on every nested executable, and no
# get-task-allow or Hardened Runtime exception on nested code.
# Release mode (Developer ID, unused since ADR-0016) and --adhoc: no entitlements on the
# app. Release mode also: everything is signed with a Developer ID Application
# certificate of team CLIPANY_TEAM_ID and has a secure timestamp (notarization needs both).
# --adhoc-release: the app's entitlements are exactly
# com.apple.security.cs.disable-library-validation, and a small helper (not the app),
# signed ad hoc with the app's entitlements and the Hardened Runtime, can load the app's
# Sparkle.framework; without the entitlement that load fails (an ad-hoc library has no
# Team ID). Loading runs no update and makes no network call. The self-test's check of
# that failure needs SIP on (T-120): see lv_negative_outcome.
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

LIBRARY_VALIDATION=com.apple.security.cs.disable-library-validation

# sparkle_loads <app> <entitlements file, or "" for none>: a helper signed ad hoc with
# the Hardened Runtime and those entitlements dlopens the app's Sparkle.framework.
# Prints dlopen's error and fails when it can't.
sparkle_loads() {
    local binary="$1/Contents/Frameworks/Sparkle.framework/Sparkle" entitlements="$2" dir status=0
    [[ -e "$binary" ]] || return 1
    dir="$(mktemp -d)"
    printf '%s\n' '#include <dlfcn.h>' '#include <stdio.h>' \
        'int main(int argc, char **argv) {' \
        '    if (argc != 2 || !dlopen(argv[1], RTLD_NOW)) { fprintf(stderr, "%s\n", dlerror()); return 1; }' \
        '    return 0;' '}' >"$dir/load.c"
    if xcrun clang -arch arm64 -o "$dir/load" "$dir/load.c"; then
        if [[ -n "$entitlements" ]]; then
            codesign --force --sign - --options runtime --entitlements "$entitlements" "$dir/load" 2>/dev/null || status=1
        else
            codesign --force --sign - --options runtime "$dir/load" 2>/dev/null || status=1
        fi
        ((status == 0)) && { "$dir/load" "$binary" || status=1; }
    else
        status=1
    fi
    rm -rf "${dir:?}"
    return "$status"
}

# lv_negative_outcome <loaded: yes|no> <`csrutil status` output> <$CI>: what the
# self-test makes of a helper without disable-library-validation loading an ad-hoc
# library (T-120). Refused: ok. Loaded with SIP on: fail, the check caught a real gap.
# Loaded with SIP not on, on CI: notice; GitHub's macOS runners have SIP disabled, and
# then macOS doesn't enforce library validation, so the check proves nothing there
# (make ci on a Mac with SIP on still enforces it). Loaded with SIP not on anywhere
# else: fail, so a developer Mac can't pass the check without running it.
lv_negative_outcome() {
    local loaded="$1" sip="$2" ci="$3"
    if [[ "$loaded" == no ]]; then
        echo ok
    elif [[ "$sip" == "System Integrity Protection status: enabled." ]]; then
        echo fail
    elif [[ "$ci" == true ]]; then
        echo notice
    else
        echo fail
    fi
}

# The ad-hoc release's own checks: exactly one entitlement, and Sparkle loads with it.
check_adhoc_release() {
    local app="$1" keys="$2" entitlements load_error file=""
    [[ "$keys" == "$LIBRARY_VALIDATION" ]] ||
        problem "the app's entitlements are not exactly $LIBRARY_VALIDATION: ${keys:-none}"
    if [[ ! -e "$app/Contents/Frameworks/Sparkle.framework/Sparkle" ]]; then
        problem "no Sparkle.framework in the app"
        return
    fi
    # The helper gets the app's own entitlements (none if it has none).
    entitlements="$(mktemp)"
    codesign -d --entitlements - --xml "$app" >"$entitlements" 2>/dev/null || true
    [[ -s "$entitlements" ]] && file="$entitlements"
    load_error="$(sparkle_loads "$app" "$file" 2>&1)" ||
        problem "Sparkle.framework doesn't load under this signature: $load_error"
    rm -f "${entitlements:?}"
}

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
    if [[ "$mode" == adhoc-release ]]; then
        check_adhoc_release "$app" "$keys"
    else
        [[ -z "$keys" ]] || problem "the app's entitlements are not empty: $keys"
    fi
    [[ "$mode" == release ]] && check_release_identity "$(basename "$app")" "$info"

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
        [[ "$mode" == release ]] && check_release_identity "$name" "$info"
    done < <(find "$app/Contents" -type f -print0)

    if ((problems > 0)); then
        echo "verify-signature: $problems problem(s) in $app" >&2
        return 1
    fi
    if [[ "$mode" == adhoc-release ]]; then
        echo "verify-signature: ok ($mode, $archs, Hardened Runtime, only disable-library-validation, Sparkle loads): $app"
    else
        echo "verify-signature: ok ($mode, $archs, Hardened Runtime, no entitlements): $app"
    fi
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

# make_release_app <folder> [entitlements file]: as make_app, plus a tiny ad-hoc signed
# Sparkle.framework, with the app signed with those entitlements (none when omitted).
make_release_app() {
    local app="$1/Sample.app" framework
    make_app "$1" -arch arm64
    framework="$app/Contents/Frameworks/Sparkle.framework"
    mkdir -p "$framework/Versions/A/Resources"
    printf 'int sparkle_sample(void) { return 1; }\n' >"$1/sparkle.c"
    xcrun clang -arch arm64 -dynamiclib -install_name @rpath/Sparkle.framework/Versions/A/Sparkle \
        -o "$framework/Versions/A/Sparkle" "$1/sparkle.c"
    plutil -create xml1 "$framework/Versions/A/Resources/Info.plist"
    plutil -insert CFBundleIdentifier -string com.example.sparkle "$framework/Versions/A/Resources/Info.plist"
    plutil -insert CFBundleExecutable -string Sparkle "$framework/Versions/A/Resources/Info.plist"
    plutil -insert CFBundlePackageType -string FMWK "$framework/Versions/A/Resources/Info.plist"
    ln -s A "$framework/Versions/Current"
    ln -s Versions/Current/Sparkle "$framework/Sparkle"
    ln -s Versions/Current/Resources "$framework/Resources"
    codesign --force --sign - --options runtime "$framework" 2>/dev/null
    if [[ -n "${2:-}" ]]; then
        codesign --force --sign - --options runtime --entitlements "$2" "$app" 2>/dev/null
    else
        codesign --force --sign - --options runtime "$app" 2>/dev/null
    fi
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

# expect_outcome <label> <expected outcome> <loaded> <SIP status> <CI>
expect_outcome() {
    local label="$1" want="$2" got
    got="$(lv_negative_outcome "$3" "$4" "$5" 2>&1)" || got="error: $got"
    if [[ "$got" == "$want" ]]; then
        echo "ok    $label"
    else
        echo "FAIL  $label (got \"$got\", expected \"$want\")"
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

    # --adhoc-release (T-114): exactly disable-library-validation on the app, and the
    # app's Sparkle.framework loads under the Hardened Runtime with that signature.
    local lv=com.apple.security.cs.disable-library-validation extra
    entitlements_file "$tmp/lv.plist" "$lv"
    make_release_app "$tmp/release" "$tmp/lv.plist"
    expect "a correct ad-hoc release passes" 0 "verify-signature: ok (adhoc-release, arm64" --adhoc-release "$tmp/release/Sample.app"
    expect "--adhoc still refuses the release entitlement" 1 "entitlements are not empty: $lv" --adhoc "$tmp/release/Sample.app"
    make_release_app "$tmp/release-none"
    expect "an ad-hoc release without the entitlement is caught" 1 "entitlements are not exactly $lv" --adhoc-release "$tmp/release-none/Sample.app"
    for extra in com.apple.security.app-sandbox com.apple.security.get-task-allow; do
        entitlements_file "$tmp/two-$extra.plist" "$lv"
        /usr/libexec/PlistBuddy -c "Add :$extra bool true" "$tmp/two-$extra.plist" >/dev/null
        make_release_app "$tmp/release-$extra" "$tmp/two-$extra.plist"
        expect "a second entitlement $extra is caught" 1 "entitlements are not exactly $lv" --adhoc-release "$tmp/release-$extra/Sample.app"
    done
    make_release_app "$tmp/release-no-runtime" "$tmp/lv.plist"
    codesign --force --sign - --entitlements "$tmp/lv.plist" "$tmp/release-no-runtime/Sample.app" 2>/dev/null
    expect "an ad-hoc release without Hardened Runtime is caught" 1 "the app has no Hardened Runtime" --adhoc-release "$tmp/release-no-runtime/Sample.app"
    make_app "$tmp/release-no-sparkle" "${arm[@]}"
    codesign --force --sign - --options runtime --entitlements "$tmp/lv.plist" "$tmp/release-no-sparkle/Sample.app" 2>/dev/null
    expect "an ad-hoc release without Sparkle is caught" 1 "no Sparkle.framework" --adhoc-release "$tmp/release-no-sparkle/Sample.app"
    local loaded=no sip
    sparkle_loads "$tmp/release/Sample.app" "" 2>/dev/null && loaded=yes
    sip="$(csrutil status 2>/dev/null || true)"
    case "$(lv_negative_outcome "$loaded" "$sip" "${CI:-}")" in
        ok) echo "ok    without disable-library-validation the library doesn't load" ;;
        notice)
            echo "note  without disable-library-validation the library loaded, but this machine doesn't enforce" \
                "library validation (${sip:-no SIP status}); make ci on a Mac with SIP on checks it"
            ;;
        *)
            echo "FAIL  the library loaded without disable-library-validation (${sip:-no SIP status})"
            failures=$((failures + 1))
            ;;
    esac
    if sparkle_loads "$tmp/release/Sample.app" "$tmp/lv.plist"; then
        echo "ok    with disable-library-validation the library loads"
    else
        echo "FAIL  the library didn't load with disable-library-validation"
        failures=$((failures + 1))
    fi

    # What a load without the entitlement means depends on SIP (T-120): GitHub's macOS
    # runners have SIP disabled, and then macOS doesn't enforce library validation.
    local sip_on="System Integrity Protection status: enabled."
    local sip_off="System Integrity Protection status: disabled."
    local sip_custom="System Integrity Protection status: unknown (Custom Configuration)."
    expect_outcome "refused with SIP on: ok" ok no "$sip_on" ""
    expect_outcome "refused with SIP off on CI: ok" ok no "$sip_off" true
    expect_outcome "loaded with SIP on: fail" fail yes "$sip_on" ""
    expect_outcome "loaded with SIP on, on CI: fail" fail yes "$sip_on" true
    expect_outcome "loaded with SIP off on CI: notice" notice yes "$sip_off" true
    expect_outcome "loaded with SIP in a custom configuration on CI: notice" notice yes "$sip_custom" true
    expect_outcome "loaded with SIP off on a developer Mac: fail" fail yes "$sip_off" ""
    expect_outcome "loaded with no SIP status on a developer Mac: fail" fail yes "" ""

    if ((failures > 0)); then
        echo "verify-signature self-test: $failures check(s) failed" >&2
        return 1
    fi
    echo "verify-signature self-test: all checks passed"
}

case "${1:-}" in
    --self-test) self_test ;;
    --adhoc) verify adhoc "${2:?usage: $0 --adhoc <app>}" ;;
    --adhoc-release) verify adhoc-release "${2:?usage: $0 --adhoc-release <app>}" ;;
    "" | -*)
        echo "usage: $0 [--adhoc | --adhoc-release] <clipAny.app> | --self-test" >&2
        exit 2
        ;;
    *) verify release "$1" ;;
esac
