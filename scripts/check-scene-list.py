#!/usr/bin/env python3
"""Fail when a scene is never rendered, or when SceneSurfaces.swift names a scene twice.

Every `SnapshotScene` case (macos/Sources/Tiny/Snapshot.swift) must appear in scripts/scenes.sh, bare or with its suffixes (`-light`,
`-glass`, `-min`, `-long`, `-1024`): only the scenes listed there are rendered by `test-native.sh`, checked for overflow and cut text,
and uploaded as CI's `scenes` artifact. And each scene name appears once in `SceneSurfaces.swift`'s table: a second row silently
replaces the first in `SceneSurface.byScene`.
Why: 13 scenes were declared and never rendered, so a broken one stayed green and its picture was never seen (2026-12-21).

--self-test runs the check on a small fixture: a listed scene passes, an unlisted one and a doubled surface name fail.
"""
import os
import re
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SUFFIXES = ("-long", "-min", "-light", "-glass")


def scene_cases(snapshot_swift):
    """The raw values of `enum SnapshotScene`: `case name = "raw"`, or the case name itself."""
    start = snapshot_swift.index("enum SnapshotScene")
    open_at = snapshot_swift.index("{", start)
    depth, end = 0, open_at
    for end in range(open_at, len(snapshot_swift)):
        depth += {"{": 1, "}": -1}.get(snapshot_swift[end], 0)
        if depth == 0:
            break
    body = re.sub(r"//[^\n]*", "", snapshot_swift[open_at:end])
    raws = []
    for case in re.split(r"\bcase\b", body)[1:]:
        case = re.split(r"\n\s*(?:var|func|static|init|private|@)\b|[{}]", case)[0]
        for item in case.split(","):
            item = item.strip()
            if not item:
                continue
            named = re.match(r'(\w+)\s*=\s*"([^"]+)"', item)
            raws.append(named.group(2) if named else re.match(r"(\w+)", item).group(1))
    return raws


def base(name, cases):
    """The scene a listed name renders, as `parseScene` reads its suffixes."""
    for _ in range(5):
        if name.endswith("-1024") and name not in cases:
            name = name[:-5]
            continue
        for suffix in SUFFIXES:
            if name.endswith(suffix):
                name = name[: -len(suffix)]
                break
    return name


def listed_scenes(scenes_sh):
    out = subprocess.run(["bash", "-c", 'source "$1"; printf "%s\\n" "${ALL_SCENES[@]}"', "_", scenes_sh],
                         check=True, capture_output=True, text=True).stdout
    return out.split()


def surface_names(surfaces_swift):
    """Each scene name in the table's rows, in order, repeats kept."""
    table = surfaces_swift[surfaces_swift.index("static let byScene"):]
    table = table[: table.index("private static func table")]
    return re.findall(r'"([a-z0-9][a-z0-9-]*)"', re.sub(r'\.(?:view|specimen)\(\[?[^)]*\)', "", table))


def check(snapshot_swift, scenes_sh, surfaces_swift):
    failures = []
    cases = scene_cases(snapshot_swift)
    rendered = {base(name, set(cases)) for name in listed_scenes(scenes_sh)}
    for scene in cases:
        if scene not in rendered:
            failures.append(f"FAIL: {scene} is a SnapshotScene that scripts/scenes.sh never renders; list it in its screen's group")
    seen = set()
    for scene in surface_names(surfaces_swift):
        if scene in seen:
            failures.append(f"FAIL: {scene} is named twice in SceneSurfaces.swift; the second row replaces the first")
        seen.add(scene)
    return failures


def run(root):
    with open(os.path.join(root, "macos/Sources/Tiny/Snapshot.swift"), encoding="utf-8") as handle:
        snapshot = handle.read()
    with open(os.path.join(root, "macos/Sources/Tiny/SceneSurfaces.swift"), encoding="utf-8") as handle:
        surfaces = handle.read()
    return check(snapshot, os.path.join(root, "scripts/scenes.sh"), surfaces)


def self_test():
    snapshot = ('enum SnapshotScene: String, CaseIterable {\n    // Board\n    case board, boardReview = "board-review",\n'
                '         boardKept = "board-kept"\n    case lonely = "lonely"\n}\n')
    surfaces = ('static let byScene: [String: SceneSurface] = table([\n    (.view("BoardView"), ["board", "board-review"]),\n'
                '    (.view("Popover"), ["board-review", "board-kept", "lonely"]),\n])\nprivate static func table(\n')
    with tempfile.TemporaryDirectory() as folder:
        scenes_sh = os.path.join(folder, "scenes.sh")
        with open(scenes_sh, "w", encoding="utf-8") as handle:
            handle.write("ALL_SCENES=(board board-review-light board-kept-glass-1024)\n")
        failures = check(snapshot, scenes_sh, surfaces)
    expected = [
        "FAIL: lonely is a SnapshotScene that scripts/scenes.sh never renders; list it in its screen's group",
        "FAIL: board-review is named twice in SceneSurfaces.swift; the second row replaces the first",
    ]
    if failures != expected:
        print("FAIL: check-scene-list self-test", failures, file=sys.stderr)
        return 1
    print("PASS: check-scene-list self-test (an unlisted scene and a doubled surface name fail; suffixed names count)")
    return 0


def main():
    if sys.argv[1:] == ["--self-test"]:
        return self_test()
    failures = run(ROOT)
    for failure in failures:
        print(failure, file=sys.stderr)
    if failures:
        return 1
    print("PASS: every SnapshotScene renders from scripts/scenes.sh, and SceneSurfaces.swift names each scene once")
    return 0


if __name__ == "__main__":
    sys.exit(main())
