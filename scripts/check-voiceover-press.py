#!/usr/bin/env python3
"""Fail when a control loses its VoiceOver press: a new accessibility element made over it with no press of its own.

`statsActivatable`, `LookActivation`, a tap gesture and a `Button` give a control its press. A later
`.accessibilityElement(children: .ignore)` in the same chain makes a new element and drops that press, so VO+Space and Voice Control
have nothing to run. (`.combine` merges what it holds, the press too.) Write `.accessibilityPress { ... }` (StatsControls.swift) instead, or give the
element its own `.accessibilityAction(.default, ...)`. Why: Select all, a copy's tick and Keep this copy in Duplicates could not be
pressed (accessibility audit, 2026-12-25), and two comments in the code already told of the same trap.

It reads one modifier chain at a time, by its indentation: a press given to a view stored in a `let` outside the chain is missed unless
the chain says `.isButton`, `.isToggle` or `.isLink`. An element that is a button with nothing to press says why on its own line:
`// no press: <reason>`.

--self-test runs the rule on small chains, each of which must pass or fail.
"""
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
ELEMENT = re.compile(r"\.accessibilityElement\((?:children: \.ignore)?\)")
GIVES_PRESS = re.compile(r"\.statsActivatable\(|LookActivation[<(]|\.onTapGesture|\.tickPress\(|\.boardTileFocus\(|\.buttonStyle\(")
PRESSABLE = re.compile(r"\.is(?:Button|Toggle|Link)\b")
OWN_PRESS = re.compile(r"\.accessibilityAction(?:\(\.default\b|\s*\{)|\.statsActivatable\(|LookActivation[<(]")
EXCUSED = re.compile(r"// no press: \S")


def indent(line):
    return len(line) - len(line.lstrip())


def chain(lines, at):
    """The lines of the modifier chain that holds line `at`: (start, end), end excluded."""
    depth = indent(lines[at])
    if not lines[at].lstrip().startswith("."):  # `label.accessibilityElement(...)`: the chain starts here, its modifiers are deeper.
        start, depth = at, depth + 4
    else:
        start = at
        while start > 0:
            line = lines[start - 1]
            if line.strip() and indent(line) < depth:
                # The view itself, unless a brace opens there (a builder's `{`, whose first child the chain then starts at).
                start -= 0 if line.rstrip().endswith("{") or line.rstrip().endswith("in") else 1
                break
            # A line at the chain's own depth that is no modifier and closes nothing starts the view: `Group {`, `HStack(...) {`.
            if line.strip() and indent(line) == depth and not line.lstrip().startswith((".", "}", ")", "//", "#")):
                start -= 1
                break
            start -= 1
    end = at + 1
    while end < len(lines):
        line = lines[end]
        if not line.strip() or indent(line) < depth:
            break
        if indent(line) == depth and not line.lstrip().startswith((".", "}", ")", "//", "#")):
            break
        end += 1
    return start, end


def own_lines(lines, start, end, at):
    """The chain without what its builders hold: only its first line and the lines at the modifiers' depth."""
    depth = indent(lines[at]) if lines[at].lstrip().startswith(".") else indent(lines[at]) + 4
    return [line for i, line in enumerate(lines[start:end], start) if i in (start, at) or (indent(line) == depth and line.lstrip().startswith("."))]


def faults(text):
    lines = text.split("\n")
    for at, line in enumerate(lines):
        found = ELEMENT.search(line)
        if not found or line.lstrip().startswith("//") or EXCUSED.search(line):
            continue
        start, end = chain(lines, at)
        before = own_lines(lines, start, at, at) + [line[:found.start()]]
        after = "\n".join([line[found.end():]] + lines[at + 1:end])
        given = any(GIVES_PRESS.search(one) for one in before)
        # A `Group` that gives the press only while the control can act: its branches sit one builder deeper.
        said = PRESSABLE.search("\n".join(lines[start:end]))
        if (given or said) and not OWN_PRESS.search(after):
            yield at + 1


def self_test():
    press = "        .statsActivatable(cornerRadius: 0) { go() }\n"
    element = "        .accessibilityElement(children: .ignore)\n"
    view = "    var body: some View {\n        Text(title)\n"
    view = view.replace("        Text", "      Text")
    cases = [
        ("a press dropped", view + press + "        .help(x)\n" + element + "        .accessibilityLabel(x)\n", 1),
        ("a press dropped by the default", view + press + element.replace("children: .ignore", ""), 1),
        ("a press merged", view + press + element.replace("ignore", "combine"), 0),
        ("a press given back", view + press + element + "        .accessibilityLabel(x)\n        .accessibilityAction(.default, go)\n", 0),
        ("a press given after the element", view + element + press, 0),
        ("the shared press", view + press + "        .accessibilityPress(go)\n", 0),
        ("a button in words only", view + element + "        .accessibilityAddTraits(.isButton)\n", 1),
        ("a held button that says why", view + element.rstrip("\n") + " // no press: held\n        .accessibilityAddTraits(.isButton)\n", 0),
        ("a reading", view + element + "        .accessibilityLabel(x)\n", 0),
        ("the next view's press", view + element + "      Text(other)\n" + press, 0),
    ]
    for name, text, expected in cases:
        got = len(list(faults(text)))
        if got != expected:
            sys.exit(f"FAIL: self-test '{name}': {got} faults, expected {expected}")
    print(f"PASS: check-voiceover-press self-test ({len(cases)} cases)")


if __name__ == "__main__":
    if "--self-test" in sys.argv:
        self_test()
        sys.exit()
    found = [f"{path.relative_to(ROOT)}:{line}" for path in sorted((ROOT / "macos/Sources/Tiny").glob("*.swift"))
             for line in faults(path.read_text())]
    if found:
        sys.exit("\n".join(found) + "\nFAIL: the accessibility element drops the control's press; use .accessibilityPress { ... } (StatsControls.swift)")
    print("PASS: every control keeps its VoiceOver press")
