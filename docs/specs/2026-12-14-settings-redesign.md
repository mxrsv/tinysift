# Settings looks like the board and reaches deeper

Started: 2026-12-14 · Owner: maintainer · Repos: tinysift-core (`macos/`, and `crates/tiny-core` + `crates/tiny-ffi` for S8)

## Goal

Settings is redesigned in the board's look and gains options that today are hardcoded: deeper Alerts and Monitor controls,
automatic scans in Settings, search, export and import, the Claude usage switch, and three cleanup options from the Rust
core. A person can tune what TinySift watches, warns about and scans without losing any safety rule. Settings ships with
the board, behind the same switch, and is part of the board's cut-over.

This is a child of the master spec [The main window is a board of live tiles](2026-12-13-widget-board.md). The master spec
keeps the board, the switch and the cut-over; this spec owns Settings. Where they meet, the master spec's decisions win.

## Scope

- The Settings window in the board's look: sidebar, pages, rows, controls, in the dark appearance.
- New options listed in [Decisions](#decisions) S3 to S8 and S11, and where each lives.
- Search in Settings, export and import.
- Three core options (S8), with their FFI parameters and core tests.
- The Stitch renders of every Settings page before its build (S13).

## Out of scope

- The light appearance and the Settings window's own Liquid Glass look: designed with the board's (master D62, D65).
- Deeper Agents options other than S11 (idle threshold, custom agents), the board and popover options (tile counts, popover
  cards), and the privacy options (Homebrew index refresh, "never ask" for the star and the close notice) (S12).
- Cleanup thresholds that are safety margins (S9) and every rule in [Never a setting](#never-a-setting).
- The `sift` CLI: no new flag mirrors S8 in this spec.

## Decisions

All decisions are the owner's, 2026-12-14, in chat, unless dated otherwise. S14 to S18 are Q1 to Q5, settled the same day by "follow the recommendations".

| ID | Owner's decision (confirmed, in English) | Requirement | Acceptance check |
| --- | --- | --- | --- |
| S1 | "Follow the board, keep the sidebar." Settings takes the board's colours, layers and type; it keeps a left sidebar like System Settings, because nine and more sections need navigation. Dark first. | Settings draws `Theme.Look.Board` tokens; a sidebar lists the sections; no light appearance in this spec. | AC2, AC3 |
| S2 | Settings ships behind `WidgetBoardSwitch`, with the board: turning the board on turns the new Settings on; one cut-over. | With the switch off, Settings is unchanged. | AC1 |
| S3 | "Scan automatically" moves into Settings › Clean, with its level, and gains a custom interval. | Settings › Clean holds the schedule, hour, power rule and the `scheduledScan` alert level; choices include every day, every week, every 2 weeks and every month. | AC4 |
| S4 | Export and Import settings to a file. | Settings › General has Export… and Import…; see [Export and import](#export-and-import). | AC5 |
| S5 | Search in Settings. | A search field at the top of the sidebar; typing lists matching rows; choosing one opens its section and marks the row. | AC6 |
| S6 | Deeper Alerts: how long CPU stays high before the alert, how long normal before it re-arms, the CPU and disk warning (amber) levels, memory alerting at "warning" as well as "critical", and pausing all alerts or quiet hours. | Rows as listed in [Alerts](#alerts). | AC7 |
| S7 | Deeper Monitor: GB or GiB, the process list's default sort and tab, and keeping whole-machine history longer and across Quit. | Rows as listed in [Monitor](#monitor). | AC8 |
| S8 | Core options, the maintainer's recommendation accepted: project search folders, excluded folders for Large Files and Duplicates edited in the app, and hiding Smart Clean categories. | Each is an FFI parameter with core tests; see [Clean options from the core](#clean-options-from-the-core). | AC9 |
| S9 | Not offered, the maintainer's recommendation accepted: prune ages (Homebrew 30 d, Docker 168 h, Simulator runtimes 90 d, agent transcripts 14 d), categories ticked ahead, the installer, cloud-copy and duplicates size floors, the sleeping-project days, and the Browsers age labels. | None of these becomes a setting. | Review |
| S10 | Settings has its own spec, linked from the master spec, instead of growing the master spec, whose scope excludes FFI changes. | This file; the master spec points here and its cut-over waits for it. | n/a |
| S11 | Add a switch in Settings › Agents that turns off the request `ClaudeUsage` sends to `api.anthropic.com` (master D48). | On by default; off, no request is sent and Claude's limit comes from the status line only. Unblocks the Claude limit tile. | AC10 |
| S12 | Deeper Agents (beyond S11), Board and Popover, and Privacy options are not in this spec. | Out of scope. | n/a |
| S13 | Design in Stitch before building: each Settings page gets a render the owner approves, as the board's sheets do (master D20, D60), with this spec copied into Stitch's input first (master D43). | No page is built without its approved render. | AC3 |
| S14 | Q1, recommended answer taken: export includes Kept paths. | The export file carries the rules in `clean-protection/rules.json` ([`protection_store.rs`](../../crates/tiny-core/src/clean/protection_store.rs)). | AC5 |
| S15 | Q2, recommended answer taken: import adds Kept paths and never removes one; removing stays in Manage Rules. | Import merges rules; a rule already kept is left as it is. | AC5 |
| S16 | Q3, recommended answer taken: Monitor › Sidebar pages is dropped with the board; Edit Board's hide replaces it (master D64). | While `WidgetBoardSwitch` is on, Settings › Monitor has no Sidebar pages row. | AC1 |
| S17 | Q4 (master Q14), recommended answer taken: a scheduled scan does not run until the first-scan Full Disk Access question has been answered; Settings › Clean says so under the schedule. | `ScheduledScanRule` returns a waiting verdict while `asksBeforeScan` holds. | AC4 |
| S18 | Q5, recommended answer taken: an alert during quiet hours is dropped and its episode counts as fired, so nothing arrives in a burst when quiet hours end. | No notification is posted for an episode that fired in quiet hours. | AC7 |

## Inferred, not decided

| Line | Source |
| --- | --- |
| The new options ride `WidgetBoardSwitch` too, not only the new look: their rows are drawn in the new Settings. | Agent, from S2 |
| Settings' section order stays (General, Menu Bar, Monitor, Alerts, Agents, Clean, Permissions, Updates, About & Support). | Agent |
| The Look row (Default or Liquid Glass) stays in Settings › General. | Master D65 |
| Settings › Permissions stays; it is one of the two places that asks for Full Disk Access. | Master D33 |
| A Settings page is a scrolling column of board tiles used as cards (`#2A2A2C` on `#1C1C1E`), rows 6 pt apart as today. | Agent, from DESIGN.md's Settings rules (2026-11-20) and the Board section |

## Pages

Today's pages and their rows are described in the [desktop guide](../user/desktop.md#settings). This section lists only
what changes.

### General

- Export… and Import… (S4).
- The Look row stays (master D65).

### Monitor

| Row | Choices | Default | Today |
| --- | --- | --- | --- |
| Sizes | GB (decimal, as Finder) · GiB (binary) | GB | Storage uses `.file` (decimal), memory `.memory` (binary) ([`ResourceFormat.swift`](../../macos/Sources/Tiny/ResourceFormat.swift)); one choice makes them agree |
| Process list opens on | CPU · Memory · Name; Apps · Background | CPU; Apps | `AppState.sort = .cpu`, `ListTab` ([`AppState.swift`](../../macos/Sources/Tiny/AppState.swift)) |
| Keep history | 6 h · 24 h; switch "Keep after Quit" | 6 h; off | `MachineRecord.window` 6 h, memory only ([`MachineRecord.swift`](../../macos/Sources/Tiny/MachineRecord.swift)); `LookDayRecord` already keeps 24 h of minute samples on disk |
| Sidebar pages | removed while the switch is on | n/a | S16 |

### Alerts

| Row | Choices | Default | Today |
| --- | --- | --- | --- |
| CPU stays high for | 1 · 5 · 15 min | 5 min | `AlertEpisodes.cpuHold` ([`AlertEpisodes.swift`](../../macos/Sources/Tiny/AlertEpisodes.swift)); the title "CPU maxed out for 5 minutes" ([`Alerts.swift`](../../macos/Sources/Tiny/Alerts.swift)) must follow the choice |
| Alert again after normal for | 10 · 30 · 60 min | 10 min | `AlertEpisodes.normalFor` |
| CPU warning at | 50–89 % | 70 % | `Severity.cpuWarning` ([`Severity.swift`](../../macos/Sources/Tiny/Severity.swift)); must stay under the CPU `Alert at` level |
| Disk warning at | 70–94 % | 85 % | `Severity.diskWarning`; must stay under the disk `Alert at` level; the top-bar chip still follows `diskFull` only (master D45) |
| Memory alert at | Critical · Warning or critical | Critical | `AlertKind.memoryCritical` reads macOS's critical pressure only |
| All alerts | Pause switch; Quiet hours from–to | off; none | not present; macOS Focus is the only mute today |

### Agents

- **Ask Anthropic for Claude Code limits** (S11): on by default. Off: `ClaudeUsageClient` ([`ClaudeUsage.swift`](../../macos/Sources/Tiny/ClaudeUsage.swift),
  every 180 s) sends nothing, and the limit comes from the status-line step alone, or is not shown. The row says what is sent
  and to whom in one line.

### Clean

- **Scan automatically** (S3): moved from Smart Clean's card ([`ScanAutomaticallyCard.swift`](../../macos/Sources/Tiny/ScanAutomaticallyCard.swift)):
  schedule, hour, "only on power" and the `scheduledScan` alert level. `ScanSchedule` ([`ScheduledScan.swift`](../../macos/Sources/Tiny/ScheduledScan.swift))
  gains `daily` and `biweekly` beside `off`, `weekly`, `monthly`; due dates stay in calendar days.
- **Search for projects in** (S8): a folder list.
- **Leave out of Large Files and Duplicates** (S8): a folder list.
- **Smart Clean groups** (S8): a switch per group.
- Build output idle days, Use Trash for rebuilt items, cleaned total and Kept paths stay.

## Clean options from the core

| Option | Today | Change |
| --- | --- | --- |
| Project search folders | `PROJECT_ROOTS` = Documents, Projects, Code, Developer, Workspace under home ([`providers/mod.rs`](../../crates/tiny-core/src/clean/providers/mod.rs)); `AGENT_ROOTS` beside it | The defaults stay and can be switched off; the user adds folders. `FfiCleanOptions` gains a folder list. Agent roots stay fixed. |
| Excluded folders | `.tinyignore` in a scan root and `~` ([`scan/ignore.rs`](../../crates/tiny-core/src/scan/ignore.rs)), names and extensions only; honoured by Large Files and Duplicates | An app-owned list of folder paths, passed through the FFI and merged with `.tinyignore`. The app never edits the user's `.tinyignore`. |
| Hidden Smart Clean groups | `FfiCleanOptions.categories` already filters what a scan runs ([`records.rs`](../../crates/tiny-ffi/src/clean/records.rs)) | A hidden group is not scanned and not in Smart Clean's total; the Review sheet and the CLEAN strip say how many groups are hidden. |

Rules for all three:

- An added project folder must sit on the home volume and under the home folder, must not be a symlink, and is re-checked
  before every scan; one that fails is skipped and named, never followed.
- More folders only find more; every discovered path still takes its category's deletion route, consent and checks
  ([clean contract](../internals/clean.md), [deletion traps](../internals/traps.md#deletion)).
- An exclusion only removes paths from a listing; it never widens one.

## Never a setting

The fingerprint, home-volume and root re-checks before acting; symlink rules; the consent and session gate; the 7-day
build-output floor (`discover.rs`); the 100 MB Large Files floor (`Limits::with_size_filter`); the Trash-only routes;
the process termination blocklist; live-holder checks; skipping a delete confirmation. Why: each is a deletion safety
rule in [AGENTS.md](../../AGENTS.md#rules-that-protect-user-data-and-readings), not a preference.

## Export and import

- Export writes one JSON file with a format version: every `settings.*` value in `AppSettings.Key`
  ([`AppSettings.swift`](../../macos/Sources/Tiny/AppSettings.swift)), the alert levels, the schedule and the S8 lists.
- Never exported: Open at login, permissions, the global shortcut (another Mac may use it), update checks, the Claude
  Code status-line step, and any token or sign-in.
- Import first shows what would change, row by row, then applies on confirm. A value outside its choices is skipped and
  named. A file of a newer format version is refused with its reason.
- Kept paths are exported (S14); importing adds rules and never removes one (S15).

## Behavior and error cases

- Search matches row titles and their choices' words; no match says "No settings match"; Esc clears the field.
- A warning level at or above its critical level cannot be set; the stepper stops one below it.
- Changing Sizes changes every figure on screen at once; figures sent to tinysift.app stay bytes.
- Pause all alerts stops notifications, not the episodes: an episode that would have fired counts as fired.
- Hiding the last Smart Clean group is refused: Smart Clean always has a scan (master D58).
- An excluded or project folder that disappears stays in the list, marked missing, until removed.

## Build order

Each step is one or more pull requests behind `WidgetBoardSwitch`, with scenes and a full `scripts/test-native.sh` run.

1. **Spec into Stitch.** Copy this spec's pages into Stitch's input file (master D43); render the Settings shell and each
   page; the owner approves (S13).
2. **Shell.** The new Settings window: sidebar with search, page frame, row and card blocks in board tokens, every
   existing page redrawn as rendered.
3. **Swift options.** Monitor (S7), Alerts (S6), Agents (S11), Scan automatically in Clean (S3).
4. **Export and import** (S4).
5. **Core options** (S8): core and FFI first with tests, then the Clean rows. Run the `build-review` skill before its pull
   request, because it changes what discovery finds.

## Acceptance criteria

1. Logic test: with `WidgetBoardSwitch` off, Settings lists today's sections and draws today's look.
2. `python3 scripts/check-token-values.py` passes with no raised ceiling.
3. Scene renders of each Settings page beside its approved Stitch render, and a screenshot of the real Settings window
   (`screencapture -l`) after quitting old instances.
4. Logic tests for `ScheduledScanRule`: daily and every-2-weeks due dates in calendar days, across a daylight-saving change.
5. Logic tests: export then import on clean defaults gives the same values; excluded keys are absent from the file; a
   newer format version is refused; an out-of-range value is skipped and named.
6. Logic test: search for "disk" lists Disk warning, Startup disk almost full and Free disk; choosing a row opens its
   section.
7. Logic tests: `AlertEpisodes` with a 1- and 15-minute hold and a 30-minute re-arm; the CPU alert's title names the
   chosen time; a warning level cannot reach its critical level; Pause posts nothing.
8. Logic tests: GiB changes storage and memory figures together; the machine record kept after Quit reloads with its gaps.
9. Core tests: an added project folder is searched; a symlinked or off-home folder is refused; an excluded folder leaves
   Large Files and Duplicates; a hidden category is not scanned and not in the total. `build-review` with no open blocker.
10. Logic test: with the S11 switch off, `ClaudeUsageClient` sends no request.
11. AGENTS.md's done list passes: `python3 scripts/check-deletion-calls.py`, `cargo fmt --all --check`,
    `cargo test --workspace --all-targets --locked`, `cargo clippy --workspace --all-targets --locked -- -D warnings`,
    `scripts/test-native.sh` and `node scripts/export-site-metadata.mjs --check`.

## Constraints

- Swift owns presentation; S8's rules live in core. Fonts name `TypeScale` steps; colours, radii and opacities name tokens;
  no focus ring; `.mayCutOff()` on folder paths in S8's lists.
- An update never changes a value the user set (desktop guide); new options start at today's behavior.
- Reset all settings returns the new options to their defaults too, except the S8 folder lists (like Kept paths).

## Open questions

None. Q1 to Q5 became S14 to S18 on 2026-12-14.

## Status

- Done: 2026-12-14, spec written from the owner's answers in chat; master spec linked (Scope, D64, Status).
- 2026-12-14: Q1 to Q5 settled as S14 to S18.
- 2026-12-16: S11 moves ahead into the board's track C (master D128): its switch is built first in today's Settings › Agents while
  `WidgetBoardSwitch` is on, and this redesign redraws it. The renders (step 1) are drawn now, in their own session (master D131).
- Remaining: step 1 (Stitch renders) onward.
- Checkout / branch / PR: `.claude/worktrees/settings-redesign`, branch `docs/settings-redesign`, #132 merged; S14 to S18 in a follow-up pull request.
- Checks run: see the pull request.
- Blockers: none for step 1.
