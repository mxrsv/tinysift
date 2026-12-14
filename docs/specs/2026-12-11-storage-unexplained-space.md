# Storage says how much of the home folder no page explains

Started: 2026-12-11 · Owner: maintainer · Repos: tinysift-core (`crates/tiny-core`, `crates/tiny-ffi`, `macos/`)

## Goal

After a disk measurement, Storage shows one figure, **Not explained**: the space in the home folder that no TinySift page accounts
for, with the largest folders behind it. Every Mac then reports its own coverage gaps, and the maintainer learns which gaps are
common from what users copy into an issue, instead of from an audit of one machine.

Why: a hand audit of the maintainer's Mac on 2026-12-11 found about 93 GB that no page could act on or explain (a virtual machine
in an uninstalled app's container, recordings under `~/Library/Application Support`, build output outside the named project roots).
Each cause was a rule that names folders (`PROJECT_ROOTS` and `AGENT_ROOTS` in
[`providers/mod.rs`](../../crates/tiny-core/src/clean/providers/mod.rs), the `Library` skip in
[`large_files/discovery.rs`](../../crates/tiny-core/src/clean/large_files/discovery.rs)). Adding the folders that one Mac has does
not help the next Mac. The app has to measure its own blind spot.

## Scope

- Core: every folder of the home that the [disk measurement](../../crates/tiny-core/src/disk_breakdown.rs) walks is put in exactly
  one of three classes: **claimed** (a page lists or can act on it), **recognised** (the app knows what it is and leaves it alone)
  or **not explained**. The measurement returns the three totals and the largest not-explained folders.
- FFI: the three totals and the folder list travel with the disk breakdown record.
- App: Storage shows the Not explained figure and its folders, each with Reveal in Finder, and one **Copy** that puts a text
  summary on the clipboard.

## Out of scope

- Cleaning anything. The figure and its list are read-only.
- New discovery rules for any page (finding build output by its manifest anywhere in the home, user files under `~/Library`,
  leftovers in `Containers`). The figure exists to tell which of those to build first; each is its own spec.
- Space outside the home folder. It stays in Storage's groups as today.
- Sending anything from the app. No server, no telemetry, no setting for it.
- Where the figure sits and how it looks: decided on a mock ([DESIGN.md](../../DESIGN.md)), not here.

## Decisions

| ID | Owner's decision (confirmed, in English) | Requirement | Acceptance check |
| --- | --- | --- | --- |
| UX1 | The app reports its own coverage gap on every Mac; coverage is not fixed by adding the folders one Mac happens to have (owner, 2026-12-11). | Storage shows a Not explained figure from the same measurement as its other figures. | AC1, AC5 |
| UX2 | What the app recognises and deliberately leaves alone does not count as not explained (owner, 2026-12-11). | A recognised folder (the Photos library, an installed app's own data, iCloud's state) is counted in its own total and never in Not explained. | AC2 |
| UX3 | Nothing leaves the Mac by itself; the user copies a summary and pastes it where they choose (owner, 2026-12-11). | One Copy action writes the summary to the clipboard. The app makes no network request for it. | AC4 |
| UX4 | The figure covers the home folder only, `~/Library` included (owner, 2026-12-11). | Space outside the home is in none of the three totals. | AC3 |

## Inferred, not decided

| Line | Source |
| --- | --- |
| A folder is classed by rule, from its path and what sits beside it, not from other pages' last scan results; the figure is the same whether or not Smart Clean, Projects or Large Files were ever scanned. | Pages scan independently (spec 2026-12-10-independent-page-scans), agent |
| A page's claim is declared by the code that owns the page's rule (a cleanup provider, Large Files' walk, Duplicates' walk), so a new category claims its folders without a second list to keep in step. | `CleanProvider` in `providers/mod.rs`, agent |
| A folder that is partly claimed is split: only its unclaimed part counts, and the list names the largest folders that are not explained as a whole. | `omitted_*` and `smaller_*` already fold small entries, agent |
| A category that is not scanned because its app is running still claims its folders. | `CategoryOutcome::AppRunning` in `clean/discover.rs`, agent |
| The copied summary holds paths with the home written as `~`, sizes, and the three totals; no file names inside a folder and no file contents. It is separate from Report a Problem, whose Mac info still holds no paths. | [desktop guide](../user/desktop.md#reporting-a-problem), agent |
| The list keeps at most 20 folders; the rest are summed in one line. | Agent |
| The term is **Not explained**, distinct from **Not measured** (space the walk could not read); the glossary gets it in the commit that builds this. | [glossary](../internals/glossary.md), agent |

## Behavior and error cases

- The three totals add up to the home folder's measured size. A clone or hard link shared by two classes is counted once, credited
  in the order claimed, recognised, not explained.
- A folder the walk could not read stays under Not measured and is in none of the three totals.
- A measurement that was stopped or failed shows the previous finished result, the Not explained figure included.
- A result saved by an older version has no classes: Storage shows no Not explained figure until the next measurement, never a zero.
- Nothing in the list can be ticked, moved or deleted from it.
- Copy with an empty list copies the totals alone.

## Acceptance criteria

1. Core test on a fixture home: claimed + recognised + not explained = the measured size of the home, and no folder is in two classes.
2. Core test: a fixture Photos library and an installed app's data folder are recognised; an unknown folder is not explained.
3. Core test: a folder outside the fixture home changes none of the three totals.
4. App logic test: Copy produces the summary text with `~` paths and sizes, and the action starts no network request.
5. Core test: the classes are the same with and without a prior Clean scan in the session.
6. `cargo test --workspace --all-targets --locked` and `scripts/test-native.sh --quick` pass.

## Status

- 2026-12-11: spec written from the owner's answers (UX1–UX4). Nothing built. Next: a mock of the figure in Storage, then the
  release-switch question before the first `macos/` pull request.
