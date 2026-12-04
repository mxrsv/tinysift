#!/usr/bin/env python3
"""A list of rows scrolls through LookTable's shared scroll, never a ScrollView of its own.

Counts `ScrollView(` in macos/Sources/Tiny (snapshot and fixture files excluded) per file against scripts/scroll-view-sites.txt.
A file not listed must hold none; a listed file at most its count, which only goes down. Why: each new table wrote its own ScrollView,
so the fixes the shared one carries (lazy rows, Up and Down scrolling the row into view, its layout priority) were lost each time.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SITE = re.compile(r"\bScrollView\s*\(")
FIX = ("a list of rows uses `LookTable(scrolls: true)` or `.lookTableScroll(on:target:)` (LookTable.swift); a page that scrolls as a "
       "whole gets a line in scripts/scroll-view-sites.txt with the owner's yes")

allowed = {}
for entry in (ROOT / "scripts/scroll-view-sites.txt").read_text().split("\n"):
    words = entry.split("#")[0].split()
    if len(words) == 2:
        allowed[words[0]] = int(words[1])

found = {}
for path in sorted((ROOT / "macos/Sources/Tiny").glob("*.swift")):
    if "Snapshot" in path.name or "Fixture" in path.name:
        continue
    count = len(SITE.findall(path.read_text()))
    if count:
        found[path.name] = count

failures = [f"{name}: {count} ScrollView, allowed {allowed.get(name, 0)}" for name, count in found.items() if count > allowed.get(name, 0)]
stale = [name for name in allowed if name not in found or found[name] < allowed[name]]
if failures:
    sys.exit("\n".join(failures) + f"\nFAIL: a ScrollView of its own; {FIX}")
print(f"PASS: {sum(found.values())} ScrollView sites, each allowed"
      + (f"; lower or remove in scroll-view-sites.txt: {', '.join(stale)}" if stale else ""))
