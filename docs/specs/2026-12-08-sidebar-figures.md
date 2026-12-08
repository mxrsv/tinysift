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

1. **Keep figures across launches.** After a relaunch only Smart Clean (`CleanLastScan`) and Storage have figures; the rest
   go blank until their pages are scanned again. Recommended: keep each page's last found total and its time, as
   `CleanLastScan` does, for 7 days, so the sidebar stays full. Alternative: blank until rescanned.
2. **Login Items at launch.** Reading the list at launch costs a core call (signature checks run after the first paint).
   Recommended: read the list only, without the signature step, and measure the launch cost once.

## Status

- Done: spec; the mock's sidebar draws S2 and S3 (`check-mock-shell.sh` → ✅ 640 combinations).
- Remaining: owner's answers to the open questions; build with the Overview spec's D9.
- Checkout / branch / PR: none; no app code touched.
- Checks run: `bash ~/.claude/scripts/check-mock-shell.sh mock.html` → ✅.
- Blockers: none.

/goal The sidebar shows S2's figures at S3's sizes in the real app beside the mock, the `sidebarValue` test passes and
`scripts/test-native.sh --quick` passes.
