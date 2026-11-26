#!/usr/bin/env python3 -I
"""Guards ~/Library/Preferences against the test suites' settings files (T-112).

A `UserDefaults(suiteName: "test-<UUID>")` suite leaves `test-<UUID>.plist` in
~/Library/Preferences even after `removePersistentDomain`, because the emptied domain is
written out when the test process exits. The test suites keep their settings in
`InMemoryDefaults` (ClipTestSupport) instead; this script makes sure it stays that way.

  check-test-preferences.py --snapshot FILE   write the names of the guarded files to FILE
  check-test-preferences.py --compare FILE    fail if a guarded file appeared since FILE
  check-test-preferences.py --scan            fail if a test source creates a real suite
  check-test-preferences.py --self-test       show that each of these catches what it should

The guarded files are regular files directly in ~/Library/Preferences named exactly
`test-` or `cycling-` + an upper-case UUID + `.plist`. This script only reads: it never
removes or changes a preferences file.
"""
import os
import re
import sys
import tempfile

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
PREFERENCES = os.path.expanduser("~/Library/Preferences")
UUID = r"[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}"
PREFIXES = ("test-", "cycling-")
GUARDED = re.compile(r"^(?:" + "|".join(re.escape(p) for p in PREFIXES) + r")" + UUID + r"\.plist$")
# The test sources: everything the package and app test targets compile, except
# ClipTestSupport (under Sources/), where InMemoryDefaults lives.
SCAN_ROOTS = ("Packages/ClipAnyKit/Tests", "Tests")
FORBIDDEN = (
    (re.compile(r"\bUserDefaults\(suiteName:"), "creates a real UserDefaults suite (use InMemoryDefaults)"),
    (re.compile(r"\?\?\s*UserDefaults\(\)"), "falls back to the standard UserDefaults"),
)


def guarded_files(directory):
    names = []
    for name in os.listdir(directory):
        path = os.path.join(directory, name)
        if GUARDED.match(name) and os.path.isfile(path) and not os.path.islink(path):
            names.append(name)
    return sorted(names)


def counts(names):
    return ", ".join(f"{prefix}<UUID>: {sum(n.startswith(prefix) for n in names)}" for prefix in PREFIXES)


def snapshot(target, directory=PREFERENCES):
    names = guarded_files(directory)
    with open(target, "w", encoding="utf-8") as handle:
        handle.write("".join(name + "\n" for name in names))
    print(f"check-test-preferences: before the tests: {counts(names)}")


def compare(source, directory=PREFERENCES):
    with open(source, encoding="utf-8") as handle:
        before = {line.strip() for line in handle if line.strip()}
    after = guarded_files(directory)
    new = [name for name in after if name not in before]
    print(f"check-test-preferences: after the tests: {counts(after)}")
    if not new:
        print("check-test-preferences: ok, the tests left no test-<UUID> or cycling-<UUID> preferences file")
        return 0
    print(f"check-test-preferences: FAILED: the tests left {len(new)} file(s) in {directory}: {counts(new)}", file=sys.stderr)
    for name in new[:10]:
        print(f"  {name}", file=sys.stderr)
    if len(new) > 10:
        print(f"  … and {len(new) - 10} more", file=sys.stderr)
    return 1


def scan(root=ROOT):
    problems = []
    for top in SCAN_ROOTS:
        for folder, _, files in os.walk(os.path.join(root, top)):
            for name in sorted(files):
                if not name.endswith(".swift"):
                    continue
                path = os.path.join(folder, name)
                with open(path, encoding="utf-8") as handle:
                    for number, line in enumerate(handle, 1):
                        if line.lstrip().startswith("//"):
                            continue
                        for pattern, why in FORBIDDEN:
                            if pattern.search(line):
                                problems.append(f"{os.path.relpath(path, root)}:{number}: {why}")
    if problems:
        print(f"check-test-preferences: FAILED: {len(problems)} line(s) in the test sources:", file=sys.stderr)
        for problem in problems:
            print(f"  {problem}", file=sys.stderr)
        return 1
    print("check-test-preferences: ok, no test source creates a real UserDefaults suite")
    return 0


