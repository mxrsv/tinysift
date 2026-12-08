# Every page reads whole in the portrait window

Started: 2026-12-08 · Owner: maintainer · Repos: tinysift-core → this checkout (`macos/`); audit renders and mock outside git at
`~/scratch/tinysift-core/2026-12-08-portrait-pages/` (`renders/<size>/<scene>.png`, `sheets/<scene>.png` with the three sizes side by
side, `mock.html`, `render.sh`)

## Goal

Someone who opens TinySift in the mildly portrait window the [Overview spec](2026-12-08-overview-dashboard.md) set (D10: 880 × 920 by
default, 740 × 600 minimum, width capped at 1120) reads every page whole: no process, file, project or profile name cut to a few
letters, no card or button pushed past the window's edge, nothing overlapping. Only then does the portrait window reach anyone.

## Scope

- Every page of the main window at 740 × 600, 880 × 920 and 1024 × 665: Overview, CPU, Memory, Agents, Storage (and Applications), Large Files, Duplicates, Projects, Browsers, Smart Clean (and its Review modal), Login Items, and the
  detail panels and modals they open.
- One layout rule per page kind: tables, two-column pages, right detail panels, modals.
- Why the window opened 1095 wide instead of 880 on the maintainer's Mac.
- When the portrait window policy (`WindowPolicySwitch`, `WindowPolicy.version`) turns on.

## Out of scope

- Overview: it already stacks one column under 600 pt of content (Overview spec D10) and passes at all three sizes.
- Settings: its own window (800 × 570 default, 720 × 500 minimum, `SettingsView`), untouched by the main window's policy; its
  renders pass at all three sizes anyway.
- The menu bar popover, the sidebar's own layout (it scrolls when the window is short), light appearance (look v2 is dark only).
- Any change to what a page shows: this spec moves and drops columns and cards only for room; data, words and actions stay.
- Agent worktrees: off in every build since 2026-12-06 (`AgentWorktreesSwitch.built = false`, moving to Projects); its
  `agents-worktrees` scene was rendered (it overflows at every size) but is not a page anyone sees, so it is not in the table below.

## Audit: what breaks (2026-12-08, commit be44512)

Offscreen scene renders (`scripts/snapshot-native.sh` scenes run directly from `TinySift Dev.app` with `TINY_SNAPSHOT_SIZE`; never the
running app). Window scenes draw the whole window at the size; Agents and Smart Clean scenes draw the page alone, so they were given the
page's room beside the 212 pt opening sidebar (window − 222 wide, window − 20 tall: 518 × 580, 658 × 900, 802 × 645), as was
Applications (`storage-apps`). Content width beside the sidebar is window − 222: 518, 658 and 802 pt. Renders are renders, not the
running app (AGENTS.md native rules); the real-window check is AC1.

Render path for every cell: `~/scratch/tinysift-core/2026-12-08-portrait-pages/renders/<size>/<scene>.png`; the three sizes side by
side: `sheets/<scene>.png`. "Pass" means nothing is cut to fewer than about ten characters, nothing overlaps and nothing crosses the
window's edge.

