#!/usr/bin/env python3
"""SS6: spacing in screen code goes through `Theme.Space`; a bare number is allowed only while the count stays under the ceiling.

Counts non-zero literals in `spacing:` and `.padding(` in macos/Sources/Tiny (snapshot and fixture files excluded). The ceiling in
scripts/spacing-ceiling.txt only goes down: lower it when a literal is replaced, never raise it for a new one.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
LITERAL = re.compile(r"(?:spacing: |\.padding\((?:\[[^\]]*\]|\.\w+), |\.padding\()(\d+(?:\.\d+)?)\b")

count = 0
for path in sorted((ROOT / "macos/Sources/Tiny").glob("*.swift")):
    if "Snapshot" in path.name or "Fixture" in path.name:
        continue
    for line in path.read_text().splitlines():
        count += sum(1 for m in LITERAL.finditer(line) if float(m.group(1)) != 0)

ceiling = int((ROOT / "scripts/spacing-ceiling.txt").read_text().strip())
if count > ceiling:
    sys.exit(f"FAIL: {count} spacing literals, ceiling {ceiling}; use Theme.Space.gap / cluster / card (SS2, SS3)")
print(f"PASS: {count} spacing literals under the ceiling {ceiling}" + ("; lower the ceiling" if count < ceiling else ""))
