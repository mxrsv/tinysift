#!/usr/bin/env python3
"""A fix to shipping Rust carries a test that fails on the code before the fix and passes on the code after it.

For a change whose title or commits say `fix`, and that changes Rust code that ships under crates/:
1. Red: the old code is checked out beside the repo with only the change's tests laid over it (test files, and the test items
   inside the files it touched), and the touched crates' tests run there. They must fail. Tests that pass there do not catch the
   bug, so the change is refused. Tests that do not compile against the old code count as red, and the run says so: that shows
   the tests need the fix, not that they catch the bug.
2. Green: the tests that failed in step 1 run on the change itself and must pass. `--red-only` skips this for CI, whose next
   step runs every test.
Why: a test added with a fix was never shown to fail, so a test that passes with or without the fix read as a regression test.

A fix no test can reach says so in its pull request body, or locally in a commit message, on a line of its own:
`Test: none, <reason>`. The check then passes and prints the reason for the reviewer.

usage: check-fix-tests.py [--base REF] [--head REF] [--title TEXT | --title-file FILE] [--body-file FILE] [--red-only] | --self-test
Without a title and --body-file the commits between base and head are read instead. --base defaults to where head left
origin/main. The .githooks/pre-push hook runs it with no arguments; CI passes the pull request's title and body.
"""
import argparse
import importlib.util
import io
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tarfile

# git runs the pre-push hook of a linked worktree with GIT_DIR set. Left in place it reaches the tests this runs, and every
# `git init` and `git commit` they make in a temporary folder lands in this repository instead.
for _name in ("GIT_DIR", "GIT_WORK_TREE", "GIT_INDEX_FILE", "GIT_COMMON_DIR", "GIT_PREFIX", "GIT_OBJECT_DIRECTORY"):
    os.environ.pop(_name, None)

ROOT = pathlib.Path(__file__).resolve().parent.parent
_spec = importlib.util.spec_from_file_location("deletion_calls", ROOT / "scripts/check-deletion-calls.py")
rules = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(rules)

FIX_TITLE = re.compile(r"^fix(?:\([^)]*\))?!?:")
NO_TEST = re.compile(r"^Test: none, *(\S.*)$", re.MULTILINE)
FAILED_TEST = re.compile(r"^test (\S+) \.\.\. FAILED$", re.MULTILINE)
# CI's toolchain action asks cargo for colour, whose codes sit before `error[E0599]:` and hide it from the patterns here.
PLAIN_OUTPUT = {"CARGO_TERM_COLOR": "never"}
COMPILE_ERROR = re.compile(r"^error(?:\[E\d+\])?: ", re.MULTILINE)
HOW = ("add a test that fails without the fix, or, when no test can reach the bug, write `Test: none, <reason>` on its own line "
       "in the pull request body (a commit message when run locally)")


def git(*arguments, cwd=ROOT, binary=False):
    result = subprocess.run(["git", *arguments], cwd=cwd, capture_output=True, text=not binary)
    if result.returncode:
        sys.exit(f"FAIL: git {' '.join(arguments)}: {result.stderr.strip() if not binary else result.stderr.decode().strip()}")
    return result.stdout


def tree_sources(ref):
    """Every Rust file under crates/ at `ref`, path to text."""
    archive = tarfile.open(fileobj=io.BytesIO(git("archive", ref, "crates", binary=True)))
    return {member.name: archive.extractfile(member).read().decode()
            for member in archive.getmembers() if member.isfile() and member.name.endswith(".rs")}


def test_items(source):
    """(start, end) of each test item that starts a line in `source`: a `#[cfg(test)]` module, function, import or `mod x;`."""
    code = rules.code_only(source)
    spans, position = [], 0
    while True:
        match = rules.TEST_ATTRIBUTE.search(code, position)
        if not match:
            return spans
        end = match.end()
        while True:
            more = rules.ATTRIBUTE.match(code, end)
            if not more:
                break
            end = more.end()
        brace, semicolon = code.find("{", end), code.find(";", end)
        if brace != -1 and (semicolon == -1 or brace < semicolon):
            depth = 0
            for end in range(brace, len(code)):
                depth += {"{": 1, "}": -1}.get(code[end], 0)
                if depth == 0:
                    break
            end += 1
        else:
            end = len(code) if semicolon == -1 else semicolon + 1
        if match.start() == 0 or code[match.start() - 1] == "\n":
            spans.append((match.start(), end))
        position = end