| Page | Scenes | 740 × 600 | 880 × 920 (default) | 1024 × 665 |
| --- | --- | --- | --- | --- |
| Overview | `overview-dashboard`, `overview-dashboard-worst` | Pass (one column) | Pass | Pass |
| CPU | `cpu`, `cpu-worst`, `cpu-partial` | **Breaks**: names cut to 1–3 letters and drawn under the figures; Breakdown and Top by CPU cut at the window's edge; the table's tabs shrink to an empty pill | **Breaks**: names cut to `Vis…`, `G…`; tabs read `…`; the right column is 200 pt | Pass (Top by CPU cuts `Visual St…`) |
| Memory | `memory`, `memory-worst`, `memory-partial` | **Breaks**: names gone (only `7 processes`); Memory by Application shows only `Other` blocks; `Age…`, `mac…` in Breakdown | **Breaks**: names cut to `Visual Studi…`, `Google Chr…`; tabs read `…` | Pass |
| Agents | `agents`, `agents-worst` | **Breaks**: three limit tiles across, titles cut to `Liv…`, `C`, `…` | **Breaks**: tile titles cut to `Live sessi…`, `Claude…` | Pass |
| Agents session panel | `agents-panel-session` | **Breaks**: the panel pushes the page (DESIGN.md, 2026-12-06); page and panel together are wider than the window and cut on both edges; `Copy path` and `Quit` cut | **Breaks**: same | **Breaks**: same |
| Storage | `storage`, `storage-worst`, `storage-disk-worst`, `storage-level-folder` | Pass (long folder names cut in the middle) | Pass | Pass |
| Applications | `storage-apps` (page width) | **Breaks**: Last Used dropped; rows with `Update` keep one letter (`G`, `V`, `Di…`) | **Breaks**: rows with `Update` lose the name entirely | Pass |
| Large Files | `large-files`, `large-files-worst`, `large-files-panel`, `large-files-modal` | Pass (toolbar `2 pi…`, names cut in the middle; panel and modal fit) | Pass | Pass |
| Duplicates | `duplicates`, `duplicates-worst-1024`, `duplicates-modal` | **Breaks**: rows wider than the page: sizes cut (`412,`), check marks and chevrons gone; filters wrap to two lines | Pass | Pass |
| Projects | `projects`, `projects-worst-1024`, `projects-modal` | **Breaks**: names cut to 2 letters (`pa…`, `ge…`) | Pass | Pass |
| Browsers | `browsers-ready`, `browsers-worst`, `browsers-panel`, `browsers-tabs-worst` | **Breaks**: profile names cut to one letter; the column head reads `P` | Pass | Pass |
| Smart Clean | `smart-clean-results`, `smart-clean-worst` (page width) | **Breaks**: Scan automatically column covers the Clean button (`Clean 96,76 G`) and `Free now`; names `Packa…` | Minor: `20 of 20 categor…`, `Free now` touches the right column | Pass |
| Smart Clean done | `smart-clean-done` (page width) | **Breaks**: Left to clean list overlaps the freed figure and its bar | Pass (Scan automatically below the list) | Pass |
| Smart Clean Review | `smart-clean-review`, `smart-clean-review-1024` | Pass | Pass | Pass |
| Login Items | `login-items`, `login-items-worst` | Pass (paths cut in the middle) | Pass | Pass |
| Detail panels | `cpu-partial`, `large-files-panel`, `browsers-panel`, `browsers-tabs-worst` | Pass (the 400 pt panel covers most of the page) | Pass | Pass |
| Settings (own window) | `settings-panes`, `settings-general`, `settings-agents`, `settings-clean` | Pass | Pass | Pass |

