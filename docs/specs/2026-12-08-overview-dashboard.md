# Overview reads as a busy card dashboard with Clean in the lead

Started: 2026-12-08 · Owner: maintainer · Repos: tinysift-core → this checkout (`macos/`); mock outside git at
`~/scratch/tinysift-core/2026-12-08-overview-dashboard/mock.html`

## Goal

A developer who opens TinySift sees, on Overview, how much Smart Clean can free and where the space went, whether the Mac is
fine, and what their coding agents are doing, in one glance and one click to Smart Clean. The page looks as full as the
landing's hero illustration A (`~/scratch/tiny-cli/2026-12-07-landing-trust-musts/shots/heroA-1440-s100.png`) while showing
only real data from shipped features.

## Scope

- The Overview page of the macOS app (`LookOverviewContent` and the blocks it draws), rebuilt with the adopted card rules
  ([DESIGN.md](../../DESIGN.md), "Cards (adopted 2026-12-08, not yet built)").
- Its states: never scanned, scanning, results, stale results, scan failed; worst-case data (long names, large figures,
  full disk, many processes and sessions), no agents, no Full Disk Access.
- The visible CPU cost of the rebuilt page.
- The app window's size policy (D10) and Overview's layout in it.
- One icon tile style and one category tone set across the whole app (D9): sidebar page tiles, Smart Clean, Storage,
  Browsers, Projects and every other `LookCategoryTile` (24 files, 30 call sites; `Theme.Look.categoryTile`, `pageTile`,
  `storageTile`, the Browsers part tiles).

## Out of scope

- The sidebar's figures and sizes: [their own spec](2026-12-08-sidebar-figures.md), drawn in the same mock and built with D9.
- Other pages' layout in a portrait window (detail panels over the right, many-column tables, modals): [their own spec](2026-12-08-portrait-pages.md),
  which also holds the policy's turn-on. The menu bar popover, the landing page.
- Docker (no page or category in the app yet, `tiny-cli/docs/specs/2026-12-04-docker-page.md`), Network and Battery
  (not listed in the sidebar).
- Light appearance: look v2 pages draw dark in every appearance (NL-U66).

## Decisions

