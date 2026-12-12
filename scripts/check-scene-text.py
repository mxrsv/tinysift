#!/usr/bin/env python3
"""A scene's picture shows "…" only where the app wrote it or where a text is marked `mayCutOff()`.

After the scene renders, `Tiny --read-scene-text <folder>` reads every picture back with text recognition and prints, per scene, one
`Ellipsis:` line per line of text with "…" in it, `marked` when a text marked `mayCutOff()` covers it
(macos/Sources/Tiny/CutText.swift). This reads that output and fails on an unmarked line, unless the "…" is the app's own copy: the
words before it end the way a string in macos/Sources/Tiny does before its own "…" (`Scanning…`, `Quit \\(name) and Clean…`).
A line of dots alone is an icon (the More button) and is skipped.
Why: a label too long for its place drew "Smart Cl…" in scenes that rendered green; nothing looked at the text itself.

Cuts that were there on 2026-12-12 are a debt: scripts/scene-cut-text.txt lists how many each scene may still show. A scene over
its number fails; one under it passes and is told to lower the number. The file only shrinks: a new line is never the answer to a
new cut. A number, not the text, because the same picture is read slightly differently from one macOS to the next.

What it cannot see: text clipped with no "…", and text the recognition misreads. It reads pictures, so a reported line is quoted as
read, not as written.

usage: check-scene-text.py <output of --read-scene-text> [--write-debt] | --self-test
--write-debt rewrites scripts/scene-cut-text.txt from that output, for the maintainer when debts are paid off.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCES = ROOT / "macos/Sources/Tiny"
DEBT = ROOT / "scripts/scene-cut-text.txt"
DEBT_HEADER = """# Cut-off text each scene still showed on 2026-12-12, read by scripts/check-scene-text.py: `<scene> <count>`.
# A scene not listed shows none. A count only goes down, and no scene is added: a new cut is fixed, or the text is marked
# `mayCutOff()` when its length is not the app's to choose.
"""
ELLIPSIS = re.compile(r"…|\.{2,}")
LITERAL = re.compile(r'"((?:\\.|[^"\\\n])*)"')
INTERPOLATION = re.compile(r"\\\((?:[^()]|\([^()]*\))*\)")
LINE = re.compile(r"^Ellipsis: (marked|unmarked) \[[^\]]*\] (.*)$", re.MULTILINE)
FIX = ("make the text fit (shorter copy, a wider place, `ViewThatFits`), or, for a name, a path or a list whose length the app does "
       "not choose, mark it `.mayCutOff()`")


def plain(text):
    """Letters and digits only, lower case: what survives reading a picture (`–` read as `-`, `·` as `•`, a missed space)."""
    return re.sub(r"[^a-z0-9]", "", text.lower())


def copy_endings(sources):
    """A pattern for what each of the app's own strings says before its "…": its fixed words, with any inserted value as a gap.

    A string with fewer than three fixed letters before the "…" (`"\\(name)…"`) explains nothing and gives no pattern."""
    endings = set()
    for source in sources:
        for literal in LITERAL.findall(source):
            for match in ELLIPSIS.finditer(literal):
                fixed = [plain(part) for part in INTERPOLATION.split(literal[:match.start()])]
                if sum(map(len, fixed)) >= 3:
                    endings.add(".+".join(re.escape(part) for part in fixed) + "$")
    return {re.compile(ending) for ending in endings}


def cut_texts(report, endings):
    """The unmarked lines of one scene's render output that hold a "…" the app's copy does not explain."""
    found = []
    for state, text in LINE.findall(report):
        if state == "marked" or not plain(text):
            continue
        for match in ELLIPSIS.finditer(text):
            before = plain(text[:match.start()])
            if not before and match.start() == 0:
                continue  # dots that open a line: an icon read beside a label
            if not any(ending.search(before) for ending in endings):
                found.append(text)
                break
    return found


def judge(found, debt, scenes):
    """(failures, notes) from each rendered scene's cut texts, the debt (scene to the count it may still show) and every scene's name."""
    failures, notes = [], []
    for scene, texts in sorted(found.items()):
        owed = debt.get(scene, 0)
        if len(texts) > owed:
            allowed = f"its debt allows {owed}" if owed else "it has no debt"
            failures.append(f"{scene} cuts {len(texts)} text(s) off and {allowed}: " + " | ".join(texts))
        elif len(texts) < owed:
            notes.append(f"{scene} shows {len(texts)} cut text(s); lower its line in scripts/scene-cut-text.txt from {owed}"
                         + ("" if texts else " (remove it)"))
    for scene in sorted(set(debt) - set(scenes)):
        failures.append(f"scripts/scene-cut-text.txt lists {scene}, which scripts/scenes.sh does not; remove its line")
    return failures, notes


def self_test():
    def expect(name, got, wanted):
        if got != wanted:
            sys.exit(f"FAIL: self-test `{name}`\n wanted {wanted!r}\n    got {got!r}")

    endings = copy_endings(['Text("Scanning…")\nlet a = "Quit \\(name) and Clean…"\nlet b = "\\(name)…"\nlet c = "no dots"'])
    expect("endings", {ending.pattern for ending in endings}, {"scanning$", "quit.+andclean$"})

    def lines(*rows):
        return "".join(f"Ellipsis: {state} [1,2 3x4] {text}\n" for state, text in rows) + "Text lines read: 9; texts marked mayCutOff: 0\n"

    expect("a cut label fails", cut_texts(lines(("unmarked", "Smart Cl... 1,28 TB+")), endings), ["Smart Cl... 1,28 TB+"])
    expect("a marked text passes", cut_texts(lines(("marked", "Most: Visual Studio Code - Insi...")), endings), [])
    expect("the app's copy passes", cut_texts(lines(("unmarked", "Scanning...")), endings), [])
    expect("copy read with another line passes", cut_texts(lines(("unmarked", "Smart Clean Scanning...")), endings), [])
    expect("copy after an inserted value passes", cut_texts(lines(("unmarked", "Quit Chrome and Clean…")), endings), [])
    more = copy_endings(['"Quit \\(name)…"'])
    expect("copy that ends in an inserted value passes", cut_texts(lines(("unmarked", "Quit Chrome...")), more), [])
    expect("other words before the dots still fail", cut_texts(lines(("unmarked", "Visual St...")), more), ["Visual St..."])
    expect("a value alone before the dots fails", cut_texts(lines(("unmarked", "Google C...")), endings), ["Google C..."])
    expect("an icon passes", cut_texts(lines(("unmarked", "...")), endings), [])
    expect("an icon before a label passes", cut_texts(lines(("unmarked", "... More")), endings), [])
    expect("a cut in the middle fails", cut_texts(lines(("unmarked", "agent/fix-...-progress")), endings), ["agent/fix-...-progress"])
    expect("a cut with no debt fails", len(judge({"a": ["x..."]}, {}, {"a"})[0]), 1)
    expect("a cut inside the debt passes", judge({"a": ["x..."]}, {"a": 1}, {"a"}), ([], []))
    expect("a cut over the debt fails", len(judge({"a": ["x...", "y..."]}, {"a": 1}, {"a"})[0]), 1)
    expect("a paid debt is a note", [len(part) for part in judge({"a": []}, {"a": 1}, {"a"})], [0, 1])
    expect("a debt for a scene that is gone fails", len(judge({"a": []}, {"b": 1}, {"a"})[0]), 1)
    expect("a scene that did not render keeps its debt", judge({"a": []}, {"b": 1}, {"a", "b"}), ([], []))
    expect("copy then a cut fails", cut_texts(lines(("unmarked", "Scanning... Visual St...")), endings), ["Scanning... Visual St..."])


def main():
    arguments = sys.argv[1:]
    if arguments == ["--self-test"]:
        self_test()
        print("PASS: check-scene-text self-test")
        return
    write = "--write-debt" in arguments
    files = [argument for argument in arguments if argument != "--write-debt"]
    if len(files) != 1:
        sys.exit(f"usage: {sys.argv[0]} <output of --read-scene-text> [--write-debt] | --self-test")
    blocks = re.split(r"^Scene: ", pathlib.Path(files[0]).read_text(), flags=re.MULTILINE)[1:]
    if not blocks:
        sys.exit(f"FAIL: {files[0]} names no scene; `Tiny --read-scene-text <folder>` writes it after the renders")
    sources = [path.read_text() for path in sorted(SOURCES.glob("*.swift"))
               if "Snapshot" not in path.name and "Fixture" not in path.name]
    endings = copy_endings(sources)
    found, unread = {}, []
    for block in blocks:
        scene, _, report = block.partition("\n")
        if "Text lines read:" in report:
            found[scene.strip()] = cut_texts(report, endings)
        else:
            unread.append(scene.strip())
    if write:
        rows = [f"{scene} {len(texts)}" for scene, texts in sorted(found.items()) if texts]
        DEBT.write_text(DEBT_HEADER + "\n".join(rows) + "\n")
        print(f"wrote {len(rows)} scenes, {sum(len(texts) for texts in found.values())} cut texts, to {DEBT.relative_to(ROOT)}")
        return
    debt = {}
    for line in DEBT.read_text().split("\n"):
        words = line.partition("#")[0].split()
        if len(words) == 2 and words[1].isdigit():
            debt[words[0]] = int(words[1])
        elif words:
            sys.exit(f"FAIL: {DEBT.relative_to(ROOT)}: `{line}` is not `<scene> <count>`")
    scenes = set(re.findall(r"[a-z0-9][a-z0-9-]*", re.sub(r"#.*", "", (ROOT / "scripts/scenes.sh").read_text())))
    failures, notes = judge(found, debt, scenes)
    failures += [f"{scene}: its picture was not read (no `Picture:` line in its render output, or no picture)" for scene in unread]
    for note in notes:
        print(f"NOTE: {note}")
    for failure in failures:
        print(f"FAIL: {failure}", file=sys.stderr)
    if failures:
        sys.exit(f"Fix: {FIX}")
    print(f"PASS: {len(found)} scenes show no cut-off text beyond `mayCutOff()`, the app's own copy and the {sum(debt.values())} "
          f"cuts {len(debt)} scenes still owe")


if __name__ == "__main__":
    main()
