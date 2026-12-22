#!/usr/bin/env python3
"""Read every scene picture's text once: `Tiny --read-scene-text`, reusing what an identical picture already gave.

Text recognition of 229 pictures takes over three minutes on a hosted runner, and most branches change a few pictures only (220 of
229 were byte-identical between two branches' runs on 2026-12-21). With `--cache <folder>`, a picture's block of the reader's output
is kept under a hash of everything it depends on: the picture, the marked frames and size its render printed, the reader's source
(CutText.swift), the macOS build and the runner image whose recognition read it. Any difference reads the picture again. `scripts/check-scene-text.py`
judges the whole output every time, against the current copy and debt, so a cached picture is still checked.

Without `--cache` every picture is read. CI gives a run on main an empty cache, so a release never relies on an earlier reading.

usage: read-scene-text.py --binary <Tiny> --folder <pictures> --out <file> [--cache <folder>] | --self-test
"""
import argparse
import hashlib
import os
import pathlib
import re
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
READER = ROOT / "macos/Sources/Tiny/CutText.swift"
# The lines of a render's output that `CutTextCensus.read` uses. The others may name a temporary path, which changes every run.
READ_LINES = ("May cut off: ", "Picture: ")
COMPLETE = "Text lines read:"


def reader_identity():
    build = subprocess.run(["sw_vers", "-buildVersion"], check=True, capture_output=True, text=True).stdout.strip()
    # The runner image fixes the Xcode, whose SDK picks the recognition revision; empty on a Mac outside CI.
    return " ".join([hashlib.sha256(READER.read_bytes()).hexdigest(), build, os.environ.get("ImageVersion", "")])


def picture_key(picture, identity):
    """A hash of the picture and all else its reading depends on, or None when its render printed nothing to read it by."""
    output = picture.with_name(picture.stem + ".scene.txt")
    if not output.exists():
        return None
    # Sorted: views report their frames in no fixed order, and the reader only asks whether any of them covers a text.
    lines = sorted(line for line in output.read_text(errors="replace").splitlines() if line.startswith(READ_LINES))
    digest = hashlib.sha256()
    for part in (identity.encode(), "\n".join(lines).encode(), picture.read_bytes()):
        digest.update(len(part).to_bytes(8, "big") + part)
    return digest.hexdigest()


def blocks(text):
    """Scene name to its part of the reader's output, without the `Scene: ` line."""
    found = {}
    for block in re.split(r"^Scene: ", text, flags=re.MULTILINE)[1:]:
        name, _, report = block.partition("\n")
        found[name.strip()] = report
    return found


def read(binary, folder, cache, identity):
    """(the reader's output for every picture in name order, how many pictures were read now)."""
    pictures = sorted(folder.glob("*.png"))
    keys, reports, unread = {}, {}, []
    for picture in pictures:
        key = picture_key(picture, identity) if cache else None
        kept = cache / f"{key}.txt" if key else None
        report = kept.read_text() if kept and kept.exists() else ""
        if COMPLETE in report:
            reports[picture.stem] = report
        else:
            unread.append(picture)
        keys[picture.stem] = key
    if unread:
        with tempfile.TemporaryDirectory(prefix="tinysift-read-") as temporary:
            for picture in unread:
                for source in (picture, picture.with_name(picture.stem + ".scene.txt")):
                    if source.exists():
                        os.symlink(source.resolve(), pathlib.Path(temporary, source.name))
            # One process: several that started recognition at once hung setting up its model cache (2026-12-12).
            result = subprocess.run([str(binary), "--read-scene-text", temporary], stdout=subprocess.PIPE, text=True)
        if result.returncode:
            sys.exit(f"FAIL: the reader exited {result.returncode}")
        fresh = blocks(result.stdout)
        for picture in unread:
            reports[picture.stem] = report = fresh.get(picture.stem, "")
            key = keys[picture.stem]
            if key and COMPLETE in report:
                (cache / f"{key}.txt").write_text(report)
    if cache:
        # Only this run's readings stay, so the cache holds one entry per picture.
        used = {f"{key}.txt" for key in keys.values() if key}
        for stale in cache.glob("*.txt"):
            if stale.name not in used:
                stale.unlink()
    return "".join(f"Scene: {picture.stem}\n{reports[picture.stem]}" for picture in pictures), len(unread)


