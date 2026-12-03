#!/usr/bin/env python3
"""NL-F60, AC-G6: Overview's Cleanup card reads Smart Clean and never writes it.

The list of what writes is derived from the type, not typed here: every instance function `CleanState` and its extensions declare
without `private`, and every stored property they leave settable from outside. The card's files may call none of those functions (on
any receiver), set none of those properties, and call nothing through a `clean.` chain; Overview's page hands `CleanState` only to
`LookCleanup(clean:now:)`. `--self-test` proves the check catches the calls a grep for a few names missed (`startScan(`, `setTicks(`).
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
TINY = ROOT / "macos/Sources/Tiny"
CARD_FILES = ["LookCleanup.swift", "LookOverviewCards.swift"]
PAGE_FILE = "LookOverviewPage.swift"
PAGE_USE = "LookCleanup(clean: state.clean, now: now)"
HIDDEN = re.compile(r"\b(private|fileprivate)\b(?!\(set\))")
HIDDEN_SET = re.compile(r"\b(private|fileprivate)\(set\)")


def strip(text):
    """Comments and string literals blanked, so braces and names inside them do not count."""
    text = re.sub(r"/\*.*?\*/", lambda m: " " * len(m.group(0)), text, flags=re.S)
    text = re.sub(r"//[^\n]*", "", text)
    return re.sub(r'"(?:\\.|[^"\\\n])*"', '""', text)


def bodies(text):
    """The top-level bodies of `final class CleanState` and every `extension CleanState`."""
    for match in re.finditer(r"^(?:@\w+(?:\([^)]*\))?\s+)*(?:final\s+)?(?:class|extension)\s+CleanState\b[^{]*\{", text, re.M):
        depth, start = 1, match.end()
        for index in range(start, len(text)):
            depth += {"{": 1, "}": -1}.get(text[index], 0)
            if depth == 0:
                yield text[start:index]
                break


def members(body):
    """Declarations at depth 0 of a body, one logical line each."""
    depth, line = 0, ""
    for char in body:
        if depth == 0:
            line += char
        depth += {"{": 1, "}": -1}.get(char, 0)
        if depth == 0 and char in "\n}":
            if line.strip():
                yield line.strip()
            line = ""


def writers(sources):
    """(functions, settable properties) of `CleanState` callable or settable from another file."""
    functions, settable = set(), set()
    for text in sources:
        for body in bodies(strip(text)):
            for declaration in members(body):
                head = declaration.split("{", 1)[0]
                if re.search(r"\bstatic\b|\bclass func\b", head):
                    continue
                function = re.search(r"\bfunc\s+(\w+)", head)
                if function and not HIDDEN.search(head):
                    functions.add(function.group(1))
                prop = re.search(r"\bvar\s+(\w+)", head)
                # A stored `var` with no private setter; a computed one (`{` right after its type) has no setter unless it says `set`.
                if prop and not HIDDEN.search(head) and not HIDDEN_SET.search(head) and "@ObservationIgnored private" not in head:
                    computed = "{" in declaration and "=" not in head
                    if not computed or re.search(r"\bset\b", declaration):
                        settable.add(prop.group(1))
    return functions, settable


def findings(card_texts, page_text, functions, settable):
    found = []
    call = re.compile(r"\.(" + "|".join(sorted(functions)) + r")\s*\(") if functions else None
    assign = re.compile(r"\bclean\??\.(" + "|".join(sorted(settable)) + r")\s*(?:=(?!=)|\+=|-=|\.(?:insert|remove|append|formUnion|subtract))") if settable else None
    chain_call = re.compile(r"\bclean\??\.[\w.?]*\w\s*\(")
    for name, text in card_texts.items():
        for number, line in enumerate(strip(text).splitlines(), 1):
            for pattern, why in ((call, "calls a CleanState function"), (assign, "sets a CleanState property"), (chain_call, "calls through `clean.`")):
                if pattern and pattern.search(line):
                    found.append(f"{name}:{number}: {why}: {line.strip()}")
    for number, line in enumerate(strip(page_text).splitlines(), 1):
        if re.search(r"\bclean\b", line.replace(PAGE_USE, "")):
            found.append(f"{PAGE_FILE}:{number}: Overview reaches CleanState other than through {PAGE_USE}: {line.strip()}")
    return found


def main():
    sources = [path.read_text() for path in sorted(TINY.glob("*.swift"))]
    functions, settable = writers(sources)
    for name in ("startScan", "scan", "setTicks", "toggle", "requestPreview", "requestMove", "setScope", "keep", "openReview"):
        if name not in functions:
            sys.exit(f"FAIL: the derived list of CleanState's functions misses `{name}`: the parser no longer reads the type")
    if "reviewing" not in settable or "selection" in settable or "phase" in settable:
        sys.exit(f"FAIL: the derived settable properties are wrong: {sorted(settable)}")
    if "--self-test" in sys.argv:
        bad = {"Bad.swift": "let a = state.clean.startScan(request: [])\nclean.setTicks(in: ids, to: [])\nclean.reviewing = true\n"
                            "clean.protection.invalidate()\n// clean.scan() in a comment is fine\nlet b = clean.phase\n"}
        caught = findings(bad, "LookCleanupCard(cleanup: LookCleanup(clean: state.clean, now: now))\nstate.clean.scan()\n", functions, settable)
        lines = {line.split(": ", 1)[0] for line in caught}
        if lines != {"Bad.swift:1", "Bad.swift:2", "Bad.swift:3", "Bad.swift:4", f"{PAGE_FILE}:2"}:
            sys.exit("FAIL: the read-only check's self-test caught\n" + "\n".join(caught))
        old = re.compile(r"requestClean|toggle\(card|\.scan\(|cancel\(\)|CleanCardsOperations|selection\.")
        if old.search("state.clean.startScan(request: [])") or old.search("clean.setTicks(in: ids, to: [])"):
            sys.exit("FAIL: self-test premise: the old grep was expected to miss startScan( and setTicks(")
        print(f"PASS: the Cleanup read-only check catches startScan(, setTicks(, a setter and a chained call ({len(functions)} functions derived)")
        return
    found = findings({name: (TINY / name).read_text() for name in CARD_FILES}, (TINY / PAGE_FILE).read_text(), functions, settable)
    if found:
        sys.exit("\n".join(found) + "\nFAIL: Overview's Cleanup card writes Smart Clean's state; it is read-only (NL-F60)")
    print(f"PASS: Overview's Cleanup card calls none of CleanState's {len(functions)} functions and sets none of its {len(settable)} settable properties")


main()