def with_new_tests(old, new):
    """`old` with its top-level test items replaced by those of `new`: the old code under the new tests.

    The same number of items on both sides swaps them in place; otherwise the old ones are dropped and the new ones go at the
    end, where a module's order does not matter."""
    old_spans, new_spans = test_items(old), test_items(new)
    new_texts = [new[start:end] for start, end in new_spans]
    out, position = [], 0
    for index, (start, end) in enumerate(old_spans):
        out.append(old[position:start])
        if len(old_spans) == len(new_spans):
            out.append(new_texts[index])
        position = end
    out.append(old[position:])
    if len(old_spans) != len(new_spans) and new_texts:
        out.append("\n" + "\n\n".join(new_texts) + "\n")
    return "".join(out)


TEST_FUNCTION = re.compile(r"#\[test\](?:\s*#\[[^\]]*\])*\s*(?:pub(?:\([^)]*\))?\s+)?fn\s+([A-Za-z_][A-Za-z0-9_]*)")


def test_functions(source):
    """Name to text for each `#[test]` function in `source`."""
    code = rules.code_only(source)
    found = {}
    for match in TEST_FUNCTION.finditer(code):
        depth, end = 0, code.find("{", match.end())
        if end == -1:
            continue
        for end in range(end, len(code)):
            depth += {"{": 1, "}": -1}.get(code[end], 0)
            if depth == 0:
                break
        found[match.group(1)] = source[match.start():end + 1]
    return found


def changed_tests(old, new):
    """The names of the `#[test]` functions `new` adds or changes."""
    before = test_functions(old or "")
    return {name for name, text in test_functions(new or "").items() if before.get(name) != text}


def test_part(source, shipping):
    """The code of `source` that `shipping` blanked: what only tests compile."""
    code = rules.code_only(source)
    return "".join(a if b != a else " " for a, b in zip(code, shipping)).split()


def plan(old, new):
    """What a change from `old` to `new` (path to text, every Rust file under crates/) asks of this check.

    Returns (shipping files changed, test changes as path to the text the red tree gets or None to delete it, crate folders,
    names of the test functions the change adds or changes)."""
    old_shipping, old_is_test = rules.classify(old)
    new_shipping, new_is_test = rules.classify(new)
    shipping_changed, tests, names = [], {}, set()
    for file in sorted(set(old) | set(new)):
        before, after = old.get(file), new.get(file)
        if before == after:
            continue
        names |= changed_tests(before, after)
        if after is None:
            if old_is_test(file):
                tests[file] = None
            else:
                shipping_changed.append(file)
            continue
        if new_is_test(file):
            tests[file] = after
            continue
        ships_before = old_shipping[file].split() if before is not None and not old_is_test(file) else None
        if ships_before != new_shipping[file].split():
            shipping_changed.append(file)
        if before is None:
            continue  # a new shipping file: its tests cannot exist without it
        if test_part(before, old_shipping[file]) != test_part(after, new_shipping[file]):
            laid_over = with_new_tests(before, after)
            if laid_over != before:  # a test line inside a shipping function stays with the old code
                tests[file] = laid_over
    crates = sorted({"/".join(pathlib.PurePosixPath(file).parts[:2]) for file in [*shipping_changed, *tests]})
    return shipping_changed, tests, crates, names


def package(root, crate):
    match = re.search(r'^\[package\][^\[]*?^name\s*=\s*"([^"]+)"', (root / crate / "Cargo.toml").read_text(), re.MULTILINE | re.DOTALL)
    return match.group(1) if match else None


def cargo_test(tree, packages, names=()):
    command = ["cargo", "test", "--locked", "--no-fail-fast", *[f"--package={name}" for name in packages], "--", *names]
    result = subprocess.run(command, cwd=tree, capture_output=True, text=True,
                            env={**os.environ, "CARGO_TARGET_DIR": str(ROOT / "target"), **PLAIN_OUTPUT})
    return result.returncode, result.stdout + result.stderr


def checkout(ref, name):
    """A detached worktree of `ref` at a fixed path under target/, so a second run rebuilds only what changed."""
    path = ROOT / "target" / "fix-tests" / name
    subprocess.run(["git", "worktree", "remove", "--force", str(path)], cwd=ROOT, capture_output=True)
    shutil.rmtree(path, ignore_errors=True)
    git("worktree", "prune")
    path.parent.mkdir(parents=True, exist_ok=True)
    git("worktree", "add", "--detach", str(path), ref)
    return path


