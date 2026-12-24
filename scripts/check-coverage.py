#!/usr/bin/python3
"""Fails if the tests of `core` run too few of its lines. The limits are from PLAN.md, under "Tests".

Usage: check-coverage.py REPORT, the file that `swift test --show-codecov-path` names.
"""
import json
import sys
from pathlib import Path

SOURCES = Path(__file__).resolve().parent.parent / "core" / "Sources" / "SkyedCore"
FILES = SOURCES / "Files"  # Loading and saving.


def main():
    if len(sys.argv) != 2:
        sys.exit("Usage: check-coverage.py REPORT")
    parts = {"Files/": [100, 0, 0], "rest of core": [90, 0, 0]}  # Limit in %, lines, covered lines.
    for file in json.loads(Path(sys.argv[1]).read_text())["data"][0]["files"]:
        path = Path(file["filename"])
        if SOURCES not in path.parents:
            continue
        part = parts["Files/" if FILES in path.parents else "rest of core"]
        part[1] += file["summary"]["lines"]["count"]
        part[2] += file["summary"]["lines"]["covered"]

    failed = False
    for name, (limit, lines, covered) in parts.items():
        print(f"Coverage of {name}: {covered} of {lines} lines, needs {limit}%")
        if covered * 100 < lines * limit or (name == "Files/" and lines == 0):
            print(f"Too few lines of {name} are tested.", file=sys.stderr)
            failed = True
    sys.exit(failed)


if __name__ == "__main__":
    main()
