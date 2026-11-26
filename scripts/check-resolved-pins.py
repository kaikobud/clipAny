#!/usr/bin/env python3 -I
"""Checks that the builds used exactly the pinned package versions (T-116).

SwiftPM quietly resolves again when it can't use a pin, for example when the pinned
release needs a newer Swift than the selected Xcode has; CI then builds (and tests)
different library versions from the ones clipAny ships and credits in About. This
compares what each build checked out (its workspace-state.json) with
Packages/ClipAnyKit/Package.resolved: the same packages, each at the pinned version
and revision.

  check-resolved-pins.py STATE.json [STATE.json …]   check these builds' checkouts
  check-resolved-pins.py --self-test                 show that each problem is caught
"""
import contextlib
import io
import json
import os
import sys
import tempfile

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
RESOLVED = os.path.join(ROOT, "Packages/ClipAnyKit/Package.resolved")


def pinned(resolved):
    """identity -> (version, revision) from a Package.resolved."""
    with open(resolved, encoding="utf-8") as handle:
        data = json.load(handle)
    return {pin["identity"]: (pin["state"].get("version"), pin["state"].get("revision")) for pin in data["pins"]}


def checked_out(state_file):
    """identity -> (version, revision) from a SwiftPM workspace-state.json (remote packages only)."""
    with open(state_file, encoding="utf-8") as handle:
        data = json.load(handle)
    result = {}
    for dependency in data["object"]["dependencies"]:
        reference = dependency["packageRef"]
        if reference.get("kind") not in ("remoteSourceControl", "remote"):
            continue
        checkout = dependency["state"].get("checkoutState", {})
        result[reference["identity"]] = (checkout.get("version"), checkout.get("revision"))
    return result


def problems(resolved, state_file):
    pins = pinned(resolved)
    actual = checked_out(state_file)
    found = []
    for identity in sorted(pins.keys() | actual.keys()):
        if identity not in actual:
            found.append(f"{identity}: pinned but not checked out")
        elif identity not in pins:
            found.append(f"{identity}: checked out but not pinned")
        elif actual[identity] != pins[identity]:
            (want_version, want_revision), (got_version, got_revision) = pins[identity], actual[identity]
            found.append(
                f"{identity}: checked out {got_version} ({got_revision}), pinned {want_version} ({want_revision})"
            )
    return found


def check(state_files, resolved=RESOLVED):
    failed = False
    for state_file in state_files:
        if not os.path.isfile(state_file):
            sys.stderr.write(f"check-resolved-pins: FAILED: {state_file} does not exist (run the build first)\n")
            failed = True
            continue
        found = problems(resolved, state_file)
        for problem in found:
            sys.stderr.write(f"check-resolved-pins: FAILED: {state_file}: {problem}\n")
        if found:
            failed = True
        else:
            sys.stdout.write(f"check-resolved-pins: ok, {state_file} matches Package.resolved ({len(pinned(resolved))} packages)\n")
    return 1 if failed else 0


def self_test():
    alpha = ("1.2.0", "a" * 40)
    beta = ("2.4.0", "b" * 40)
    cases = [
        # name, checked-out packages, expected problem text (None: passes)
        ("same pins", {"alpha": alpha, "beta": beta}, None),
        ("older version (SwiftPM resolved again)", {"alpha": alpha, "beta": ("2.3.0", "c" * 40)}, "checked out 2.3.0"),
        ("same version, other revision", {"alpha": alpha, "beta": ("2.4.0", "d" * 40)}, "pinned 2.4.0"),
        ("pinned package missing", {"alpha": alpha}, "beta: pinned but not checked out"),
        ("extra package", {"alpha": alpha, "beta": beta, "gamma": ("0.1.0", "e" * 40)}, "gamma: checked out but not pinned"),
    ]
    failures = 0
    with tempfile.TemporaryDirectory() as temp:
        resolved = os.path.join(temp, "Package.resolved")
        with open(resolved, "w", encoding="utf-8") as handle:
            json.dump({"pins": [
                {"identity": name, "kind": "remoteSourceControl", "state": {"version": version, "revision": revision}}
                for name, (version, revision) in (("alpha", alpha), ("beta", beta))
            ], "version": 3}, handle)
        for index, (name, packages, expected) in enumerate(cases):
            state_file = os.path.join(temp, f"state-{index}.json")
            dependencies = [
                {"packageRef": {"identity": identity, "kind": "remoteSourceControl"},
                 "state": {"name": "sourceControlCheckout", "checkoutState": {"version": version, "revision": revision}}}
                for identity, (version, revision) in packages.items()
            ]
            # A local (root) package is never compared.
            dependencies.append({"packageRef": {"identity": "clipanykit", "kind": "fileSystem"}, "state": {"name": "fileSystem"}})
            with open(state_file, "w", encoding="utf-8") as handle:
                json.dump({"object": {"dependencies": dependencies}, "version": 7}, handle)
            found = problems(resolved, state_file)
            ok = (not found) if expected is None else any(expected in problem for problem in found)
            sys.stdout.write(f"{'ok  ' if ok else 'FAIL'}  ({name}) {'; '.join(found) or 'no problem'}\n")
            failures += 0 if ok else 1
        missing = os.path.join(temp, "missing.json")
        with contextlib.redirect_stderr(io.StringIO()) as message:
            status = check([missing], resolved)
        status = status if "does not exist" in message.getvalue() else 0
        sys.stdout.write(f"{'ok  ' if status == 1 else 'FAIL'}  (state file missing) exit={status}\n")
        failures += 0 if status == 1 else 1
    if failures:
        sys.stderr.write(f"check-resolved-pins self-test: {failures} case(s) failed\n")
        return 1
    sys.stdout.write("check-resolved-pins self-test: all cases passed\n")
    return 0


if __name__ == "__main__":
    arguments = sys.argv[1:]
    if arguments == ["--self-test"]:
        sys.exit(self_test())
    if not arguments or any(argument.startswith("-") for argument in arguments):
        sys.stderr.write(__doc__)
        sys.exit(2)
    sys.exit(check(arguments))
