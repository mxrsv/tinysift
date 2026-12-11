# Each Clean page scans on its own: Smart Clean, Projects and Browsers never wait on or show each other's scans

Started: 2026-12-10 · Owner: maintainer · Repos: tinysift-core (`crates/tiny-ffi`, `macos/`)

## Goal

A scan pressed on Projects or Browsers runs on its own, beside a Smart Clean scan, and only its own sidebar row shows the spinner.
Today both pages borrow Smart Clean's one Clean scan (`ProjectsState.scan` calls `clean.scan(categoryIDs:)`), so a Projects scan
spins the Smart Clean row ([AppStateJobs.swift](../../macos/Sources/Tiny/AppStateJobs.swift) `sidebarJobs`), and a Projects scan
pressed while Smart Clean scans queues behind it ("Waiting for the scan or Clean that runs…").

## Scope

- Core: Clean discovery gets one result slot and one scan-gate bit per page (`Scope` in `clean.rs`, `ScanSlot` in `session.rs`),
  following the existing Home / Folder split (FS10).
- FFI: the discover call names its page; preview and remove resolve candidate IDs to the slot that found them (as Home / Folder do).
- App: Projects and Browsers own their scan state and their ticks; `sidebarJobs` reads each page's own scan.

## Out of scope

- Writes: Clean, Move to Trash, Kept rules, uninstall and brew stay exclusive and still wait for every running scan (PS rules,
  2026-11-14). Option (c) of the parallel-scans spec (delete without waiting) stays deferred.
- Storage, Large Files, Duplicates, Apps: already have their own slots.

## Decisions

| ID | Owner's decision (confirmed, in English) | Requirement | Acceptance check |
| --- | --- | --- | --- |
| IS1 | Every page's scan runs independently of every other page's; no page's scan waits on or shows as another's (owner, 2026-12-10). | Smart Clean, Projects and Browsers each hold their own Clean scan slot and result slot; a scan on one never queues behind, cancels or replaces another's. | AC1, AC2 |
| IS2 | Writes still wait for running scans (owner picked "split scans, deletes still wait", 2026-12-10). | A Clean or Trash from any page keeps today's exclusive write gate. | AC3 |
| IS3 | Ticks are separate per page (owner, 2026-12-10). | Ticking on Projects does not change Smart Clean's selection, and the reverse; each page's Clean removes only its own ticks. | AC4 |

## Inferred, not decided

| Line | Source |
| --- | --- |
| Smart Clean's full scan still covers the build-output and browser categories, so the same folder can appear in Smart Clean and in Projects at once; whichever page cleans first wins, and the other page's preview refuses the gone item as today ("discovery was replaced; scan again" becomes "already removed"). | clean.rs preview checks, agent |
| The Smart Clean row's spinner shows only Smart Clean's own scan; the `browsers.ownsCleanScan` exception is deleted. | AppStateJobs.swift, agent |
| The Projects row gets a running mark like the other Clean rows. | SidebarJobs.swift, agent |
| The Browsers page shows only its own scan's cache figures: a Smart Clean scan no longer fills or refreshes them. | IS1, agent |
| Kept rules stay one shared set in core; a page reads the rules' view of its own candidates when it next reads protection. | clean.rs, agent |

## Behavior and error cases

- Smart Clean scanning + Projects Scan pressed: both run; Smart Clean row and Projects row each spin; neither page says "Waiting".
- Stop on one page cancels only that page's scan.
- A write pressed while any scan runs waits as today and says which scan it waits for.
- An item removed by one page's Clean disappears from the other page's list on its next read; a preview holding it is refused, never removes a different path.

## Acceptance criteria

1. Core test: Clean discovery for two pages runs concurrently without `Busy`, and each keeps its own results.
2. App logic test of `sidebarJobs`: a Projects scan marks only the Projects row; a Smart Clean scan only the Smart Clean row; a Browsers scan only the Browsers row.
3. Core test: a remove while any page's scan runs is refused or waits exactly as today.
4. App logic test: ticks set on Projects leave Smart Clean's selection unchanged, and the reverse.
5. `cargo test -p tiny-ffi` and `scripts/test-native.sh --quick` pass.

## Status

- 2026-12-10: built on branch `feat/independent-page-scans` (worktree `.claude/worktrees/independent-scans`).
  - Core: `CleanScope::Projects` / `Browsers` result slots, `ScanSlot::CleanProjects` / `CleanBrowsers`, FFI `clean_discover_page`,
    `clean_page_protection`, `clean_page_unkeep`; `clean_projects` reads the Projects slot (its `in_folder` flag is gone).
  - App: `CleanPageEngine` and `AppState.pageClean` give Projects and Browsers their own `CleanState`; the Projects queue and "Waiting"
    copy and Browsers' `ownsCleanScan` / `categoriesScanElsewhere` are deleted; `RunningScan.projects` added; the Projects row shows
    its own scan and Clean.
  - Checks: `cargo fmt --all --check`, `cargo clippy --workspace --all-targets --locked -- -D warnings`, `cargo test --workspace
    --all-targets --locked` (new `clean::tests::pages`, AC1, AC3), `scripts/test-native.sh --quick` (new `ParallelScansTests`
    `eachCleanPageScansOnItsOwnRow` AC2 and `eachCleanPageKeepsItsOwnTicks` AC4; `ProjectsPageTests` wait-for-Smart-Clean checks
    replaced by run-at-once checks, since IS1 reverses that behavior).
- Build review (read-only reviewer, 2026-12-10), confirmed findings fixed:
  - A run on one state left the others' figures high (IDs differ per slot): each state now reports the paths its run removed
    (`CleanState.removedPaths`), and every other Clean state drops its candidates at or inside them (`removedElsewhere`,
    `AppState.shareRemovals`). Check: `eachCleanPageKeepsItsOwnTicks` (a page's removal leaves Smart Clean's ticks and figures).
  - Browsers' Stop now stops the page's own Clean scan too; the `browsers-scanning` scene no longer cancels Smart Clean's idle state
    (it hung).
  - A rule write drops every slot's preview, the pages' included; `clean_goal` matches the Projects result by path.
  - Open hypothesis: the unselected-Review exclusion sees only its own slot; settle by listing Review categories whose paths can sit
    under a page's folders.
- Merged as #86 (`de4b0fb`, 2026-12-10).
- `/code-review` of #86 (2026-12-11), fixed on `fix/page-scans-review`:
  - A scheduled scan and the background Homebrew check saw only Smart Clean's ticks and confirmation; they now wait for any Clean
    state's (`CleanState.holdsUser`).
  - A Kept rule written on one state now makes the others read the rules again (`CleanState.rulesChanged`, `AppState.shareWrites`).
  - Stop on a first Projects scan read as "Could not read your projects"; it now goes back to idle, and Stop also reaches the
    grouping's git reads.
  - Projects rows and totals drop folders another state's run removed (`ProjectsModel.without`).
  - The unused queue waiter (`queuedScanStart`) is deleted; tests tightened (Stop asserts Projects stopped, the original Smart Clean
    preview still runs after page scans, a rooted page scan is refused, `clean_goal`'s fixture matches by the real path).
  - Checks: `cargo test --workspace --all-targets --locked`, `cargo clippy -D warnings`, `scripts/test-native.sh --quick` pass.
- Remaining: the owner's eye on the running app (Projects scan while Smart Clean scans).

/goal Build docs/specs/2026-12-10-independent-page-scans.md: per-page Clean scan slots in core, own scan state and ticks for Projects and Browsers, AC1 to AC5 passing.
