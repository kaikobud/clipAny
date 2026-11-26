#!/usr/bin/env python3 -I
"""Checks docs/release-checklist.md against the backlog (T-089).

Every done task with an open Definition-of-Done item in docs/03-tasks.md must have a
row, as must the manual checks that earlier tasks only describe in their notes. Every
row needs an owner and a result field, and the first-push item must be there.
--self-test shows that each of these is caught.
"""
import os
import re
import sys

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
# Manual checks without an open box: the first CI run, the real-budget performance runs,
# the VoiceOver checks. (T-083's German review went with German, T-103.)
ALSO = ["T-007", "T-074", "T-075", "T-076", "T-077", "T-078", "T-079", "T-080", "T-082"]
FIRST_PUSH = "CI green on the first push to a GitHub remote"


def read(name):
    with open(os.path.join(ROOT, name), encoding="utf-8") as file:
        return file.read()


def problems(tasks, checklist):
    found = []
    wanted = set(ALSO)
    for block in re.split(r"^### - ", tasks, flags=re.M)[1:]:
        # A block ends where the next heading starts (the milestone heading, for the last one).
        block = re.split(r"^## ", block, flags=re.M)[0]
        match = re.match(r"\[x\] (T-\d{3})", block)
        if match and re.search(r"^ +- \[ \] ", block, flags=re.M):
            wanted.add(match.group(1))
    rows = [[cell.strip() for cell in line.strip().strip("|").split("|")] for line in re.findall(r"^\| [A-Z]-\d+ \|.*$", checklist, flags=re.M)]
    listed = set()
    identifiers = [row[0] for row in rows]
    for row in rows:
        if len(row) != 5:
            found.append(f"{row[0]}: {len(row)} columns instead of 5")
            continue
        listed.update(re.findall(r"T-\d{3}", row[1]))
        if not row[3]:
            found.append(f"{row[0]}: no owner")
        if not row[4]:
            found.append(f"{row[0]}: no result")
    found += [f"{name}: listed twice" for name in sorted(set(identifiers)) if identifiers.count(name) > 1]
    found += [f"{task}: has an open manual check but no row" for task in sorted(wanted - listed)]
    if FIRST_PUSH not in checklist:
        found.append(f"the item '{FIRST_PUSH}' is missing")
    return found, len(rows), len(wanted)


def self_test():
    tasks = "### - [x] T-900 · One\n  - [x] a\n  - [ ] Manual: b\n### - [ ] T-901 · Not done\n  - [ ] c\n"
    extra = "| A-2 | " + ", ".join(ALSO) + " | x | me | open |\n"
    good = f"{FIRST_PUSH}\n| A-1 | T-900 | x | me | open |\n{extra}"
    without_noted = good.replace(", ".join(ALSO), ", ".join(task for task in ALSO if task != "T-082"))
    cases = [
        ("a complete checklist passes", good, None),
        ("a missing task is caught", good.replace("T-900", "T-902"), "T-900: has an open manual check"),
        ("a missing noted task is caught", without_noted, "T-082: has an open manual check"),
        ("a missing owner is caught", good.replace("| me | open |\n| A-2", "|  | open |\n| A-2"), "A-1: no owner"),
        ("a missing result is caught", good.replace("| me | open |\n| A-2", "| me |  |\n| A-2"), "A-1: no result"),
        ("a missing column is caught", good.replace("| T-900 | x |", "| T-900 |"), "A-1: 4 columns"),
        ("a repeated ID is caught", good.replace("A-2", "A-1"), "A-1: listed twice"),
        ("a missing first-push item is caught", good.replace(FIRST_PUSH, ""), "is missing"),
    ]
    failures = 0
    for label, checklist, expected in cases:
        found = problems(tasks, checklist)[0]
        ok = not found if expected is None else any(expected in text for text in found)
        failures += not ok
        print(("ok    " if ok else "FAIL  ") + label + ("" if ok else f": {found}"))
    return 1 if failures else 0


def main():
    if sys.argv[1:] == ["--self-test"]:
        return self_test()
    found, rows, wanted = problems(read("docs/03-tasks.md"), read("docs/release-checklist.md"))
    for text in found:
        print(f"check-release-checklist: {text}", file=sys.stderr)
    if found:
        return 1
    print(f"check-release-checklist: ok ({rows} rows, {wanted} tasks with manual checks covered)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
