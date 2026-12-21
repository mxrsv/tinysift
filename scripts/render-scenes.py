#!/usr/bin/env python3
"""Run `--snapshot` scene renders in parallel with a per-scene timeout and diagnostics.

Used by scripts/test-native.sh instead of an unbounded `xargs -P` loop so a stalled
AppKit/snapshot process cannot hang the native gate silently. On timeout, reports
whether the PNG was already written, prints partial output, captures a best-effort
`sample` stack excerpt, and kills the scene's process group.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import os
import pathlib
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time

TABLE_ROW_RE = re.compile(r"^Longest scrolling table: ([0-9]+) rows; taller than its card: yes$", re.MULTILINE)


def parse_table_scenes(path: pathlib.Path) -> dict[str, int]:
    floors: dict[str, int] = {}
    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.split("#", 1)[0].strip()
        if not line:
            continue
        parts = line.split()
        if len(parts) >= 2:
            floors[parts[1]] = int(parts[2]) if len(parts) >= 3 else 60
    return floors


def sample_process(pid: int) -> str:
    if shutil.which("sample") is None:
        return ""
    try:
        result = subprocess.run(
            ["sample", str(pid), "1", "-mayDie"],
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            timeout=5,
        )
    except Exception:
        return ""
    lines = [line for line in result.stdout.splitlines() if line.strip()]
    for index, line in enumerate(lines):
        if "Call graph:" in line:
            return "\n".join(lines[index : index + 35])
    return "\n".join(lines[:25])


def kill_process_group(proc: subprocess.Popen) -> None:
    try:
        os.killpg(proc.pid, signal.SIGKILL)
    except ProcessLookupError:
        pass
    except PermissionError:
        try:
            proc.kill()
        except ProcessLookupError:
            pass
    try:
        proc.wait(timeout=5)
    except subprocess.TimeoutExpired:
        pass


def render_one(
    binary: str,
    out_dir: pathlib.Path,
    scene: str,
    timeout: float,
    table_floors: dict[str, int],
    capture_sample: bool = True,
) -> tuple[str, str | None, float]:
    png_path = out_dir / f"{scene}.png"
    scene_txt_path = out_dir / f"{scene}.scene.txt"
    stderr_path = out_dir / f"{scene}.stderr.txt"
    started = time.monotonic()

    with open(scene_txt_path, "w+b") as out_file, open(stderr_path, "w+b") as err_file:
        proc = subprocess.Popen(
            [binary, "--snapshot", str(png_path), scene],
            stdout=out_file,
            stderr=err_file,
            start_new_session=True,
        )
        timed_out = False
        sample_excerpt = ""
        try:
            proc.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            timed_out = True
            if capture_sample:
                sample_excerpt = sample_process(proc.pid)
            kill_process_group(proc)

    elapsed = time.monotonic() - started
    rendered = scene_txt_path.read_text(encoding="utf-8", errors="replace")
    stderr_text = stderr_path.read_text(encoding="utf-8", errors="replace").strip()
    stderr_path.unlink(missing_ok=True)

    if timed_out:
        png_state = f"{png_path.stat().st_size} bytes" if png_path.exists() else "missing"
        details = [f"FAIL: {scene} timed out after {elapsed:.1f}s (limit {timeout:g}s, png: {png_state})"]
        if rendered.strip():
            details.append("  stdout: " + " | ".join(rendered.strip().splitlines()[-5:]))
        if stderr_text:
            details.append("  stderr: " + " | ".join(stderr_text.splitlines()[-5:]))
        if sample_excerpt:
            details.append("  sample:\n" + "\n".join("    " + line for line in sample_excerpt.splitlines()))
        return scene, "\n".join(details), elapsed

    if proc.returncode != 0:
        msg = f"FAIL: {scene} did not render (exit {proc.returncode})"
        if stderr_text:
            msg += f": {stderr_text}"
        return scene, msg, elapsed

    if not png_path.exists() or png_path.stat().st_size == 0:
        return scene, f"FAIL: {scene} rendered nothing", elapsed

    if "with horizontal overflow: 0" not in rendered:
        return scene, f"FAIL: {scene} overflows: {rendered.strip()}", elapsed

    if scene in table_floors:
        floor = table_floors[scene]
        match = TABLE_ROW_RE.search(rendered)
        rows = int(match.group(1)) if match else 0
        if rows < floor:
            table_line = next(
                (line for line in rendered.splitlines() if line.startswith("Longest scrolling table")),
                "no scrolling list",
            )
            return (
                scene,
                f"FAIL: {scene} is a table's scene (scripts/table-scenes.txt), "
                f"but its list is not {floor} rows or more and taller than its card: {table_line}",
                elapsed,
            )

    return scene, None, elapsed


def run_all(
    binary: str,
    out_dir: pathlib.Path,
    scenes: list[str],
    jobs: int,
    timeout: float,
    table_floors: dict[str, int],
    capture_sample: bool = True,
) -> list[str]:
    failures: list[str] = []
    with concurrent.futures.ThreadPoolExecutor(max_workers=max(1, jobs)) as pool:
        futures = [
            pool.submit(render_one, binary, out_dir, scene, timeout, table_floors, capture_sample)
            for scene in scenes
        ]
        for future in concurrent.futures.as_completed(futures):
            _, error, _ = future.result()
            if error is not None:
                failures.append(error)
    return sorted(failures)


def self_test() -> int:
    with tempfile.TemporaryDirectory(prefix="render-scenes-test-") as tmp:
        root = pathlib.Path(tmp)
        table_file = root / "table-scenes.txt"
        table_file.write_text(
            "# comment\nView.swift table-ok 15  # reason\nView.swift table-short\n",
            encoding="utf-8",
        )
        floors = parse_table_scenes(table_file)
        assert floors == {"table-ok": 15, "table-short": 60}, floors

        fake = root / "fake-tiny.sh"
        fake.write_text(
            "#!/bin/bash\n"
            "out=\"$2\"; scene=\"$3\"\n"
            "case \"$scene\" in\n"
            "  ok)\n"
            "    printf 'png' > \"$out\"\n"
            "    printf 'Scroll views: 1, with horizontal overflow: 0\\nLongest scrolling table: 0 rows; taller than its card: no\\n'\n"
            "    ;;\n"
            "  table-ok)\n"
            "    printf 'png' > \"$out\"\n"
            "    printf 'Scroll views: 1, with horizontal overflow: 0\\nLongest scrolling table: 18 rows; taller than its card: yes\\n'\n"
            "    ;;\n"
            "  table-short)\n"
            "    printf 'png' > \"$out\"\n"
            "    printf 'Scroll views: 1, with horizontal overflow: 0\\nLongest scrolling table: 12 rows; taller than its card: yes\\n'\n"
            "    ;;\n"
            "  overflow)\n"
            "    printf 'png' > \"$out\"\n"
            "    printf 'Scroll views: 1, with horizontal overflow: 1\\n'\n"
            "    ;;\n"
            "  empty)\n"
            "    printf 'Scroll views: 1, with horizontal overflow: 0\\n'\n"
            "    ;;\n"
            "  hang)\n"
            "    printf 'png' > \"$out\"\n"
            "    printf 'Scroll views: 1, with horizontal overflow: 0\\n'\n"
            "    sleep 30\n"
            "    ;;\n"
            "esac\n",
            encoding="utf-8",
        )
        fake.chmod(0o755)

        pass_dir = root / "pass"
        pass_dir.mkdir()
        failures = run_all(str(fake), pass_dir, ["ok", "table-ok"], jobs=2, timeout=5, table_floors=floors, capture_sample=False)
        assert failures == [], failures
        assert (pass_dir / "ok.scene.txt").exists() and (pass_dir / "table-ok.scene.txt").exists()

        fail_dir = root / "fail"
        fail_dir.mkdir()
        failures = run_all(
            str(fake),
            fail_dir,
            ["hang", "overflow", "table-short", "empty"],
            jobs=4,
            timeout=0.4,
            table_floors=floors,
            capture_sample=False,
        )
        assert len(failures) == 4, failures
        assert any("hang timed out" in f and "png: 3 bytes" in f for f in failures), failures
        assert any("overflow overflows:" in f for f in failures), failures
        assert any("table-short is a table's scene" in f for f in failures), failures
        assert any("empty rendered nothing" in f for f in failures), failures

    print("PASS: render-scenes.py self-test (parallel pass, timeout + kill, overflow, table floor, empty output)")
    return 0


def main(argv: list[str]) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--binary")
    parser.add_argument("--out-dir")
    parser.add_argument("--table-scenes")
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--timeout", type=float, default=120.0)
    parser.add_argument("scenes", nargs="*")
    args = parser.parse_args(argv)

    if args.self_test:
        return self_test()
    if not args.binary or not args.out_dir or not args.scenes:
        parser.error("--binary, --out-dir and at least one scene are required")

    table_floors = parse_table_scenes(pathlib.Path(args.table_scenes)) if args.table_scenes else {}
    failures = run_all(args.binary, pathlib.Path(args.out_dir), args.scenes, args.jobs, args.timeout, table_floors)
    for failure in failures:
        print(failure, file=sys.stderr)
    return 1 if failures else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