def release(path):
    subprocess.run(["git", "worktree", "remove", "--force", str(path)], cwd=ROOT, capture_output=True)


def tail(output, lines=40):
    return "\n".join(output.strip().split("\n")[-lines:])


def run(base, head, title, body, red_only):
    is_fix = bool(FIX_TITLE.match(title)) if title is not None else any(
        FIX_TITLE.match(subject) for subject in git("log", "--format=%s", f"{base}..{head}").split("\n"))
    if not is_fix:
        print("PASS: not a fix, so no failing test is asked for")
        return 0
    shipping_changed, tests, crates, names = plan(tree_sources(base), tree_sources(head))
    if not shipping_changed:
        print("PASS: the fix changes no Rust code that ships")
        return 0
    excused = NO_TEST.search(body)
    if excused:
        print(f"PASS: the fix says no test can reach it: {excused.group(1).strip()}")
        return 0
    changed = ", ".join(shipping_changed)
    if not tests:
        print(f"FAIL: the fix changes {changed} and no test\nFix: {HOW}", file=sys.stderr)
        return 1

    red = checkout(base, "red")
    try:
        packages = [name for name in (package(red, crate) for crate in crates) if name]
        for file, text in tests.items():
            target = red / file
            if text is None:
                target.unlink(missing_ok=True)
            else:
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text(text)
        print(f"red: running the tests of {', '.join(packages)} on the code before the fix, with the fix's tests ({', '.join(tests)})")
        status, output = cargo_test(red, packages)
        failed = set(FAILED_TEST.findall(output))
        # Only a test the fix brings shows the bug. A failure elsewhere counts when the code before the fix passes it without
        # the fix's tests (a changed fixture or helper made it fail); a test that fails either way says nothing about the fix.
        caught = {name for name in failed if name.rsplit("::", 1)[-1] in names}
        if failed and not caught:
            git("checkout", "--force", "HEAD", cwd=red)
            git("clean", "-fdq", "crates", cwd=red)
            print(f"red: {len(failed)} test(s) fail, none of them one the fix adds or changes; running them without the fix's tests")
            caught = failed - set(FAILED_TEST.findall(cargo_test(red, packages, sorted(failed))[1]))
    finally:
        release(red)
    failed = sorted(caught)
    if status == 0:
        print(f"FAIL: every test passes on the code before the fix, so none of them catches the bug\nFix: {HOW}", file=sys.stderr)
        return 1
    if failed:
        print(f"red: {len(failed)} test(s) fail without the fix: {', '.join(failed)}")
    elif FAILED_TEST.search(output):
        print("FAIL: the tests that fail on the code before the fix fail there without the fix's tests too, so none of the fix's "
              f"tests catches the bug\nFix: {HOW}", file=sys.stderr)
        return 1
    elif COMPILE_ERROR.search(output):
        print("red: the fix's tests do not compile against the code before the fix. That shows they need the fix, not that they "
              "catch the bug; the reviewer reads the tests for that.")
    else:
        print(f"FAIL: the tests did not run on the code before the fix, and not for a failing test or a compile error:\n{tail(output)}",
              file=sys.stderr)
        return 1
    if red_only:
        print("PASS: the fix's tests are red without the fix (green is the full test run's to show)")
        return 0

    green = ROOT if git("rev-parse", head).strip() == git("rev-parse", "HEAD").strip() else checkout(head, "green")
    try:
        print(f"green: running {'those tests' if failed else 'the tests of ' + ', '.join(packages)} on the fix")
        status, output = cargo_test(green, packages, failed)
    finally:
        if green != ROOT:
            release(green)
    if status:
        print(f"FAIL: the tests still fail with the fix:\n{tail(output)}", file=sys.stderr)
        return 1
    print("PASS: the fix's tests are red without the fix and green with it")
    return 0