| ID | Owner's decision (confirmed, in English) | Requirement | Acceptance check |
| --- | --- | --- | --- |
| D1 | Overview becomes a busy card dashboard modelled on landing hero illustration A (owner, 2026-12-08). | The page is the card set below, not one large table. | AC1 |
| D2 | The card rules in DESIGN.md "Cards (adopted 2026-12-08)" apply to the app (commit 83a37b8). | Filled cards, radius 14, head with the total on the right, one big figure, 46 pt rows with tone tiles, category tones only in tiles and the disk map, blue only for ready to clean and the primary action, three forms or more, two columns. | AC1, AC2 |
| D3 | The disk map is a treemap coloured by category with the ready-to-clean share as solid blue blocks; fill-level and hot/cold variants were rejected (owner, 2026-12-08). | Map blocks are Smart Clean categories; each splits into its tone (found, not ticked) and blue (ticked). | AC1, AC3 |
| D4 | Clean is the product's main job, stats are secondary (owner, 2026-12-05). | Smart Clean's figure is the page's one big figure and its button the page's primary action. | AC1 |
| D6 | The lead cards' titles carry a coloured dot and Monitor's charts are coloured, as in hero A (owner, 2026-12-08: "title has no dot, the chart has no colour"). | Monitor's title dot and CPU sparkline take the CPU tone (`Theme.Look.Ramp.cpu`, `#22C3D6`), Memory's sparkline the memory tone (`#9B63FA`); Smart Clean's dot is the ready-to-clean blue. Warning and critical keep orange and red. | AC1 |
| D7 | The app window becomes a portrait rectangle like the landing's app stage, no longer a landscape one (owner, 2026-12-08). | Overview is laid out portrait-first; see D10 for the size policy. | AC1 |
| D9 | The deeper icon colours apply to the whole app, the sidebar and every other place included (owner, 2026-12-08). | Every icon tile in the app draws one style: its tone at the top, the tone with 28% black at the foot, a 1 pt highlight of 25% white on the top edge. Category tiles everywhere take card rule 5's mid-depth set; sidebar page tiles keep their tones (DESIGN.md "Sidebar rows lead with a deep System Settings tile") in the same style. | AC5 |
| D10 | Window policy option A, portrait-first but not rigid (owner, 2026-12-08: "chọn A"). | First launch, and once after the update that ships this: the window opens mildly portrait at 880 × 920, not taller (owner, 2026-12-08: "keep it at an acceptable portrait height; if it is too long, let it scroll"), shrunk to the screen's visible frame; a page longer than the window scrolls under a fixed toolbar and sidebar; the saved landscape frame from older versions is dropped once. Minimum 740 × 600 (half-screen tiling on a 14-inch Mac, the 13-inch "Larger text" mode at 1024 × 665). Width capped at 1120, or the screen's width when smaller; full screen and zoom keep the content at the width of a 1120 pt window, centred. Moving to a smaller display shrinks the window to fit. | AC1, AC6 |
| D8 | Category tones are deep like hero A's tiles, not pastel (owner, 2026-12-08: "the icon colours are not deep yet"). | Tiles and map blocks use DESIGN.md card rule 5's mid-depth set and gradients. | AC1 |
| D11 | Larger row text and no explanatory lines: the label says it (owner, 2026-12-08). | Row names `lead`, row figures `heading`; no quiet line under a list row's name and no subtitle under a card title unless it carries data or a state (DESIGN.md card rule 9). | AC1 |
| D12 | The disk map stays as light as hero A's: few blocks, the same card height (owner, 2026-12-08: "don't show too much map"). | The map is about 184 pt tall with no key row under it; the six largest categories get blocks under short names (`Xcode`, `Packages`, `Old downloads`), the rest fold into one `N more` block placed last; the head's right side reads `37.3 GB found, blue is ready to clean` as in hero A. | AC1, AC3 |
| D13 | No Top Processes card on Overview, as in the mock (owner, 2026-12-08). | The Monitor card names the busiest app under CPU and under Memory (`Most: …`); the full table stays on CPU and Memory. | AC1 |
| D14 | Keep the app's ground and card colours (owner, 2026-12-08). | Page `#1C1C1E`, cards `#28282B` to `#252528`; no page changes its ground. | AC1 |
| D15 | Two Clean list cards, "Caches and tools" and "Your files" (owner, 2026-12-08). | Rows show each category's found size with its ticked part in blue; this replaces today's Cleanup rule (rows = ticked categories adding up to the button's figure). | AC1 |
| D16 | The portrait window is postponed: every build, development ones included, keeps the landscape window (1024 × 640 minimum, 1440 × 850 default, no width cap) until every page passes at 740 and 880 pt wide; the portrait window ships together with those fixes, and D10 stays the target (owner, 2026-12-08). | `WindowPolicySwitch` is off in every build; its code and checks stay. `WindowPolicy.version` is 2, so a Mac that stored 1 while the policy was on in development builds gets the one-time frame drop again. The card dashboard takes the chart pages' content cap (`LookFrame.contentCap`) while the policy is off. | AC1, AC6 |
| D17 | After a relaunch Overview shows the last scan's map and both Clean lists with its age, not an empty block; this resolves open question 2 (owner, 2026-12-08). | `CleanLastScan` keeps each Smart Clean card's id, found bytes and ticked bytes, written at the same moments as its figure, so the map's blue still adds up to the kept round-button figure. A result older than `freshFor` (7 days) counts as never scanned. Kept data without the new field decodes as before (figure only). | AC7 |
| D18 | Never scanned, the Disk map draws a muted preview of category blocks with one centred Scan; collapsing the card to one line (option B) was rejected (owner, 2026-12-08, picked option A). | Category tones at low strength, names, no sizes, no blue, a fixed layout; the Scan is the Smart Clean card's Scan; the card keeps its height so nothing jumps after the first scan. | AC7 |
| D5 | The app shows only shipped features (owner brief, 2026-12-08). | No Docker block, row or sidebar entry. Duplicates, Projects and Login Items are listed in every build since 0.15.1 (`DuplicatesSwitch.built`, `ProjectsPageSwitch.isOn`), so the sidebar keeps them. | AC1 |

## Inferred, not decided

| Line | Source |
| --- | --- |
| Layout: row 1 Monitor and Smart Clean side by side; row 2 the disk map at full width; then two columns of cards, each card going to the shorter column. | Hero A, agent |
| Smart Clean's big figure is the round button's figure (`roundButtonFigure`, the current ticks), the same number as the sidebar, the menu bar and the Dock, with the same `+` / `up to` mark (`CleanLastScan.words`); the quiet line gives the found total. While scanning it shows what is ready so far, so it never drops when the scan ends. | AGENTS.md "Every Clean figure is what its control takes", review |
| The map and the two lists read one Smart Clean scan only; Large Files, Duplicates and Projects scans are not mixed in, so every figure comes from one measurement. | AGENTS.md storage rule, agent |
| Hero A's "Deleted for good / To the Trash" lists become "Caches and tools" (Smart Clean's caches and developer cards) and "Your files" (the Files & Trash cards, never ticked ahead). The route of a ticked item depends on the preview and the Rebuilt setting, so a route split could disagree with what runs. | desktop-clean.md, agent |
| The toolbar keeps the title, the attention status and `⋯`; the 15m/1h/6h/24h range control leaves Overview (sparklines show the last 15 minutes; CPU and Memory keep the ranges). | Agent |
| Startup disk card: used (neutral), what Clean deletes for good now (blue, `CleanRemoval.deletedBytes`, not the round button's figure, since a move to the Trash frees nothing yet), free; the head total is the free space; critical turns the bar and total red. | desktop-clean.md, review |
| Agent sessions: at most three rows named by folder (tool, CPU, memory, port in the quiet line), `N more` beyond; none running shows one sentence. | Card rule 8, agent |
| Overview offers Scan. This reverses NL-F14 ("no tick box, no Clean, no Scan" on Overview's Cleanup card). | Agent, review |
| After a relaunch the card shows the kept figure with its age and Scan Again (D17 draws the map and the lists from the kept cards). Older than 7 days (`freshFor`), the card asks for a scan as if never scanned. | CleanLastScan.swift, review |
| The map's age sits in its head (`33.98 GB found 3 days ago, blue is ready to clean`); the lists carry no age of their own, the Smart Clean card's head says it. The preview's Scan is the quiet button, so the Smart Clean card's filled Scan stays the page's one primary action. A kept card the catalogue no longer lists is mapped but not listed (it has no family). The kept cards also hold each found figure's mark, so a list row keeps its `+` or `up to`. | Agent, 2026-12-08 |
| Never scanned: the Smart Clean card offers Scan as the page's primary action; the map is D18's preview, list rows show names without figures. Scanning: the button is pending, the figure counts what was found so far, read categories fill the map, the rest is one hatched block sized from the last scan; read blocks keep their place. | rules/frontend.md "Every state exists", agent |
| No Full Disk Access: a warning line with Grant Access in the map head, and the unreadable category stays visible with `No access`. | Agent |

## Behavior and error cases

- Every block opens its page: CPU and Memory rows, Smart Clean's button and map blocks (at that card), list rows, Startup
  disk (Storage), an agent session (its panel). No action runs from Overview except Scan.
- Scan failed: the Smart Clean card says the scan did not finish and offers Scan Again; the map keeps the last results with
  their time.
- Live readings redraw every tick only in the Monitor card; the map, lists and disk card redraw only when a scan ends or
  the disk reading changes.
- The page scrolls. Content narrower than 600 pt (half-screen tiling, the minimum window, a 320 pt sidebar) stacks the
  cards in one column with Smart Clean first; a card narrower than 330 pt drops its rows' size bars so names keep room.
- On a short screen (the 13-inch "Larger text" mode) the window can be wider than tall; nothing is clipped, the page
  scrolls.

## Acceptance criteria

1. Real-window screenshots (`screencapture -l <window id>`, a fresh dev build) at 880 × 920, 740 × 600, half-screen
   756 × 900, 1024 × 665 and full screen match the
   picked mock preset beside it, for: results, never scanned, scanning, stale, worst-case data, no agents + no Full Disk
   Access.
2. `scripts/test-native.sh --quick` passes, including the token and type-scale checks (no typed colour, radius or size).
3. A logic test feeds Smart Clean fixtures to the map model: block areas follow found sizes, blue parts equal the ticked
   bytes, the big figure equals `roundButtonFigure`, and only the six largest categories get blocks, the rest one block.
4. Visible CPU with Overview in front, 60 s mean, measured the same way on the same Mac before and after (baseline 0.15.1:
   0.6% of one core on M4 Pro): after ≤ before + 0.2 points, idle on results. Also measured, and reported: during a scan,
   and with many agent sessions.

5. Real-window screenshots of the sidebar, Smart Clean, Storage, Browsers and Projects show every icon tile in the D9
   style; `scripts/test-native.sh --quick` token checks pass with the new tones in `Palette.swift`.
6. A logic test of the window policy: default frame clamped to a 1470 × 956 and a 1024 × 665 screen, width cap, a saved
   1440 × 850 frame from 0.15.1 replaced once and kept on the next launch.
7. Logic tests: a relaunch maps the kept cards (same blocks and places as before it, blue sum = the kept figure) and the lists show
   their found and ticked parts; a kept result past 7 days and one kept before D17 give the preview; old kept data decodes; the
   preview has no size, bytes or blue. Scene renders of `overview-dashboard-never` and `overview-dashboard-relaunch` read beside the mock.

## Constraints

- One measurement: every Clean figure on the page reads the same Smart Clean results as Smart Clean itself.
- The 2 s and 25 s ticks must not invalidate the map, the lists or the disk card (host views that read only Smart Clean
  and Storage state, as `LookOverviewDiskTileHost` does today). Rendering, not sampling, is most of the visible cost.
- Every colour, radius and size names a `Theme.Look` or `TypeScale` token; new tokens for the card fill, the category
  tones and the map go in `Palette.swift` and DESIGN.md in the same commit.

## Open questions

1. **Agent limits.** Rows by folder repeat a tool's limit on each of its sessions and drop the window name (`5-hour`).
   Recommended: the limit shows on a tool's first row with its window name. Its bar stays neutral (card rule 5), against
   DESIGN.md's blue for limit bars (2026-11-29).
2. **After a relaunch.** Settled by D17 (2026-12-08): the kept cards draw the map and the lists.
3. **Release.** Owner said yes on 2026-12-08; the cut-over removed both switches.

## Status

- Done: spec; mock with 4 scan states × 4 data sets × 4 trade-off switches × 3 window sizes
  (`check-mock-shell.sh` → ✅ 256 combinations); renders in the mock folder's `shots/`. One `mock-review` (read-only
  reviewer, 14 findings): 12 placed in the mock or this spec, one rejected (it read Duplicates and Projects as
  development-only; both are listed in 0.15.1), one left as is (the name "Disk map", kept from hero A).
- 2026-12-08, owner's first look: D6 (title dots, coloured charts) and D7 (portrait window) drawn in the mock; window
  sizes in the mock are now portrait.
- 2026-12-08: owner picked window option A (D10) and asked for the deep tile style app-wide (D9); the mock has a
  `Cửa sổ (A)` axis (half screen, Larger text, full screen, 320 pt sidebar) and a one-column layout, the sidebar drawn
  in the D9 style, the tone switch removed.
- 2026-12-08: D11 applied in the mock: 13 row captions and 5 card subtitles removed; kept as data: Monitor's lines,
  Smart Clean's found line, Startup disk's name and size, agent and process detail lines, the Full Disk Access warning.
- 2026-12-08: D12 applied in the mock (map 184 pt, six categories plus `N more`, short labels, no key row).
- 2026-12-08: D9 built app-wide and merged as #70 (`ac24aae`): `LookCategoryTile` draws the one tile style (tone to tone
  + 28% black, 1 pt 25% white highlight; a tile with no tone takes slate); `Theme.Look.CategoryTone` holds card rule 5's twelve tones and
  `categoryTile`, `storageTile`, `diskTile`, the four Browsers part tiles and Projects' ecosystems take them; page tiles keep their tones.
  Changed 17 of 17 `LookCategoryTile` constructor sites (all draw through the one view, so none can differ), plus every tone source
  (`categoryTile`, `storageTile`, `diskTile`, four Browsers tones, six Projects ecosystems); 0 skipped. The two older figures in
  this spec (24 files, 30 call sites) counted the helper calls too. AC5: `scripts/test-native.sh --quick` passes (token checks included); sidebar real-window
  screenshot taken; Smart Clean, Storage, Browsers and Projects shots are scene renders.