def self_test():
    failures = 0

    def check(what, condition):
        nonlocal failures
        print(("ok    " if condition else "FAIL  ") + what)
        failures += 0 if condition else 1

    uuid = "0123ABCD-0000-4000-8000-00000000000A"
    with tempfile.TemporaryDirectory() as temp:
        prefs = os.path.join(temp, "Preferences")
        os.mkdir(prefs)
        for name in (f"test-{uuid}.plist", "com.clipany.app.plist"):
            open(os.path.join(prefs, name), "w").close()
        listing = os.path.join(temp, "before.txt")
        quiet = open(os.devnull, "w")
        stdout, stderr = sys.stdout, sys.stderr
        try:
            sys.stdout = sys.stderr = quiet
            snapshot(listing, prefs)
            unchanged = compare(listing, prefs)
            for name in (f"test-{uuid.lower()}.plist", f"other-{uuid}.plist", f"test-{uuid}.plist.bak"):
                open(os.path.join(prefs, name), "w").close()
            os.symlink(os.path.join(prefs, "com.clipany.app.plist"), os.path.join(prefs, f"cycling-{uuid}.plist"))
            os.mkdir(os.path.join(prefs, f"test-{uuid[:-1]}B.plist"))
            unrelated = compare(listing, prefs)
            open(os.path.join(prefs, f"test-{uuid[:-1]}C.plist"), "w").close()
            new_test = compare(listing, prefs)
            os.remove(os.path.join(prefs, f"test-{uuid[:-1]}C.plist"))
            open(os.path.join(prefs, f"cycling-{uuid[:-1]}D.plist"), "w").close()
            new_cycling = compare(listing, prefs)

            sources = os.path.join(temp, "repo")
            tests = os.path.join(sources, "Tests", "SomeTests")
            os.makedirs(tests)
            good = os.path.join(tests, "Good.swift")
            with open(good, "w") as handle:
                handle.write('/// Not `UserDefaults(suiteName:)`.\nlet d = InMemoryDefaults(suiteName: "test-x")\n')
            clean = scan(sources)
            bad = os.path.join(tests, "Bad.swift")
            with open(bad, "w") as handle:
                handle.write('let d = UserDefaults(suiteName: "test-x")\n')
            real_suite = scan(sources)
            with open(bad, "w") as handle:
                handle.write("let d = Optional<UserDefaults>.none ?? UserDefaults()\n")
            fallback = scan(sources)
        finally:
            sys.stdout, sys.stderr = stdout, stderr
            quiet.close()
        check("no change passes --compare", unchanged == 0)
        check("lower-case UUIDs, other prefixes, other suffixes, links and folders are not counted", unrelated == 0)
        check("a new test-<UUID>.plist fails --compare", new_test == 1)
        check("a new cycling-<UUID>.plist fails --compare", new_cycling == 1)
        check("comments and InMemoryDefaults pass --scan", clean == 0)
        check("UserDefaults(suiteName:) in a test source fails --scan", real_suite == 1)
        check("a ?? UserDefaults() fallback in a test source fails --scan", fallback == 1)
        check("the self-test left com.clipany.app.plist alone", os.path.isfile(os.path.join(prefs, "com.clipany.app.plist")))
    if failures:
        print(f"check-test-preferences self-test: {failures} check(s) failed", file=sys.stderr)
        return 1
    print("check-test-preferences self-test: all checks passed")
    return 0


def main(arguments):
    if arguments == ["--self-test"]:
        return self_test()
    if arguments == ["--scan"]:
        return scan()
    if len(arguments) == 2 and arguments[0] == "--snapshot":
        snapshot(arguments[1])
        return 0
    if len(arguments) == 2 and arguments[0] == "--compare":
        return compare(arguments[1])
    print(__doc__.strip().split("\n\n")[1], file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