def self_test():
    def expect(name, got, wanted):
        if got != wanted:
            sys.exit(f"FAIL: self-test `{name}`\n wanted {wanted!r}\n    got {got!r}")

    ship_old = "pub fn size() -> u64 { 1 }\n"
    ship_new = "pub fn size() -> u64 { 2 }\n"
    tests_old = "#[cfg(test)]\nmod tests {\n    #[test]\n    fn old() {}\n}\n"
    tests_new = "#[cfg(test)]\nmod tests {\n    #[test]\n    fn catches() { assert_eq!(super::size(), 2); }\n}\n"

    expect("the old code keeps its body under the new tests", with_new_tests(ship_old + tests_old, ship_new + tests_new),
           ship_old + tests_new)
    expect("a first test module goes at the end", with_new_tests(ship_old, ship_new + tests_new), ship_old + "\n" + tests_new)
    expect("a test hook inside a function stays the old code's",
           with_new_tests("fn f() {\n    #[cfg(test)]\n    hook();\n    old();\n}\n", "fn f() {\n    #[cfg(test)]\n    hook2();\n    new();\n}\n"),
           "fn f() {\n    #[cfg(test)]\n    hook();\n    old();\n}\n")

    file = "crates/a/src/x.rs"
    shipping, tests, crates, names = plan({file: ship_old + tests_old}, {file: ship_new + tests_new})
    expect("a fix with a test: the test it brings", names, {"catches"})
    expect("an unchanged test is not the fix's", changed_tests(tests_old, tests_old), set())
    expect("a changed test body is the fix's", changed_tests(tests_new, tests_new.replace("2)", "3)")), {"catches"})
    expect("a fix with a test: shipping", shipping, [file])
    expect("a fix with a test: tests", tests, {file: ship_old + tests_new})
    expect("a fix with a test: crates", crates, ["crates/a"])
    expect("a fix with no test", plan({file: ship_old + tests_old}, {file: ship_new + tests_old})[:2], ([file], {}))
    expect("a test-only change", plan({file: ship_old + tests_old}, {file: ship_old + tests_new})[0], [])
    expect("a comment is not a shipping change", plan({file: ship_old}, {file: "// why\n" + ship_old})[:2], ([], {}))
    declared = "#[cfg(test)]\nmod tests;\n"
    expect("a test file is laid over as it is",
           plan({file: ship_old + declared, "crates/a/src/x/tests.rs": "fn a() {}\n"},
                {file: ship_new + declared, "crates/a/src/x/tests.rs": "fn b() {}\n"})[:2],
           ([file], {"crates/a/src/x/tests.rs": "fn b() {}\n"}))
    expect("a new test file comes with its declaration",
           plan({file: ship_old}, {file: ship_new + declared, "crates/a/src/x/tests.rs": "fn b() {}\n"})[1],
           {file: ship_old + "\n" + declared, "crates/a/src/x/tests.rs": "fn b() {}\n"})
    expect("a deleted test file is deleted in the red tree",
           plan({file: ship_old + declared, "crates/a/src/x/tests.rs": "fn a() {}\n"}, {file: ship_new})[1],
           {file: ship_old + "\n", "crates/a/src/x/tests.rs": None})
    expect("a new shipping file brings no test of its own",
           plan({}, {file: ship_new + tests_new})[:2], ([file], {}))

    expect("fix title", [bool(FIX_TITLE.match(t)) for t in ("fix(core): a", "fix: a", "fix(core)!: a", "feat(core): fix a", "fixup: a")],
           [True, True, True, False, False])
    expect("the excuse needs a reason", [bool(NO_TEST.search(b)) for b in ("x\nTest: none, only on a real disk\n", "Test: none,", "no Test: none, x")],
           [True, False, False])
    output = "test a::b ... ok\ntest a::c ... FAILED\ntest d ... FAILED\n"
    expect("failed test names", FAILED_TEST.findall(output), ["a::c", "d"])


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--base")
    parser.add_argument("--head", default="HEAD")
    parser.add_argument("--title")
    parser.add_argument("--title-file")
    parser.add_argument("--body-file")
    parser.add_argument("--red-only", action="store_true")
    parser.add_argument("--self-test", action="store_true")
    options = parser.parse_args()
    if options.self_test:
        self_test()
        print("PASS: check-fix-tests self-test")
        return
    base = options.base or git("merge-base", options.head, "origin/main").strip()
    if options.body_file:
        body = pathlib.Path(options.body_file).read_text()
    else:
        body = git("log", "--format=%B", f"{base}..{options.head}")
    title = pathlib.Path(options.title_file).read_text().strip() if options.title_file else options.title
    sys.exit(run(base, options.head, title, body, options.red_only))


if __name__ == "__main__":
    main()