- 2026-12-08: owner settled D13 to D15; the mock's `Top Processes`, `Danh sách Clean` and `Nền và thẻ` switches are removed
  (`check-mock-shell.sh` → ✅ 80 combinations).
- 2026-12-08: built on `feat/overview-card-dashboard` (commits 98149c5 to b33de47): window policy D10 behind `WindowPolicySwitch`,
  the disk map (D3, D8, D12), the card dashboard (D1, D2, D4, D6, D7, D11, D13 to D15) behind `OverviewDashboardSwitch`; both
  switches are on only in development builds (`TinyDevLabel`), release keeps today's grid and window. Open questions 1 and 2
  follow their recommendations. One code review (0 critical, 2 high, 6 medium): highs and mediums fixed in b33de47. Taken by
  the agent: the card's button reads `Review and clean` (as the mock); while scanning the card shows progress and no figure
  (core gives no per-card figure mid-scan, so the figure never drops at the end); list rows open Smart Clean (no route to one
  card); agent rows draw only a real `N% left` limit; zoom stops at 1120 like a drag.
- 2026-12-08: D16, the portrait window postponed. At about 670 pt of content CPU and Memory cut process names to one letter
  ("T…", "c…") and the CPU page's right column (Top by CPU) overflows the window; the other pages were not checked. Turned
  `WindowPolicySwitch` off in every build, bumped `WindowPolicy.version` to 2, and gave the dashboard the normal content cap
  while the policy is off. Seen once and not explained: on the owner's Mac the policy opened the window at 1095 × 920, not
  880 × 920; left for the portrait-pages track.
