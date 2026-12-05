#!/usr/bin/env python3
"""Fail when a scene names an app view nothing in the app reaches (spec 2026-12-05-snapshot-scenes-follow-app, R3).

`SceneSurfaces.swift` says what each `--snapshot` scene draws. Pages, popover tabs and Settings sections are checked against the
app's own routing tables (`SceneSurfaceTests`); this checks the `.view("Type")` and `.specimen(["Type", ...])` names: each must be a
type declared in macos/Sources/Tiny and referenced from code reachable from `Main`, `TinyApp`, `TinyAppDelegate` or a top-level
declaration, with `TINY_SNAPSHOTS`, `TINY_SMOKE_HOOKS` and `TINY_LOGIC_CHECKS` code, comments and string literals left out. The
graph is by type name, so a type kept alive only by another dead type's name still counts; the build is the final word on deletes.
Why: scenes of retired screens kept rendering green and were read as the app.

--self-test runs the check on a two-type fixture: the reached view passes, the one nothing calls fails, naming its scene.
"""
import os
import re
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCES = os.path.join(ROOT, "macos", "Sources", "Tiny")
SURFACES = "SceneSurfaces.swift"
SKIPPED_FLAGS = ("TINY_SNAPSHOTS", "TINY_SMOKE_HOOKS", "TINY_LOGIC_CHECKS")
ROOTS = ("Main", "TinyApp", "TinyAppDelegate", "EnvironmentValues")
DECLARATION = re.compile(
    r"^\s*(?:@\w+(?:\([^)]*\))?\s+)*(?:(?:public|private|fileprivate|internal|final|indirect|nonisolated)\s+)*"
    r"(struct|class|enum|actor|protocol|extension|typealias|func|let|var)\s+([A-Za-z_][\w.]*)", re.M)


def without_flagged_code(text):
    """Drops `#if` blocks on a snapshot, smoke-hook or logic-check flag (their `#else` stays)."""
    kept, skipping = [], []
    for line in text.split("\n"):
        stripped = line.strip()
        if stripped.startswith("#if"):
            flagged = any(flag in stripped for flag in SKIPPED_FLAGS) and "!" not in stripped
            skipping.append(flagged or (bool(skipping) and skipping[-1]))
        elif stripped.startswith(("#else", "#elseif")):
            if skipping:
                skipping[-1] = len(skipping) > 1 and skipping[-2]
        elif stripped.startswith("#endif"):
            if skipping:
                skipping.pop()
        elif not (skipping and skipping[-1]):
            kept.append(line)
    return "\n".join(kept)


def without_comments_and_strings(text):
    text = re.sub(r"//[^\n]*", "", text)
    return re.sub(r'"(?:\\.|[^"\\\n])*"', '""', text)


def graph(source_dir):
    """Each top-level declaration's name, and the capitalised names its block mentions."""
    nodes = {}
    for name in sorted(os.listdir(source_dir)):
        if not name.endswith(".swift") or name == SURFACES:
            continue
        with open(os.path.join(source_dir, name), encoding="utf-8") as handle:
            text = without_comments_and_strings(without_flagged_code(handle.read()))
        blocks, start, depth = [], 0, 0
        for index, char in enumerate(text):
            if char == "{":
                depth += 1
            elif char == "}":
                depth -= 1
                if depth == 0:
                    blocks.append(text[start:index + 1])
                    start = index + 1
        blocks.append(text[start:])
        for block in blocks:
            match = DECLARATION.search(block)
            if not match:
                continue
            kind, declared = match.groups()
            declared = declared.split(".")[0]
            if kind in ("func", "let", "var"):
                declared = "__top__" + name
            nodes.setdefault(declared, set()).update(re.findall(r"\b[A-Z]\w*\b", block))
    return nodes


def reached(nodes):
    stack = [name for name in nodes if name in ROOTS or name.startswith("__top__")]
    seen = set()
    while stack:
        name = stack.pop()
        if name in seen:
            continue
        seen.add(name)
        stack.extend(token for token in nodes.get(name, ()) if token in nodes and token not in seen)
    return seen


def declared_views(surfaces_path):
    """(scene, type) for every `.view` and `.specimen` row of `SceneSurface.byScene`."""
    with open(surfaces_path, encoding="utf-8") as handle:
        text = handle.read()
    table = text[text.index("static let byScene"):]
    pairs = []
    for match in re.finditer(r"\(\.(view|specimen)\((\[[^\]]*\]|\"[^\"]*\")\),\s*\[([^\]]*)\]\)", table):
        types = re.findall(r'"([^"]+)"', match.group(2))
        for scene in re.findall(r'"([^"]+)"', match.group(3)):
            pairs.extend((scene, view) for view in types)
    return pairs


def check(source_dir):
    nodes = graph(source_dir)
    live = reached(nodes)
    pairs = declared_views(os.path.join(source_dir, SURFACES))
    failures = []
    for scene, view in pairs:
        if view not in nodes:
            failures.append(f"{scene} names {view}, which no app source declares")
        elif view not in live:
            failures.append(f"{scene} draws {view}, which nothing in the app reaches outside snapshot code")
    return pairs, failures


def self_test():
    with tempfile.TemporaryDirectory() as directory:
        files = {
            "TinyApp.swift": "struct Main {\n    let page = ReachedView()\n}\n",
            "ReachedView.swift": "struct ReachedView: View {\n    var body: some View { Text(\"\") }\n}\n",
            "OrphanView.swift": "struct OrphanView: View {\n    var body: some View { Text(\"\") }\n}\n",
            "OrphanScene.swift": "#if TINY_SNAPSHOTS\nextension Main {\n    static let scene = OrphanView()\n}\n#endif\n",
            SURFACES: "static let byScene = table([\n"
                      "        (.view(\"ReachedView\"), [\"reached\"]),\n"
                      "        (.specimen([\"ReachedView\", \"OrphanView\"]), [\"orphan-block\"]),\n"
                      "    ])\n",
        }
        for name, text in files.items():
            with open(os.path.join(directory, name), "w", encoding="utf-8") as handle:
                handle.write(text)
        _, failures = check(directory)
    expected = ["orphan-block draws OrphanView, which nothing in the app reaches outside snapshot code"]
    if failures != expected:
        sys.exit(f"FAIL: check-scene-views self-test expected {expected}, got {failures}")
    print("PASS: check-scene-views self-test (a view only a scene draws fails, naming the scene)")


def main():
    if sys.argv[1:] == ["--self-test"]:
        self_test()
        return
    pairs, failures = check(sys.argv[1] if len(sys.argv) > 1 else SOURCES)
    for failure in failures:
        print(f"FAIL: {failure}", file=sys.stderr)
    if failures:
        sys.exit(1)
    scenes = len({scene for scene, _ in pairs})
    views = len({view for _, view in pairs})
    print(f"PASS: {scenes} view and specimen scenes name {views} app view types, each reached outside snapshot code")


if __name__ == "__main__":
    main()
