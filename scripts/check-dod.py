#!/usr/bin/env python3 -I
"""Coordinator gate helper: verify Definition-of-Done test names for a task range.

Usage: scripts/check-dod.py T-045 T-052   (run from the repository root)

For every task in the range it reports whether the task box is ticked, which
DoD-named tests (`Suite.testName`) are missing from the Swift sources, which are
not recorded in docs/traceability.md, and which DoD checkboxes are still open.
Exits non-zero if any task is unticked or any named test is missing.
"""
import re
import subprocess
import sys


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__)
        return 2
    lo, hi = sys.argv[1], sys.argv[2]
    tasks = open("docs/03-tasks.md", encoding="utf-8").read()
    trace = open("docs/traceability.md", encoding="utf-8").read()
    blocks = re.split(r"^### - \[([ x])\] ", tasks, flags=re.M)
    files = subprocess.run(["git", "ls-files", "*.swift"], capture_output=True, text=True, check=True).stdout.split()
    sources = [open(f, encoding="utf-8").read() for f in files]
    failed = False
    for i in range(1, len(blocks), 2):
        tick, body = blocks[i], blocks[i + 1]
        tid = body[:5]
        if not (lo <= tid <= hi):
            continue
        dod = body.split("Definition of Done", 1)[1] if "Definition of Done" in body else ""
        names = sorted(set(re.findall(r"`(\w+Tests)\.(test\w+)`", dod)))
        missing = [
            f"{suite}.{fn}"
            for suite, fn in names
            if not any(
                re.search(rf"\b(struct|class|final class|enum|extension)\s+{suite}\b", src)
                and re.search(rf"func\s+{fn}\s*\(", src)
                for src in sources
            )
        ]
        not_traced = [f"{suite}.{fn}" for suite, fn in names if fn not in trace]
        open_items = re.findall(r"- \[ \] (.{0,100})", dod)
        if tick != "x" or missing:
            failed = True
        print(
            tid,
            "ticked" if tick == "x" else "NOT-TICKED",
            f"tests={len(names)} missing={missing} not-in-trace={not_traced} open={open_items}",
        )
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