- Remaining: every page passing at 740 and 880 pt wide, then the policy turned back on (D16); AC4 visible CPU (kit `~/scratch/tinysift-core/2026-12-08-overview-dashboard/cpu/run-ab.sh`, baseline bcffb85 vs
  this branch, needs an idle Mac since it brings each app to the front); AC1 real-window screenshots at the five sizes (only
  scene renders so far, `app-shots/v3/`); the cut-over PR (delete the grid, its scenes and both switches) once the maintainer
  says yes.
- Checkout / branch / PR: merged as #71 (`dc8da1e`), CI green (macos, rust, ci-gate).
- Checks run: `scripts/test-native.sh --quick` → `PASS: quick run` (13 window policy, 6 disk map, 9 dashboard checks);
  `Tiny --check-scenes` → 392 scenes PASS; scene renders read beside the mock.
- Blockers: none.


/goal Overview draws the picked card dashboard mock in every listed state, `scripts/test-native.sh --quick` passes, the map
model test passes, and visible CPU on Overview is at most 0.2 points above the 0.15.1 baseline measured the same way.

- 2026-12-08: owner said yes to release; cut-over on `feat/overview-cutover` deletes `OverviewDashboardSwitch`, the old grid drawing and its Cleanup card scene; `WindowPolicySwitch` stays off (D16). Left: the grid's unused helper types, AC4 CPU and AC1 real-window shots.
- 2026-12-08: owner settled D17 (relaunch keeps the map and lists) and D18 (never-scanned preview, option A). Built on
  `feat/overview-map-empty-states` (PR #74, rebased on the cut-over and #77): `CleanLastScan.cards` written by `CleanState.lastScanRecord(by:finishedAt:)` at both moments the
  figure is (full scan, selection follow); `OverviewDiskMapModel.source` and `OverviewCleanLists.source` pick this session's cards, the
  kept ones while fresh, or the preview; the map and lists hosts tick once a minute for the age and the 7-day edge
  (`OverviewCleanHost.swift`); new scene `overview-dashboard-relaunch`. Checks: `scripts/test-native.sh --quick` → `PASS: quick run`
  (9 disk map checks, 3 of them new for AC7; 8 kept-scan checks, three expectations now carry `cards: []`); `Tiny --check-scenes` →
  393 scenes PASS; `overview-dashboard-never` and `overview-dashboard-relaunch` rendered headless. The mock draws neither state (its
  never/stale map is the old single block), so the renders were read against D17/D18's words and the mock's results preset.