Not rendered: `storage-apps-long` fails at 658 × 900 with `NewLookRealFixture.Failure` (the scene's fixture, not the layout); it
rendered at 518 and 802 wide.

Root causes in code:

- Tables give the name what is left: `LookTableLayout` keeps the main column at least `minimumMain` (136 pt) plus `lastWidth` (84 pt)
  and sets `nameWidth = max(0, free - main)`, so the name falls to zero first (`LookTableRows.swift`). Projects, Browsers, Duplicates
  and Applications size their columns the same way: fixed figure, bar and status columns, the name last.
- Two-column pages split by fixed shares regardless of width: `LookLanePage` 2.11 : 1 (CPU) and 1.743 : 1 (Memory) through
  `LookColumns`; Smart Clean keeps a fixed right column for Scan automatically.
- Agents' panels push the page by design (DESIGN.md "The Agents page's repo panel pushes the page", 2026-12-06): the 360 pt repo panel
  and the 400 pt session panel pad the page, and in a portrait window the page left beside them is narrower than its own cards.
- Table tabs shrink instead of folding: `LookTable` narrows the All / Apps / Agents / macOS segment until it reads `…` (880) or nothing
  (740).
- Card grids with a fixed column count: Agents' limit tiles stay three across.
- The default window leaves 658 pt of content (550 pt with a 320 pt sidebar): in portrait the narrow layout is the common case, not
  the edge case.

## Why the window opened 1095 wide

- Ruled out: a page forcing the width. Every window scene at 880 × 920 reports a minimum and an ideal width of 740 pt (the window's own
  floor) when measured offscreen with `NSHostingController.sizeThatFits` and `fittingSize` (a throwaway probe, not committed); no page
  asks for more, so SwiftUI does not grow the window.
- The mechanism that fits: the dev app keeps one defaults domain (`com.mxrsv.tiny.dev`) for every dev build on the Mac, from any branch
  or worktree, with the policy switch on or off. Once `windowPolicyVersion` = 1 is stored, `WindowPolicy.frame` keeps any saved frame up
  to 1120 pt wide. A build with the switch off uses the earlier sizes (minimum 1024, default 1440) and saves its own frame, so the next
  switch-on launch reopens at that width (capped at 1120), not at 880 × 920. The maintainer's Mac holds exactly that state now:
  `windowPolicyVersion = 1`, `NSWindow Frame processes` = 1211 × 787 (saved by a switch-off build), sidebar 282 pt.
- Not confirmed: which run saved the 1095 × 920 frame; nothing logs it. AC6 reproduces the mechanism in a logic test and checks the
  real window after the version bump.
- Consequence: the turn-on must bump `WindowPolicy.version` (1 → 2) so every saved frame is dropped once, and a dev build with the switch
  off must not leave a frame the policy then keeps (see "Inferred, not decided").

## Decisions

| ID | Owner's decision (confirmed, in English) | Requirement | Acceptance check |
| --- | --- | --- | --- |
| D1 | The portrait window work is its own track; the window policy stays off until every page passes (owner command, 2026-12-08). | `WindowPolicySwitch` stays off in every build until AC1–AC5 pass; the change that turns it on bumps `WindowPolicy.version`. | AC1, AC6 |

## Inferred, not decided

| Line | Source |
| --- | --- |
| A two-column page keeps its right column while its table still gives the name 160 pt with every column beside a right column of at least 230 pt; the switch is per page (about 712 pt of content on CPU, 636 on Memory, 570 on Smart Clean). Overview keeps its own 600 pt. | Audit, mock review: one number would stack Smart Clean at 880 where its two columns still read |
| A table's name column never draws under 160 pt; other columns give way first. The Agents Sessions list keeps its own rule (name ≥ 120, Status ≥ 132, CPU · idle and RAM step aside under a 580 pt well, `LookAgentsSummary`). | Audit: names read whole from about 160 pt (`Visual Studio Code`, `Google Chrome`); DESIGN.md |
| CPU and Memory keep the table's own scroll and its 3–11 row height (`LookLaneLayout.tableHeight`) in every layout; whatever moves under the table is reached by scrolling the page. | DESIGN.md "Every list of rows in the window scrolls", mock review |
| Table tabs narrower than 420 pt fold into one menu button (`All ▾`), never shrink to `…`. | Audit, mock review |
| Applications' `Update` button counts as a column: it gives way before the name does. | Audit: rows with `Update` lose the name first |
| In two-line rows (option B), group rows (Duplicates' groups, Browsers' browsers) stay one line; only their child rows take the second line. | Mock review |
| CPU's, Memory's, Large Files' and Browsers' detail panels keep lying over the page (`statsDetailOverlay`, 400 pt). | Audit: overlay panels pass at every size |
| Modals keep today's sizes, capped at the window minus 48 pt each way, scrolling inside. | Audit: every modal passes at 740 × 600 |
| Agents' limit tiles fill columns of at least 240 pt (two across at the default window, one under 490 pt) instead of three. | Audit: three across cuts titles at 740 and 880 |
| A dev build with the switch off stores `windowPolicyVersion` = 0 when it saves a frame, so the next switch-on build opens at 880 × 920 once; release behaviour is unchanged (it turns on with the version bump). | Agent: cheap, dev builds only, reversible |
| Text cut in the middle (paths, long folder and file names) stays as it is: the start and the end both read. | Audit: Storage, Large Files and Login Items pass this way |

## Behavior and error cases

- Narrow is decided by the content's width, not the window's: a 320 pt sidebar at 740 leaves 410 pt, and the page takes its narrow
  layout there too. Widening the window or narrowing the sidebar brings the wide layout back without a jump in scroll position.
- A page longer than the window scrolls under its fixed toolbar (Overview spec D10); a table inside a card keeps its own scroll where it
  has one today (`LookTable.scrolls`).
- Nothing is removed for room that has no other way in: a column that drops shows its value in the row's detail panel or tooltip; a
  card that folds keeps every figure it had.
- Empty, loading, error and worst-case data follow the same rule as results; the worst-case scenes (`*-worst`, `*-worst-1024`) are the
  ones the acceptance renders use.

## Acceptance criteria

1. Real-window screenshots (`screencapture -l <window id>`, a fresh dev build with the policy on locally) of every page in the audit
   table at 740 × 600, 880 × 920, 1024 × 665, and 740 × 600 with a 320 pt sidebar, worst-case data: every cell passes the audit's
   "Pass" test, beside the picked mock preset.
2. The audit's scene renders, rerun with `render.sh`, pass at all three sizes; the sized scenes join `scripts/scenes.sh` so CI renders
   them.
3. A logic test of the table layout: at content widths 410, 518, 658 and 802 pt the name column is at least 160 pt, and the columns kept
   match the picked rule.
4. A logic test of the two-column switch for CPU, Memory and Smart Clean: wide exactly while the table keeps its name at 160 pt with
   every column beside the right column; and of the Agents panel rule picked in open question 3.
5. `scripts/test-native.sh --quick` passes, including the token, spacing and scene checks.
6. A logic test of the window policy: with `windowPolicyVersion` = 1 and a saved 1095 × 920 frame the window reopens 1095 wide (the
   bug), and after the bump to version 2 it opens at 880 × 920 once and keeps the user's frame afterwards; then one real-window launch on
   the maintainer's Mac opens at 880 × 920.

## Constraints

- Every size, gap and threshold is a named token (`Theme.LookSize`, `LookTableLayout`, `WindowLayout`); no typed number
  (`check-token-values.py`, `check-spacing.py`).
- Layout switches on width only; no page re-reads data or restarts sampling when it changes layout.
- The 2 s and 25 s ticks must not re-run the column choice (measure once per width change, as `LookOverviewDashboard` does).

## Open questions

1. **Two-column pages when narrow** (CPU, Memory, Smart Clean; the mock's first switch). A, recommended: the right column's cards
   move under the table, side by side (one under the other below about 532 pt); the table stays first and keeps its 3–11 rows; the
   page scrolls to reach the cards. Every card and line stays. B: fold. Breakdown folds into the Usage area as a stepped bar with its
   legend; Top by CPU and Memory by Application are dropped (both repeat the table's top rows, which open the same panel); Scan
   automatically becomes one line under the hero. Shorter pages, two cards gone in portrait.
2. **Tables when narrow** (every table; the mock's second switch). A, recommended: drop columns by priority so the name keeps 160 pt
   (CPU: Last 5 min, then the bar; Memory: the bar; Projects: the bar, then Last touched, which the project's modal still shows;
   Applications: `Update` to an icon, then Kind, then Last Used); a dropped value stays in the row's panel, modal or tooltip. B:
   two-line rows: the columns that do not fit move to a quiet line under the name. Every value stays in the row; rows grow from 40 to
   48 pt.
3. **Agents' panels in a narrow window** (the mock's third switch). The 2026-12-06 decision has the repo panel (360 pt) and the
   session panel (400 pt) push the page; in portrait the page left beside them is too narrow at every audited size. A, recommended:
   push while the page keeps 420 pt beside the panel (windows from about 1065 pt), lie over the page otherwise, as CPU's panel does.
   B: always lie over the page; the push goes.

## Status

- Done: audit renders of 43 scenes × 3 sizes (129 renders; Applications redone at page width); minimum and ideal widths measured for 9
  window scenes; this spec; mock with 5 pages × 3 two-column options × 3 table options × 4 Agents panel states × 2 data sets × 2 sidebars × 3
  sizes (`check-mock-shell.sh` → ✅ 720 combinations).
- 2026-12-08: one `mock-review` (read-only reviewer, 20 findings). Placed: Worktrees removed from the mock and the audit table (not
  built); the Agents panel push became open question 3 instead of a settled overlay; the two-column switch became per page and option A
  now keeps the table first; the mock's rows, bars, toolbars, Smart Clean and Projects heads, Agents' warning card and tiles redrawn
  to match the app; tabs, `Update`, group rows and missing states added to the mock's `notShown` and to "Inferred, not decided".
- Remaining: the maintainer's picks on open questions 1–3; then the build (tables, two-column pages, Agents panels and tiles), AC1–AC6,
  and the change that turns the policy on.
- Checkout / branch / PR: `docs/portrait-pages-spec`, [#75](https://github.com/mxrsv/tinysift/pull/75); spec only, no app code.
- Checks run: `TINY_SNAPSHOT_SIZE=<size> Tiny --snapshot` for every audit scene (`render.sh`, 1 scene fixture failure noted above);
  `check-mock-shell.sh mock.html` → ✅ 720 combinations.
- Blockers: the maintainer's picks.

/goal Every page in the audit table passes at 740 × 600, 880 × 920 and 1024 × 665 in real-window screenshots, the table and
two-column logic tests pass, `scripts/test-native.sh --quick` passes, and the policy turns on with `WindowPolicy.version` bumped.
