#!/usr/bin/env python3
"""Every list of rows scrolls through LookTable's shared scroll, and each one has a scene that shows it scrolling.

Three checks over macos/Sources/Tiny, each a way a table stopped scrolling unseen:
1. `ScrollView(` per file (snapshot and fixture files excluded) against the counts in scripts/scroll-view-sites.txt: a file not
   listed holds none, a listed file at most its count, which only goes down. Why: each new table wrote its own ScrollView and lost
   the shared one's fixes (lazy rows, Up and Down scrolling the row into view, its layout priority).
2. Every `LookTable(` call says `scrolls: true` or `scrolls: false` as a literal; `false` only at a file listed in
   scroll-view-sites.txt as `no-scroll <file> <count>  # reason`. Why: `scrolls` defaulted to false, so Overview's table never
   scrolled while every fix landed behind `true` (2026-12-06).
3. Every app file that draws a table (`LookTable(` or `.lookTableScroll(`) names a scene in scripts/table-scenes.txt, and that scene
   is one scripts/scenes.sh renders; a floor under 60 rows gives its reason. The scene render in test-native.sh then fails a listed
   scene whose longest scrolling list has fewer rows than its floor or fits its card. Why: the 16-row scenes fit their cards, so a
   table that could not scroll still rendered green.

`--self-test` runs the checks on small made-up sources first.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SCROLL_VIEW = re.compile(r"\bScrollView\s*\(")
TABLE_CALL = re.compile(r"\bLookTable\s*\(")
TABLE_SCROLL = re.compile(r"\.lookTableScroll\s*\(")
SCROLLS_ARG = re.compile(r"\bscrolls\s*:\s*([^,)\s]+)")
COMMENT = re.compile(r"(?<![:\"])//.*$", re.MULTILINE)
SCENE_ARRAY = re.compile(r"\b[A-Z_]+_SCENES=\(([^)]*)\)")
FIX_SCROLL_VIEW = ("a list of rows uses `LookTable(scrolls: true)` or `.lookTableScroll(rows:target:)` (LookTable.swift); a page "
                   "that scrolls as a whole gets a line in scripts/scroll-view-sites.txt with the owner's yes")
FIX_NO_SCROLL = ("a table scrolls (`scrolls: true`); one that must not gets `no-scroll <file> <count>  # reason` in "
                 "scripts/scroll-view-sites.txt with the owner's yes")
ROWS = 60
FIX_SCENE = (f"name a scene that draws this table with {ROWS} rows or more in scripts/table-scenes.txt "
             "(`<file> <scene>  # what it shows`), adding the scene to scripts/scenes.sh if none does")


def entries(text):
    """(words, reason) for each non-comment line of a list file."""
    for line in text.split("\n"):
        body, _, reason = line.partition("#")
        if body.split():
            yield body.split(), reason.strip()


def table_calls(source):
    """The argument text of each `LookTable(` call, comments stripped."""
    source = COMMENT.sub("", source)
    for match in TABLE_CALL.finditer(source):
        depth, end = 0, match.end() - 1
        for end in range(match.end() - 1, len(source)):
            depth += {"(": 1, ")": -1}.get(source[end], 0)
            if depth == 0:
                break
        yield source[match.end():end]


def check(sources, sites_text, tables_text, scenes_text):
    """`sources` maps a file name to its text. Returns (failures, notes)."""
    failures, notes = [], []
    allowed, no_scroll = {}, {}
    for words, reason in entries(sites_text):
        if len(words) == 2:
            allowed[words[0]] = int(words[1])
        elif len(words) == 3 and words[0] == "no-scroll":
            no_scroll[words[1]] = int(words[2])
            if not reason:
                failures.append(f"scroll-view-sites.txt: no-scroll {words[1]} gives no reason after `#`")
        else:
            failures.append(f"scroll-view-sites.txt: cannot read `{' '.join(words)}`")
    scenes = {word for array in SCENE_ARRAY.findall(scenes_text) for word in array.split() if re.fullmatch(r"[a-z0-9-]+", word)}
    table_scenes = {}
    for words, reason in entries(tables_text):
        if len(words) not in (2, 3) or (len(words) == 3 and not words[2].isdigit()):
            failures.append(f"table-scenes.txt: cannot read `{' '.join(words)}`")
            continue
        if len(words) == 3 and int(words[2]) < ROWS and not reason:
            failures.append(f"table-scenes.txt: {words[0]} sets {words[2]} rows, under {ROWS}, with no reason after `#`")
        table_scenes.setdefault(words[0], []).append(words[1])

    found, falses, sites = {}, {}, set()
    for name, text in sorted(sources.items()):
        fixture = "Snapshot" in name or "Fixture" in name
        if not fixture and (count := len(SCROLL_VIEW.findall(text))):
            found[name] = count
        calls = list(table_calls(text))
        for args in calls:
            value = SCROLLS_ARG.search(args)
            if not value:
                failures.append(f"{name}: a LookTable call without `scrolls:`; {FIX_NO_SCROLL}")
            elif value.group(1) not in ("true", "false"):
                failures.append(f"{name}: `scrolls: {value.group(1)}` is not a literal; write `true`, or `false` with a listed reason")
            elif value.group(1) == "false":
                falses[name] = falses.get(name, 0) + 1
        if not fixture and name != "LookTable.swift" and (calls or TABLE_SCROLL.search(COMMENT.sub("", text))):
            sites.add(name)

    failures += [f"{name}: {count} ScrollView, allowed {allowed.get(name, 0)}; {FIX_SCROLL_VIEW}"
                 for name, count in found.items() if count > allowed.get(name, 0)]
    failures += [f"{name}: {count} `scrolls: false`, allowed {no_scroll.get(name, 0)}; {FIX_NO_SCROLL}"
                 for name, count in falses.items() if count > no_scroll.get(name, 0)]
    failures += [f"{name} draws a table but names no scene; {FIX_SCENE}" for name in sorted(sites - table_scenes.keys())]
    failures += [f"table-scenes.txt: {name} draws no table any more; remove its line" for name in sorted(table_scenes.keys() - sites)]
    failures += [f"table-scenes.txt: {name} names {scene}, which scripts/scenes.sh does not render"
                 for name, listed in sorted(table_scenes.items()) for scene in listed if scene not in scenes]
    stale = [name for name in allowed if found.get(name, 0) < allowed[name]]
    stale += [f"no-scroll {name}" for name in no_scroll if falses.get(name, 0) < no_scroll[name]]
    if stale:
        notes.append(f"lower or remove in scroll-view-sites.txt: {', '.join(stale)}")
    notes.insert(0, f"{sum(found.values())} ScrollView sites, each allowed; {len(sites)} table sites, each with a listed scene; "
                    f"{sum(falses.values())} `scrolls: false`")
    return failures, notes


def self_test():
    scenes = "CPU_SCENES=(cpu cpu-crowded)\nALL_SCENES=(\"${CPU_SCENES[@]}\")\n"
    page = 'struct P { var body: some View { LookTable(title: "x", rows: r, scrolls: true, pick: { _ in }) {} } }'
    cases = [
        ("passes a scrolling table with a scene", {"P.swift": page}, "", "P.swift cpu", 0),
        ("fails a call without scrolls", {"P.swift": page.replace("scrolls: true, ", "")}, "", "P.swift cpu", 1),
        ("fails a scrolls that is not a literal", {"P.swift": page.replace("true", "long")}, "", "P.swift cpu", 1),
        ("fails an unlisted false", {"P.swift": page.replace("true", "false")}, "", "P.swift cpu", 1),
        ("passes a listed false", {"P.swift": page.replace("true", "false")}, "no-scroll P.swift 1  # a fixed preview", "P.swift cpu", 0),
        ("fails a listed false with no reason", {"P.swift": page.replace("true", "false")}, "no-scroll P.swift 1", "P.swift cpu", 1),
        ("fails a table with no scene", {"P.swift": page}, "", "", 1),
        ("fails a scene scenes.sh lacks", {"P.swift": page}, "", "P.swift cpu-gone", 1),
        ("passes a lower floor with a reason", {"P.swift": page}, "", "P.swift cpu 20  # the catalog has 24 groups", 0),
        ("fails a lower floor with no reason", {"P.swift": page}, "", "P.swift cpu 20", 1),
        ("fails a scene line for a file with no table", {"P.swift": "struct P {}"}, "", "P.swift cpu", 1),
        ("fails a lookTableScroll site with no scene", {"Q.swift": "VStack { rows }.lookTableScroll(rows: n)"}, "", "", 1),
        ("ignores a call in a comment", {"P.swift": "// LookTable(scrolls: false)\nstruct P {}"}, "", "", 0),
        ("ignores fixture files for sites", {"PSnapshot.swift": page}, "", "", 0),
        ("fails an unlisted ScrollView", {"P.swift": page + " ScrollView(.vertical) {}"}, "", "P.swift cpu", 1),
    ]
    for title, sources, sites, tables, expected in cases:
        failures, _ = check(sources, sites, tables, scenes)
        assert len(failures) == expected, f"self-test {title}: {failures}"
    print(f"PASS: check-scroll-views self-test, {len(cases)} cases")


def main():
    if sys.argv[1:] == ["--self-test"]:
        self_test()
        return
    sources = {path.name: path.read_text() for path in sorted((ROOT / "macos/Sources/Tiny").glob("*.swift"))}
    failures, notes = check(sources, (ROOT / "scripts/scroll-view-sites.txt").read_text(),
                            (ROOT / "scripts/table-scenes.txt").read_text(), (ROOT / "scripts/scenes.sh").read_text())
    if failures:
        sys.exit("\n".join(f"FAIL: {failure}" for failure in failures))
    print("PASS: " + "; ".join(notes))


main()
