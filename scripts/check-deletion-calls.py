#!/usr/bin/env python3
"""Rust code that ships deletes files only at the sites listed in scripts/deletion-call-sites.txt.

Counts, per file under crates/, the raw deletion calls (`remove_file`, `remove_dir`, `remove_dir_all`, `unlink`, `unlinkat`,
`rmdir`, `removefile`) in code that is not compiled only for tests, and compares each count with the list: a file not listed holds
none, a listed file at most its count, and a count above what the file holds is lowered, so the list only shrinks. Why: a path the
app discovered goes through the checked routes (fs_safe.rs, FinderTrash, NativeTrash, a category's tool command,
elevated_delete.rs), which refuse symlinks and pin the root; one direct `fs::remove_dir_all` on such a path follows whatever sits
there. Until this check the rule was a sentence in AGENTS.md.

Test-only code is what `#[cfg(test)]` or `#[test]` marks: the item after the attribute, the file a `#[cfg(test)] mod name;` names
(with its folder), and each crate's `tests/` folder. Comments and string literals are not code.

`--self-test` runs the check on small made-up sources first. `--hook` is the Claude Code PostToolUse form: it reads the tool call
on stdin, checks only after an edit to a Rust file under crates/, and exits 2 so the failure reaches the agent.
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SITES = "scripts/deletion-call-sites.txt"
CALL = re.compile(r"\b(?:remove_file|remove_dir_all|remove_dir)\b|\b(?:unlinkat|unlink|rmdir|removefile)\s*\(")
TEST_ATTRIBUTE = re.compile(r"#\[(?:cfg\((?:all\()?\s*test\b[^\]]*|test)\]")
ATTRIBUTE = re.compile(r"\s*#\[[^\]]*\]")
MOD_FILE = re.compile(r"\s*(?:pub(?:\([^)]*\))?\s+)?mod\s+([A-Za-z_][A-Za-z0-9_]*)\s*;")
PATH_ATTRIBUTE = re.compile(r"#\[path\s*=\s*\"([^\"]+)\"\]")
LITERAL = re.compile(
    r"//[^\n]*"  # line comment
    r"|/\*.*?\*/"  # block comment (nested ones are rare enough to leave)
    r"|b?r(#*)\".*?\"\1"  # raw string
    r"|b?\"(?:\\.|[^\"\\])*\""  # string
    r"|b?'(?:\\.[^']*|[^'\\])'",  # char, not a lifetime
    re.DOTALL,
)
FIX = ("a path the app discovered is deleted through fs_safe.rs, FinderTrash, NativeTrash, a tool command or elevated_delete.rs "
       "(AGENTS.md, Rust core & FFI rules); a file this code made itself (a temporary file, its own staging folder, a log) gets "
       f"a line in {SITES} as `<file> <count>  # whose file it is`, with the maintainer's yes")


def blank(text):
    """Same length and line breaks, every other character a space."""
    return re.sub(r"[^\n]", " ", text)


def code_only(source):
    """`source` with comments and literals blanked. A `#[path = "..."]` attribute keeps its text: it names a file."""
    def replace(match):
        line_start = source.rfind("\n", 0, match.start()) + 1
        if PATH_ATTRIBUTE.match(source[line_start:match.end() + 1].lstrip()):
            return match.group(0)
        return blank(match.group(0))
    return LITERAL.sub(replace, source)


def split_tests(code):
    """(shipping code, test-only module files) for a file's comment-free text.

    Each test attribute blanks the item after it: up to its closing brace, or its `;` when that comes first. A `mod name;` there
    is returned instead, as (name, path attribute or None)."""
    modules = []
    out = list(code)
    position = 0
    while True:
        match = TEST_ATTRIBUTE.search(code, position)
        if not match:
            break
        end = match.end()
        path = None
        while True:
            more = ATTRIBUTE.match(code, end)
            if not more:
                break
            named = PATH_ATTRIBUTE.search(more.group(0))
            path = named.group(1) if named else path
            end = more.end()
        declared = MOD_FILE.match(code, end)
        if declared:
            modules.append((declared.group(1), path))
            end = declared.end()
        else:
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
        out[match.start():end] = blank(code[match.start():end])
        position = end
    return "".join(out), modules


def module_files(file, modules):
    """The paths (a file and a folder each) that `#[cfg(test)] mod name;` declarations in `file` name."""
    file = pathlib.PurePosixPath(file)
    own = file.parent if file.name in ("mod.rs", "lib.rs", "main.rs") else file.parent / file.stem
    for name, path in modules:
        if path:
            target = file.parent / path
            yield str(target)
            yield str(target.with_suffix(""))
        else:
            yield str(own / f"{name}.rs")
            yield str(own / name)


def entries(text):
    """(file, ceiling, reason) for each non-comment line of the list."""
    for line in text.split("\n"):
        body, _, reason = line.partition("#")
        words = body.split()
        if words:
            yield words[0], (int(words[1]) if len(words) > 1 and words[1].isdigit() else None), reason.strip()


def classify(sources):
    """(shipping code per file, is_test) for `sources`, a map from a path under the repo to its text.

    scripts/check-fix-tests.py reads a change's shipping part and test part through this too."""
    shipping, test_only = {}, set()
    for file, source in sources.items():
        shipping[file], modules = split_tests(code_only(source))
        test_only.update(module_files(file, modules))

    def is_test(file):
        parts = pathlib.PurePosixPath(file).parts
        if len(parts) > 2 and parts[0] == "crates" and parts[2] == "tests":
            return True
        return any(file == path or file.startswith(path + "/") for path in test_only)

    return shipping, is_test


