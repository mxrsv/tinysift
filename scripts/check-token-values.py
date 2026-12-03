#!/usr/bin/env python3
"""WL-U05: a colour, a radius and an opacity in screen code come from a token; a typed value is allowed only under its ceiling.

Counts in macos/Sources/Tiny (token files, snapshot and fixture files excluded) four kinds of typed value, colour literals, bare
system colours, numeric corner radii and numeric opacities, and the uses of an older token that did several jobs without its job
named. Each ceiling in scripts/token-ceilings.txt only goes down: lower it when
a typed value becomes a token, never raise it for a new one. A file matching a `clean` line of that file must hold none at all.
"""
import fnmatch
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
TOKEN_FILES = {"Theme.swift", "Palette.swift", "TypeScale.swift"}
SYSTEM = "white|black|red|blue|green|orange|yellow|purple|pink|gray|teal|cyan|mint|indigo|brown|primary|secondary|tertiary|quaternary"
STYLED = "foregroundStyle|foregroundColor|fill|stroke|strokeBorder|background|tint"
OPACITY_CALL = re.compile(r"(?:\.opacity|withAlphaComponent)\(([^()]*)\)")
FRACTION = re.compile(r"(?<![\w.])0?\.\d+")
KINDS = {
    "colour-literal": re.compile(
        r"\bColor\((?:red:|white:|hue:|hex:|\.sRGB|\.displayP3)|\bNSColor\((?:red:|white:|hue:|hex:|srgbRed:|calibrated\w+:|device\w+:|displayP3Red:)"
        r"|#colorLiteral"
    ),
    "system-colour": re.compile(
        rf"\bColor\.(?:{SYSTEM})\b|\bNSColor\.(?:system\w+|white|black)\b|\.(?:{STYLED})\(\.(?:{SYSTEM})\b|color: \.(?:{SYSTEM})\b"
    ),
    "numeric-radius": re.compile(r"\bcornerRadius(?:: ?|\()\d"),
    # An older token that did several jobs, used without naming the job (`Theme.Soft.hover`, `Theme.Selection.pickRow`).
    "unsplit-token": re.compile(r"\bTheme\.(?:soft|selection|track)\b"),
}
FIX = "name a token in Palette.swift or Theme.swift (see DESIGN.md)"


def counts(line):
    found = {kind: len(pattern.findall(line)) for kind, pattern in KINDS.items()}
    found["numeric-opacity"] = sum(len(FRACTION.findall(call)) for call in OPACITY_CALL.findall(line))
    return found


ceilings, clean = {}, []
for entry in (ROOT / "scripts/token-ceilings.txt").read_text().split("\n"):
    words = entry.split("#")[0].split()
    if len(words) == 2 and words[0] == "clean":
        clean.append(words[1])
    elif len(words) == 2:
        ceilings[words[0]] = int(words[1])

totals = dict.fromkeys(ceilings, 0)
failures = []
for path in sorted((ROOT / "macos/Sources/Tiny").glob("*.swift")):
    if path.name in TOKEN_FILES or "Snapshot" in path.name or "Fixture" in path.name:
        continue
    must_be_clean = any(fnmatch.fnmatch(path.name, pattern) for pattern in clean)
    for number, line in enumerate(path.read_text().splitlines(), 1):
        for kind, count in counts(line).items():
            totals[kind] += count
            if count and must_be_clean:
                failures.append(f"{path.name}:{number}: {kind} in a file that must hold none")

for kind, ceiling in ceilings.items():
    if totals[kind] > ceiling:
        failures.append(f"{totals[kind]} {kind} values, ceiling {ceiling}")
if failures:
    sys.exit("\n".join(failures) + f"\nFAIL: a value is typed in place; {FIX}")
lower = [f"{kind} to {totals[kind]}" for kind, ceiling in ceilings.items() if totals[kind] < ceiling]
print("PASS: typed values under their ceilings: " + ", ".join(f"{totals[kind]} {kind}" for kind in ceilings)
      + ("; lower " + ", ".join(lower) if lower else ""))
