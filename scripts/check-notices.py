#!/usr/bin/env python3 -I
"""Checks the third-party notices that About shows (T-105).

Every package in Packages/ClipAnyKit/Package.resolved must have its whole licence file,
unchanged, in App/Resources/ThirdPartyNotices/<identity>.txt, and there must be no notice
for a package that isn't resolved. The licence file is read from the resolved checkout
(Packages/ClipAnyKit/.build/checkouts/<name>, which `swift build` creates).

  check-notices.py                    check the repository
  check-notices.py --checkouts DIR    read the licence files from DIR instead
  check-notices.py --self-test        show that each problem is caught
"""
import json
import os
import re
import shutil
import sys
import tempfile

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
RESOLVED = "Packages/ClipAnyKit/Package.resolved"
NOTICES = "App/Resources/ThirdPartyNotices"
CHECKOUTS = "Packages/ClipAnyKit/.build/checkouts"
LICENCE_NAME = re.compile(r"^(licen[cs]e|copying)(\.(md|txt))?$", re.IGNORECASE)


def pins(resolved):
    with open(resolved, encoding="utf-8") as handle:
        data = json.load(handle)
    result = {}
    for pin in data["pins"]:
        name = pin["location"].rstrip("/").rsplit("/", 1)[-1]
        result[pin["identity"]] = name[:-4] if name.endswith(".git") else name
    return result


def licence_file(checkout):
    if not os.path.isdir(checkout):
        return None
    found = sorted(name for name in os.listdir(checkout) if LICENCE_NAME.match(name))
    return os.path.join(checkout, found[0]) if found else None


def problems(resolved, notices, checkouts):
    found = []
    wanted = pins(resolved)
    present = {name[:-4] for name in os.listdir(notices) if name.endswith(".txt")} if os.path.isdir(notices) else set()
    for identity in sorted(set(wanted) - present):
        found.append(f"{identity}: no notice file {NOTICES}/{identity}.txt")
    for identity in sorted(present - set(wanted)):
        found.append(f"{identity}: a notice for a package that isn't in Package.resolved")
    for identity in sorted(set(wanted) & present):
        source = licence_file(os.path.join(checkouts, wanted[identity]))
        if source is None:
            found.append(f"{identity}: no licence file in the checkout {wanted[identity]} (run swift build first)")
            continue
        with open(source, "rb") as handle:
            original = handle.read()
        with open(os.path.join(notices, f"{identity}.txt"), "rb") as handle:
            copy = handle.read()
        if copy != original:
            found.append(f"{identity}: the notice differs from {wanted[identity]}/{os.path.basename(source)}")
    return found, len(wanted)


def check(checkouts):
    found, count = problems(os.path.join(ROOT, RESOLVED), os.path.join(ROOT, NOTICES), checkouts)
    if found:
        print("check-notices: FAILED", file=sys.stderr)
        for problem in found:
            print(f"  {problem}", file=sys.stderr)
        return 1
    print(f"check-notices: ok ({count} packages, each notice identical to its licence file)")
    return 0


def self_test():
    failures = 0
    with tempfile.TemporaryDirectory() as temp:
        resolved = os.path.join(temp, "Package.resolved")
        with open(resolved, "w", encoding="utf-8") as handle:
            json.dump({"pins": [
                {"identity": "alpha.swift", "location": "https://example.invalid/Owner/Alpha.swift.git"},
                {"identity": "beta", "location": "https://example.invalid/Owner/Beta"},
            ]}, handle)
        checkouts = os.path.join(temp, "checkouts")
        for name, file, text in (("Alpha.swift", "LICENSE", "Alpha licence\n"), ("Beta", "license.md", "Beta licence\n")):
            os.makedirs(os.path.join(checkouts, name))
            with open(os.path.join(checkouts, name, file), "w", encoding="utf-8") as handle:
                handle.write(text)
        good = os.path.join(temp, "good")
        os.makedirs(good)
        for identity, text in (("alpha.swift", "Alpha licence\n"), ("beta", "Beta licence\n")):
            with open(os.path.join(good, f"{identity}.txt"), "w", encoding="utf-8") as handle:
                handle.write(text)

        def variant(name, change):
            folder = os.path.join(temp, name)
            shutil.copytree(good, folder)
            change(folder)
            return folder

        def write(path, text):
            with open(path, "w", encoding="utf-8") as handle:
                handle.write(text)

        cases = [
            ("complete notices pass", good, checkouts, None),
            ("a missing notice is caught", variant("missing", lambda f: os.remove(os.path.join(f, "beta.txt"))), checkouts, "no notice file"),
            ("a notice without a package is caught", variant("extra", lambda f: write(os.path.join(f, "gamma.txt"), "x")), checkouts, "isn't in Package.resolved"),
            ("a changed notice is caught", variant("changed", lambda f: write(os.path.join(f, "beta.txt"), "Beta licence")), checkouts, "differs"),
            ("a missing checkout is caught", good, os.path.join(temp, "nowhere"), "no licence file in the checkout"),
        ]
        for what, notices, where, expected in cases:
            found, _ = problems(resolved, notices, where)
            ok = not found if expected is None else any(expected in problem for problem in found)
            print(("ok    " if ok else "FAIL  ") + what + ("" if ok else f": {found}"))
            failures += 0 if ok else 1
    if failures:
        print(f"check-notices self-test: {failures} check(s) failed", file=sys.stderr)
        return 1
    print("check-notices self-test: all checks passed")
    return 0


def main(arguments):
    if arguments == ["--self-test"]:
        return self_test()
    if not arguments:
        return check(os.path.join(ROOT, CHECKOUTS))
    if len(arguments) == 2 and arguments[0] == "--checkouts":
        return check(arguments[1])
    print(__doc__.strip().split("\n\n")[1], file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