def self_test():
    with tempfile.TemporaryDirectory(prefix="read-scene-text-test-") as temporary:
        root = pathlib.Path(temporary)
        folder, cache, log = root / "pictures", root / "cache", root / "log"
        folder.mkdir(), cache.mkdir()
        fake = root / "tiny"
        # Reads a picture as its own bytes; `blank` gives no count, as the reader does for a render with no `Picture:` line.
        fake.write_text('#!/bin/bash\nfor p in "$2"/*.png; do n="$(basename "$p" .png)"; echo "$n" >>"' + str(log) + '"\n'
                        'echo "Scene: $n"; [ "$n" = blank ] || { echo "Ellipsis: unmarked [0,0 1x1] $(cat "$p")"; '
                        'echo "Text lines read: 1"; }; done\n[ ! -e "$2/broken.png" ]\n')
        fake.chmod(0o755)

        def picture(name, data, output="Rendered to /tmp/1\nPicture: 10 10 pt; texts marked mayCutOff: 0\n"):
            (folder / f"{name}.png").write_text(data)
            (folder / f"{name}.scene.txt").write_text(output)

        def expect(name, wanted, cache=cache, identity="os1"):
            log.write_text("")
            output, count = read(fake, folder, cache, identity)
            got = log.read_text().split()
            assert got == wanted and count == len(wanted), f"self-test `{name}`: read {got}, wanted {wanted}"
            whole, _ = read(fake, folder, None, identity)
            assert output == whole, f"self-test `{name}`: the output differs from reading every picture"

        picture("a", "Smart Cl..."), picture("b", "fine")
        expect("an empty cache reads every picture", ["a", "b"])
        expect("the same pictures are not read again", [])
        picture("a", "Smart Cl...", "Rendered to /tmp/2\nPicture: 10 10 pt; texts marked mayCutOff: 0\n")
        expect("another temporary path is the same picture", [])
        picture("b", "now cut...")
        expect("a changed picture is read again", ["b"])
        picture("a", "Smart Cl...", "May cut off: 1 2 3 4\nPicture: 10 10 pt; texts marked mayCutOff: 1\n")
        expect("a changed marked frame is read again", ["a"])
        picture("a", "Smart Cl...", "May cut off: 5 6 7 8\nMay cut off: 1 2 3 4\nPicture: 10 10 pt; texts marked mayCutOff: 2\n")
        expect("another marked frame is read again", ["a"])
        picture("a", "Smart Cl...", "May cut off: 1 2 3 4\nMay cut off: 5 6 7 8\nPicture: 10 10 pt; texts marked mayCutOff: 2\n")
        expect("the same frames in another order are the same picture", [])
        expect("another macOS or reader reads every picture", ["a", "b"], identity="os2")
        for kept in cache.glob("*.txt"):
            kept.write_text("half a rep")
        expect("a damaged entry is read again", ["a", "b"], identity="os2")
        picture("blank", "x")
        expect("a picture with no reading is never kept", ["blank"], identity="os2")
        expect("nor on the next run", ["blank"], identity="os2")
        expect("no cache reads every picture", ["a", "b", "blank"], cache=None)
        assert len(list(cache.glob("*.txt"))) == 2, "self-test: the cache keeps readings no picture uses"
        picture("broken", "x")
        try:
            read(fake, folder, cache, "os2")
        except SystemExit:
            pass
        else:
            raise AssertionError("self-test: a failed reader passed")
    print("PASS: read-scene-text self-test")


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--binary")
    parser.add_argument("--folder", type=pathlib.Path)
    parser.add_argument("--out", type=pathlib.Path)
    parser.add_argument("--cache", type=pathlib.Path)
    options = parser.parse_args()
    if options.self_test:
        self_test()
        return
    if not (options.binary and options.folder and options.out):
        parser.error("--binary, --folder and --out are required")
    if options.cache:
        options.cache.mkdir(parents=True, exist_ok=True)
    output, count = read(options.binary, options.folder, options.cache, reader_identity() if options.cache else "")
    options.out.write_text(output)
    print(f"Read {count} pictures now; {len(blocks(output)) - count} are identical to ones already read")


if __name__ == "__main__":
    main()