def check(sources, sites_text):
    """`sources` maps a path under the repo to its text. Returns the failures."""
    shipping, is_test = classify(sources)
    counts = {}
    for file, code in shipping.items():
        if is_test(file):
            continue
        lines = [code.count("\n", 0, match.start()) + 1 for match in CALL.finditer(code)]
        if lines:
            counts[file] = lines

    failures, listed = [], {}
    for file, ceiling, reason in entries(sites_text):
        if ceiling is None or not reason:
            failures.append(f"{SITES}: `{file}` needs a count and a reason: `<file> <count>  # whose file it is`")
            continue
        listed[file] = ceiling
        held = len(counts.get(file, []))
        if held == 0:
            failures.append(f"{SITES}: {file} has no deletion call left; remove its line")
        elif held < ceiling:
            failures.append(f"{SITES}: {file} holds {held} deletion calls, the list allows {ceiling}; lower it to {held}")
    for file, lines in sorted(counts.items()):
        ceiling = listed.get(file, 0)
        if len(lines) > ceiling:
            where = ", ".join(f"{file}:{line}" for line in lines)
            allowed = f"the list allows {ceiling}" if ceiling else "the file is not listed"
            failures.append(f"{len(lines)} deletion calls and {allowed}: {where}")
    return failures


def self_test():
    def expect(name, sources, sites, wanted):
        got = check(sources, sites)
        if len(got) != wanted:
            sys.exit(f"FAIL: self-test `{name}` wanted {wanted} failures, got {len(got)}: {got}")

    call = "fn clean(p: &Path) { let _ = std::fs::remove_dir_all(p); }\n"
    expect("an unlisted call fails", {"crates/a/src/x.rs": call}, "", 1)
    expect("a listed call passes", {"crates/a/src/x.rs": call}, "crates/a/src/x.rs 1  # its own folder\n", 0)
    expect("a second call fails", {"crates/a/src/x.rs": call + call}, "crates/a/src/x.rs 1  # its own folder\n", 1)
    expect("a ceiling above the count fails", {"crates/a/src/x.rs": call}, "crates/a/src/x.rs 2  # its own folder\n", 1)
    expect("a line for a file with no call fails", {"crates/a/src/x.rs": "fn f() {}\n"}, "crates/a/src/x.rs 1  # gone\n", 1)
    expect("a line with no reason fails", {"crates/a/src/x.rs": call}, "crates/a/src/x.rs 1\n", 2)
    expect("an imported name fails", {"crates/a/src/x.rs": "use std::fs::remove_file;\n"}, "", 1)
    expect("a raw unlink fails", {"crates/a/src/x.rs": "fn f() { unsafe { libc::unlinkat(fd, p, 0) }; }\n"}, "", 1)
    expect("a comment and a string pass",
           {"crates/a/src/x.rs": "// fs::remove_file(p)\n/* remove_dir(p) */\nconst S: &str = \"remove_dir_all(\";\n"}, "", 0)
    expect("a test module passes",
           {"crates/a/src/x.rs": "fn f() {}\n#[cfg(test)]\nmod tests {\n    fn g() { if x { fs::remove_file(p); } }\n}\n"}, "", 0)
    expect("code after a test module fails",
           {"crates/a/src/x.rs": "#[cfg(test)]\nmod tests { fn g() {} }\nfn f() { fs::remove_file(p); }\n"}, "", 1)
    expect("a test statement hides only itself",
           {"crates/a/src/x.rs": "fn f() {\n    #[cfg(test)]\n    hook()?;\n    fs::remove_file(p);\n}\n"}, "", 1)
    expect("cfg(not(test)) is shipping code",
           {"crates/a/src/x.rs": "#[cfg(not(test))]\nfn f() { fs::remove_file(p); }\n"}, "", 1)
    expect("a test module file passes",
           {"crates/a/src/x.rs": "#[cfg(test)]\nmod tests;\n", "crates/a/src/x/tests.rs": call,
            "crates/a/src/x/tests/deep.rs": call}, "", 0)
    expect("a module file next to mod.rs passes",
           {"crates/a/src/y/mod.rs": "#[cfg(test)]\nmod tests;\n", "crates/a/src/y/tests.rs": call}, "", 0)
    expect("a path attribute names the test file",
           {"crates/a/src/x.rs": "#[cfg(test)]\n#[path = \"x_checks.rs\"]\nmod tests;\n", "crates/a/src/x_checks.rs": call}, "", 0)
    expect("a module file not marked as a test fails",
           {"crates/a/src/x.rs": "mod tests;\n", "crates/a/src/x/tests.rs": call}, "", 1)
    expect("a crate's tests folder passes", {"crates/a/tests/smoke.rs": call}, "", 0)
    expect("a lifetime does not open a literal",
           {"crates/a/src/x.rs": "fn f<'a>(p: &'a Path) { fs::remove_file(p); }\nfn g<'b>() {}\n"}, "", 1)


def run():
    sources = {str(path.relative_to(ROOT)): path.read_text() for path in sorted((ROOT / "crates").rglob("*.rs"))}
    return check(sources, (ROOT / SITES).read_text())


def main():
    arguments = sys.argv[1:]
    if arguments == ["--self-test"]:
        self_test()
        print("PASS: check-deletion-calls self-test")
        return
    if arguments == ["--hook"]:
        try:
            edited = json.load(sys.stdin).get("tool_input", {}).get("file_path", "")
        except ValueError:
            edited = ""
        if not (edited.endswith(".rs") and "/crates/" in edited) and not edited.endswith(SITES):
            return
        failures = run()
        if failures:
            print("\n".join([f"FAIL: {failure}" for failure in failures] + [f"Fix: {FIX}"]), file=sys.stderr)
            sys.exit(2)
        return
    if arguments:
        sys.exit(f"usage: {sys.argv[0]} [--self-test | --hook]")
    failures = run()
    for failure in failures:
        print(f"FAIL: {failure}", file=sys.stderr)
    if failures:
        sys.exit(f"Fix: {FIX}")
    print("PASS: Rust code deletes files only at the listed sites")


if __name__ == "__main__":
    main()
