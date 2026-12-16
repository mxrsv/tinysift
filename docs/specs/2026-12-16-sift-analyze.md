# `sift analyze` shows what takes the space in a folder

Started: 2026-12-16 · Owner: mxrsv · Repos: tinysift-core → `.claude/worktrees/sift-analyze`

## Goal

A CLI user sees which folders and files take the most disk space, in one read-only command,
measured by the same engine as the app's Storage folder scan
([`space_lens`](../../crates/tiny-core/src/space_lens.rs)).

## Scope

- New command `sift analyze [PATH] [--limit N] [--json]`, its tests and user guide.

## Out of scope

- A TUI page, interactive drill-down, any removal, and the whole-disk group breakdown.
- Changes to core, the FFI or the app.

## Decisions

| ID | Owner's decision (confirmed, in English) | Requirement | Acceptance check |
| --- | --- | --- | --- |
| D1 | Approved "write a short spec for `sift analyze`, then build it" after "CLI only, the app already has this" | CLI command only, over the existing engine, read-only | AC1, AC2 |

## Inferred, not decided

| Line | Source |
| --- | --- |
| `PATH` defaults to the home folder; `--limit` defaults to 20 and stops at 100 | agent's choice; 100 is the engine's child cap |
| An unreadable subfolder marks sizes as lower bounds and the command still succeeds, unlike `sift scan` | app convention: Storage shows partial sizes, and a home folder nearly always has protected folders |
| JSON keys are snake_case | `sift scan --json` |

## Behavior and error cases

- Items are sorted largest first. What `--limit` or the engine cap leaves out is one "smaller items" total.
- A size with something unread below it is printed as `≥ size`, and a note says how many paths could not be read.
- A missing path, a file, a path with `..` or through a symlink, or an unreadable root fails with nothing on stdout.
- Control characters in file names never reach the terminal in text output.
- Progress goes to stderr, and only when stderr is a terminal.

## Acceptance criteria

1. `cargo test -p tinysift --test analyze_smoke --locked` passes.
2. The repository checks listed in [AGENTS.md](../../AGENTS.md#map) pass.

## Status

- Done: command, unit and smoke tests, user guide, README entry.
- Remaining: none in this scope. It reaches users with the next CLI release.
- Checkout / branch / PR: `.claude/worktrees/sift-analyze` / `feat/sift-analyze`.
- Checks run (2026-12-16): `check-deletion-calls.py`, `cargo fmt --all --check`, `cargo test --workspace --all-targets --locked`, `cargo clippy --workspace --all-targets --locked -- -D warnings`, `scripts/test-native.sh --quick`, `export-site-metadata.mjs --check` → pass.
- Blockers: none.
