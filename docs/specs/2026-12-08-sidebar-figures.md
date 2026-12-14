# The sidebar reads as full as the landing's, with a figure on every row the app can measure

Started: 2026-12-08 · Owner: maintainer · Repos: tinysift-core → this checkout (`macos/`); mock outside git, the same one as
[the Overview spec](2026-12-08-overview-dashboard.md): `~/scratch/tinysift-core/2026-12-08-overview-dashboard/mock.html`

## Goal

The sidebar looks as full as hero A's on the landing (`~/scratch/tiny-cli/2026-12-07-landing-trust-musts/shots/heroA-1440-s100.png`):
each Clean row shows its figure when the app knows it, and rows and type are the landing's size, so a user sees what every
page holds before opening it.

## Scope

- Sidebar rows in `LookSidebar` and the figures in `AppState.sidebarValue(of:)` ([AppStateSidebar.swift](../../macos/Sources/Tiny/AppStateSidebar.swift)).
- Row and type size of the sidebar.
- Built in the same change as the app-wide tile style (Overview spec D9), which redraws the same tiles.

## Out of scope

- New rows: Network and Battery stay off the sidebar, Docker does not ship yet.
- Search, the brand row and the foot icons stay as they are.
- The sidebar's width (212 pt, drag 180 to 320).

## Decisions

| ID | Owner's decision (confirmed, in English) | Requirement | Acceptance check |
| --- | --- | --- | --- |
| S1 | Make the sidebar like the landing's: a figure on the Clean rows, the landing's sizes, a separate small spec drawn in the Overview mock and built with D9 (owner, 2026-12-08: "A"). | See S2 to S4. | AC1 |
| S2 | A figure only where the app really knows it; an unscanned page shows nothing, never an invented number (proposal the owner accepted with "A"). | Storage: free space, always. Smart Clean: the round button's figure, as today. Large Files, Duplicates, Projects, Browsers: the found total of that page's scan this session. Login Items: the item count. | AC2 |
| S3 | Rows at the landing's size (proposal accepted with "A"). | Row 34 pt, tile 24 pt, name one step up (`lead`), figure `label` in `ink3`; Search kept. | AC1 |

## Inferred, not decided

| Line | Source |
| --- | --- |
| Sidebar figures use a short form so names keep their room: no decimals from 100 GB, one from 10 GB (`533 GB` beside Overview's `532.77 GB`). | Mock, worst-case data |
| Storage reads its free space with the word `free` (`248 GB free`), red when the disk is critical, since free space is what Storage leads with. The landing shows the used space. | DESIGN.md Storage, agent |
| Login Items reads its list once at launch in the background, so its count shows before the page is opened; today it reads only when the page opens. | LoginItemsState.swift, agent |

## Behavior and error cases

- A figure appears when its page's scan ends, changes on a rescan, and clears when the page's results are discarded.
- A scan that fails or is stopped leaves the row blank, never a partial figure.
- Worst case (1,284 items, TB totals, a 128-session Agents row): no name truncates at 212 pt (mock preset `Tệ nhất, cửa sổ nhỏ`).

## Acceptance criteria

1. A real-window screenshot of the sidebar beside the mock's sidebar at 880 × 920, typical and worst-case data.
2. A logic test of `sidebarValue(of:)`: each Clean page returns nil before its scan and its found total after it; Storage returns
   free space; no page returns a figure from another page's scan.
3. `scripts/test-native.sh --quick` passes.

## Open questions

1. **Keep figures across launches.** Resolved (owner, 2026-12-08): keep each page's last found total and its time for 7 days, like
   `CleanLastScan`.
2. **Login Items at launch.** Resolved with a change: the list is read once at launch in the background. The read-only-list option was
   dropped because core's list still holds Apple-signed items that the signature step removes, so the count would drop when the page
   opens. Measured on this Mac (3 launches, 56 items): list 0.05 to 0.07 s, signature step 0.72 to 0.79 s, both off the main actor.

## Status

- Done (2026-12-08, merged as #70, `ac24aae`): S2 and S3 built. `AppState.sidebarValue(of:)` returns Storage's
  free space, the four pages' found totals (`SidebarFound.swift`, kept 7 days in `UserDefaults`) and Login Items' item count; rows are 34 pt
  with a 24 pt tile, name `lead`, figure `label` `ink3`; `free` drops when a row lacks room. The old `ProjectsState.sidebarFigure` and
  `BrowsersState.sidebarFigure` (ticked sums) are deleted; their tests, and Login Items' (running count, now item count), were changed to the
  new rule.
- Checks run: `scripts/test-native.sh --quick` passes, including `SidebarFoundTests` (nothing before a scan, Storage's free space, a page's
  total only from its own scan, 7-day keep across a relaunch, a failed scan blanks and forgets). Real window screenshot of the dev build
  (`screencapture -l`, old dev instance quit): sidebar with Storage `19 GB free` in red and Login Items `56`. The Smart Clean, Storage,
  Browsers and Projects pages and the worst-case sidebar are scene renders (`--snapshot`), not the running app: a real window cannot be driven to a
  page without clicks.
- Remaining: the owner's eye on the sidebar beside the mock; the release question (below).
- Fixed (2026-12-08, `fix/sidebar-smart-clean-figure`): Smart Clean's row was blank after every launch while Overview read `Last scan found
  16,6 GB+`. Cause: the row's figure was only an unseen result mark (`SmartCleanSidebar.mark`) or the band on Results, and
  `markEveryRowSeen` at launch marks the kept `CleanLastScan` as seen, so a session with no scan had nothing to show. The row now reads the
  kept last scan in the sidebar's short form (`CleanLastScan.sidebarWords`, 7 days, nothing when it found nothing) until this session has
  results; an unseen result, a running job and Results come first. Checks: `SidebarFoundTests` (Smart Clean after a relaunch, failed before
  the fix; Duplicates' own found total, now tested), `scripts/test-native.sh --quick`, scene `overview-dashboard-last-scan` (a render).
- Release: asked to the maintainer before the PR (AGENTS.md native rules): the answer and the switch name, if any, go in the PR body.
- Blockers: the release answer.

/goal The sidebar shows S2's figures at S3's sizes in the real app beside the mock, the `sidebarValue` test passes and
`scripts/test-native.sh --quick` passes.
