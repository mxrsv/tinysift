# The menu bar popover and item look like the board

Started: 2026-12-14 · Owner: maintainer · Repos: tinysift-core (`macos/`; no Rust or FFI change planned)

## Goal

The menu bar popover is redesigned from scratch as a small board: the board's tiles, strips and tokens, holding the live
readings, Smart Clean's found figure, the agents, the top apps and the search a person reaches from the menu bar today. The
menu bar item keeps the TinySift mark and is redrawn in the board's language, in both its styles. A person who opens the
popover sees the same figures, in the same shapes, as the board window. It ships with the board, behind the same switch.

This is a child of the master spec [The main window is a board of live tiles](2026-12-13-widget-board.md). The master spec
keeps the board, the switch and the cut-over; this spec owns the popover and the menu bar item. Where they meet, the master
spec's decisions win.

## Scope

- The popover behind the status item, in the dark appearance: its layout, tiles, search, top apps list and footer, and
  every state listed under [Behavior and error cases](#behavior-and-error-cases).
- The menu bar item's two styles, **Logo** and **Numbers** (`MenuBarGlyph`, `MenuBarItemImage`), and the Settings › Menu Bar
  preview that draws them with the item's own renderer.
- The Stitch renders of each before its build (M4).

## Out of scope

- The app icon in the Dock, Finder, the DMG and the website: unchanged (M1).
- The status item's right-click menu (`MenuBarMenu`): an `NSMenu` macOS draws; its seven items stay.
- The popover's Liquid Glass look: undesigned, as the board's (master D65).
- Toasts for the alerts, the disk's included: spec [menubar-toasts](2026-12-16-menubar-toasts.md) (2026-12-16). This spec keeps M28's rule that the item never shows more than the two readings chosen.
- Settings › Menu Bar's own page layout: owned by the [Settings spec](2026-12-14-settings-redesign.md); only its preview
  follows M3 and M8 here.
- Changes to cleanup, consent or the FFI. The popover opens what the app already has.

## Decisions

All decisions are the owner's, 2026-12-14, answering grouped questions with a recommendation each.

| ID | Owner's decision (confirmed, in English) | Requirement | Acceptance check |
| --- | --- | --- | --- |
| M1 | Only the menu bar item is redesigned, in both styles (Logo and Numbers); the app icon in the Dock, Finder, the DMG and the website stays. | No change to `macos/Resources/AppIcon.icns` or the website's assets. | AC5 |
| M2 | The popover becomes a mini board: the board's 100 pt tiles and width classes, its black strips and its tokens (`Theme.Look.Board`). | The popover draws `BoardTile` and `BoardStrip`, not the popover's own cards. | AC2 |
| M3 | The Logo style keeps the TinySift mark, redrawn in the board's language; no new mark for the menu bar only. | The item's mark is the app's `LogoMark`. | AC5 |
| M4 | Mocks are Stitch renders in the project "Sift macOS Design System", fed one way from the repository (master D43). | Each surface has a reviewed render before its build. | AC1 |
| M5 | The popover keeps the content of three strips: SYSTEM (CPU, Memory, Startup disk), CLEAN (Smart Clean's found figure and a way into Review) and AGENTS (limit and sessions); layout B draws them as three rows of one strip (M10). | Each tile's figures come from the board tile's source for the same reading. | AC3 |
| M6 | The search field stays: typing finds an app, a result opens its details or quits it after the existing confirmation. | Today's search behavior (QS-U02 to QS-U05) holds. | AC3 |
| M7 | The top five apps by CPU stay, as a list under the strips; a row opens that app in the window. | Five rows at most, fewer on a short screen, busiest first. | AC3 |
| M8 | **The ring superseded on 2026-12-15 by M27.** Numbers takes variant 2 (owner, 2026-12-14, picked on the "TinySift — Menu Bar Item — Specimen" render): one line per reading, the board's 14 pt ring then the value, the ring in the menu bar's ink (the specimen's row 5); a warning turns the ring and its value orange or red. It supersedes DESIGN.md's item rules of 2026-11-23 and 2026-11-24 (numbers only with no graph, a small label over the value, a thin line between two readings). Row 6, the board's cyan and purple rings, was not picked: cyan is about 1.5:1 on a light menu bar. | The item draws a ring and a value per reading; readings with no level follow M11. | AC1, AC5 |
| M9 | The popover's structure need not follow today's: order, grouping and arrangement are free; M5 to M7 fix what it holds, not where (owner: the display structure can change and need not look like the current version). | The renders explore layouts, not a reskin of today's cards. | AC1 |
| M10 | Layout B (owner, 2026-12-14, "B is the best"): a header with the TinySift wordmark, the search field and the Settings gear; one black strip with no strip labels holding three rows: Smart Clean 4x, then CPU 1x, Memory 1x and Startup disk 2x (named Disk, and Memory leading with GB, since widget-board D253), then the Codex limit 2x and two sessions 1x; under the strip a plain Top apps list (name, CPU, memory); a footer with the state words and Open TinySift. | The build matches the Stitch render "TinySift — Menu Bar Popover — B (One strip, clean first)", with the fixes listed under Status. | AC1, AC2 |
| M11 | A reading with no level takes a 14 pt SF Symbol in the ring's place: Network `arrow.up.arrow.down`, Thermal `thermometer.medium`; every reading is one glyph and one value on one line (owner, 2026-12-14, Q2). | No reading draws label over value. | AC5 |
| M12 | Rings stay in the menu bar's ink; readings are told apart by the order the user sets in Settings › Menu Bar, and the item's tooltip and VoiceOver name each one; no per-reading tint (owner, 2026-12-14, Q3). | The item draws the same on light and dark menu bars, apart from the ink and the warning colours. | AC5 |
| M13 | The popover keeps all its warnings: the footer shows "Normal" or the worst warning in `PopoverStatePill`'s words ("Startup disk getting full", "CPU busy", "Mac running hot", "Memory pressure high", "<tool> limit low", "<tool> limit used up", "<tool> limit running out"), drawn as the board's chip; it does not narrow to the board chip's `diskFull` (owner, 2026-12-14, Q1). | The footer's words come from `PopoverStatePill`; master D45 still governs the board's chip. | AC3 |
| M14 | A popover tile in warning says so itself: its value in the warning or critical tone and a small triangle beside its label, as master D38 marks "Scan failed"; tiles keep their place, so today's warning-first order goes; the footer keeps the words (M13) (owner, 2026-12-14, after review). | The popover's tiles take a warning and a critical tone from the app's severity (`Severity.swift`); no new cut-off. | AC2, AC3 |
| M15 | The Startup disk tile shows free space only, as the board's; today's used/free switch (`DiskFigureToggle`, `DiskFigureMode`) goes with the old popover (owner, 2026-12-14, after review). | No switch on the tile; a Mac set to "used" shows free. | AC3 |
| M16 | **Superseded on 2026-12-14 by M19.** A reading in warning on the menu bar item adds the filled orange triangle (`MenuBarGlyph.triangle`) before the readings, besides the ring's and value's tone, so a warning never rests on colour alone (owner, 2026-12-14, after review). | The triangle shows while any reading warns. | AC5 |
| M17 | The popover's Smart Clean tile has no bar; it keeps the arrow, and the whole tile opens Review, as the board's Smart Clean tile does (owner, 2026-12-14, after review; the bar's segments stand for CLEAN groups the popover does not show). | One graphic on the tile (master D11). | AC2 |
| M18 | Network keeps today's form on the item: an arrow before each rate, the two rates in two stacked lines; the arrows are its glyphs, so it follows M11, at about half the width of one line (owner, 2026-12-14, Q4, left unanswered and so taken as recommended). | Network's width stays today's. | AC5 |
| M19 | The item's warning mark is a dot at the top-right corner of a glyph, never a mark beside it, so the item never grows: in the Logo style the TinySift mark carries the dot (the triangle beside it goes); in the ring style each reading in warning carries the dot on its own glyph, besides its value's tone; the dot is the warning or critical tone, darkened on a light menu bar (owner, 2026-12-14: "the style with a dot at the logo's corner", confirmed for all three cases). | No triangle on the item in either style; each reading's slot width is fixed. | AC5 |
| M20 | The Agent limit reading draws its tool's logo (`ToolLogo`, in the menu bar's ink) in the ring's place, then the value (`42%`); the window's name (5-hour, weekly) moves to the tooltip and VoiceOver; a low limit puts M19's dot on the logo (owner, 2026-12-14). | The reading names its tool on the bar. | AC5 |
| M21 | A critical warning's footer chip is the board's chip in the critical tone (red); a warning's is orange, following the app's severity (owner, 2026-12-14). | The chip's tone follows the worst active warning's severity. | AC3 |
| M22 | The footer's "Normal" keeps its green check (`Theme.Look.ok`), as today's popover: a recorded exception to the board's rule that green marks only Smart Clean's total and the cleanable dot (master D8), for the popover's footer only (owner, 2026-12-14). | The exception is written into DESIGN.md with the build. | AC3 |
| M23 | **Superseded on 2026-12-26 by M31, except the 8 pt gap.** Two readings keep the item's spacing rule of 2026-11-24: each reading's slot fits its own widest value (CPU `100%`, RAM `127.9 GB`), the first is set against the middle and the second starts right after it, so the gap between them is always 8 pt and spare width falls on the item's outer edges; neighbours in the menu bar never shift (owner, 2026-12-14, after the corner-dot render showed 25 to 30 pt gaps where one slot width of 66 pt served every reading). | One gap between readings in every state; a slot's width depends on its reading, not its value. | AC5 |
| M24 | The built popover is on for release (owner, 2026-12-14, asked before the pull request as AGENTS.md requires): it ships ahead of the board window, so the build is the popover's cut-over: the old popover, its cards and scenes go in the same change, and the popover reads no switch. The menu bar item is not part of this answer. | A release build draws the board popover; with the board switch off, a tile opens the sidebar window's page (Smart Clean's Review, Storage, CPU, Memory, Agents). | AC3 |
| M25 | The built menu bar item is on for release too (owner, 2026-12-15, asked before the pull request): its build is the item's cut-over, so the two-line drawing (a label over each value), the divider between two readings and the warning triangle go in the same change, and the item reads no switch. | A release build draws rings, glyphs and one-line values; nothing draws the triangle. | AC5 |
| M26 | **Superseded on 2026-12-15 by M27.** In `Numbers` with Free disk not shown, the startup disk almost full puts M19's orange dot on the first reading's glyph (a lone Network, which has no glyph, keeps a dot's room after its rates); the tooltip and VoiceOver name the warning (owner, 2026-12-15, picked over no mark on the item); when that glyph already shows its own warning the dot moves to the next glyph (agent, inferred, so the disk's dot is never hidden under a reading's). With Free disk shown, its own colour and dot say it (SE-54). | The item never grows for the disk's warning, and the warning is never colour alone. | AC5 |
| M27 | Each reading on the item wears its own icon, the one its page wears in the sidebar and in Settings › Menu Bar (CPU `cpu`, RAM `memorychip`, Free disk `internaldrive`, Battery a battery filled to its charge, Thermal a thermometer, Agent limit its tool's logo; Network keeps its arrows), not M8's ring (owner, 2026-12-15, after seeing the ring item on the bar: "phần Ram và CPU sao không sử dụng mấy cái icon của chính nó?"; picked option A). The startup disk almost full with Free disk not shown adds a drive icon with M19's dot before the readings, the only time the item grows (option A, taken by recommendation): M26's dot on the first reading's icon read as that reading's warning. Supersedes M8's ring and M26's placement. | A reading's figure is named by its icon; no reading's icon carries the disk's dot. | AC5 |
| M28 | The menu bar item shows only the readings the person chose, never more than two: the drive icon M27 added for the startup disk almost full goes (owner, 2026-12-16: "đang hiển thị cả 3 cụm cùng 1 lúc à?"). Instead, when the disk turns almost full, a toast drops from the menu bar item once (owner: "nếu ổ đầy cần tự động thêm một toast thông báo nữa"; the agent's seven points accepted with "ok", 2026-12-16): a small popover under the item, as the close notice draws, with the drive icon in the disk's tone (orange at warning, red at critical, as the Startup disk tile), `Startup disk almost full`, the free space of the total, and `Review`, which opens Smart Clean; it hides by itself after about 6 s; it shows again only after the disk has gone back under the level and crossed it again; the level is the `diskFull` alert's (95% used by default). The macOS notification stays; the tooltip and VoiceOver keep naming the warning. Designed in Stitch before it is built (owner: "cái nào cái đó phải có design không phải build luôn được"). Supersedes M27's drive icon. | The item is at most two readings wide; a disk turning full shows the toast once per episode. | AC5 |
| M29 | **The toast moved on 2026-12-16 to spec [menubar-toasts](2026-12-16-menubar-toasts.md), which keeps D1 to D6 where they still apply.** The toast's rules after the first render's review (owner, 2026-12-16, "theo đề xuất" on D1 to D6): D1 it is always the critical tone, because it fires at the `diskFull` alert's level, which is also `Severity.diskCritical` (orange never shows there); D2 it follows the `diskFull` alert's switch in Settings › Alerts, off with it; D3 an episode survives a relaunch or login (kept as `runOutsFired` keeps its own), so a Mac that stays full is told once; D4 the action reads `Review Smart Clean` when a scan has found something and `Open Smart Clean` before any scan, and takes the notification's path (`openAlert(.diskFull)`); D5 a crossing while the popover is open shows no toast but counts as told; D6 the 6 s timer pauses while the pointer is on the toast and restarts when it leaves. From the review, as build rules: the toast is dark on either menu bar, as every TinySift popover (`WindowAppearance`, DS91); its tone is `Severity.lookInk`; the free figure is the board tile's (`16.6 GB free` over `of 494.4 GB`), the value in the tone in `Theme.number`, the rest in `ink2`; the action is the board's text action (`Board.action`, as the disk sheet's Review); the title is `AlertKind.diskFull.title`; it is announced as the close notice is; it shares the close notice's slot, the disk toast winning; it is skipped while the status button is not on screen. | One red toast per episode, once across launches; its action never promises a list that does not exist. | AC7 |
| M30 | **Superseded on 2026-12-16 by [menubar-toasts](2026-12-16-menubar-toasts.md) T4: no action word; the whole toast opens its reading.** After the second render (owner, 2026-12-16): the whole toast is the control and opens Smart Clean (`openAlert(.diskFull)`); its right side shows only a short word in `Board.action`: `Review` when the last scan found more than 0, `Open` otherwise, while VoiceOver names it in full (`Review Smart Clean`, `Open Smart Clean`), as the disk sheet's Review does (owner picked A over an arrow alone: "tại sao chữ Review lại chiếm phần không gian vậy"). Taken by recommendation, the owner not answering: the free figure is the tile's two strings on one line (`16.6 GB free of 494.4 GB`); the toast's fill is `Board.popover`, so its contrast does not depend on the wallpaper (blue about 5:1, red about 6:1). Agent's details: the rest of the figure line is `ink3`, as the render draws it; hover shows the hand cursor and no other change (no hover token exists). Supersedes M29's D4 labels. | The action is one short word; a click anywhere on the toast opens Smart Clean. | AC7 |
| M31 | The item keeps the same room at both ends, 12 pt from its edge to the first icon and from the last value to the other edge, whatever the values are (owner, 2026-12-26, on a screenshot with 28 pt before a `7%` and 11 pt after the RAM figure: "chia đề 2 bên nhưng 2 bên đều 12px"). macOS's own 10 pt a side count towards the 12; two readings stay 8 pt apart. | No slot is kept for a wider value: the item changes width, and its neighbours move, as a value gains or loses a digit. While the popover, a toast or the close notice hangs from it, it may grow but not narrow. | AC5 |
| M32 | The AGENTS row shows both agents' limits even while sessions run; the sessions become a count beside the tool's name ("1 working") and the reset an arrow with its time (owner, 2026-12-29, "do all three" on the before and after picture, told that session names leave the popover). Amends M10's agents row. | Two limits fill the row; one limit is followed by the board's Sessions tile. | `MenuBarBoardTests` |
| M33 | Smart Clean's tile looks as it does on the board: blue while its scan has something ticked, with "Review and clean" (owner, 2026-12-29, the same card). Its click still opens Review and starts nothing. | The tile copies the board tile's `emphasis`. | `MenuBarBoardTests` |
| M34 | A Top apps row under the pointer or keyboard focus shows Quit, which asks the window's question first (owner, 2026-12-29, the same card). Amends the inferred line that nothing in the popover ends an app but a search result. | An app core refuses, and a lone process, show none; the app is resolved again at the click. The rows keep their places while the pointer or the keyboard is on the list, and Quit dims while another quit runs or a question waits. | `MenuBarBoardTests`, `MenuBarPopoverActTests` |
| M35 | Over a scan from before this launch the tile is gray with a clock and its age, and its round button scans again (owner, 2026-12-29, the same card; the board's D353). Amends M17 and the inferred line that nothing scans from the popover. | The button opens the window and runs the board's own Smart Clean scan there, its Full Disk Access question included; a click beside it opens Review. | `MenuBarBoardTests` |

## Inferred, not decided

| Line | Source |
| --- | --- |
| **Superseded 2026-12-14 by M24 for the popover and 2026-12-15 by M25 for the item.** The popover ships behind `WidgetBoardSwitch` and cuts over with the board; with the switch off, the popover and the item are unchanged. | Agent, from master D7 and the Settings spec's pattern |
| Width about 470 pt: one 4x strip (430) plus the strip's 10 pt padding each side, plus a 10 pt inset; the height cap stays 660 pt or the screen's visible height less 34 pt (`PopoverFrameSize`). | Agent, from master D9 and `MenuBarPopoverFrameModel.swift` |
| Nothing cleans or scans from the popover, as today: a tile opens the board window on the surface its board tile opens (its popover or sheet once built, the old page until then); Smart Clean's arrow opens Review and starts nothing. | Agent, from docs/user/desktop.md › Menu bar and master D6 |
| `Open TinySift` and Settings stay in the popover; Quit stays in the right-click menu only (FU65). | Agent, from today's footer |
| The Logo style stays a template image without a warning, so the menu bar tints it; with a warning it carries M19's corner dot. | Agent, from `MenuBarGlyph`, M19 |
| Popover scenes are named by screen and replace today's `popover-*` scenes at cut-over (AGENTS.md: the cut-over deletes the old view and its scenes). | Agent, scene naming rule |
| A calm sample keeps the disk under 85% used: the renders' `69.5 GB free of 494.4 GB` is 85.9% used, over `Severity.diskWarning` (0.85), so their "Normal" footer cannot happen with those figures. | Review, 2026-12-14 |
| The header, the strip, the Top apps list and the footer share the tiles' left and right edges (20 and 450 pt in a 470 pt popover); B's render has four edges each side. | Review, Visual axes 1 and 2 |
| Every unit draws at the figure's unit step (`caption`), as `BoardTile` does; B's render draws `%`, `GB` and `GB free` at three sizes. | Review, master D41 |
| The Startup disk tile is 2x, so it needs a 2x dot grid: 50 dots, one per 2% used, filled in the board's order; the board's grid (100 dots) is wider than the tile. | Review, `BoardLayout.swift` |
| `BoardStrip` gains a variant with no label and several rows. | Review, `BoardTile.swift` |
| Before a scan the Smart Clean tile reads "No cleanup scan yet" and its click opens Review without scanning; the board's `BoardClean` targets a scan there, so the popover overrides it. | Review, `BoardStrips.swift`, the rule that the popover starts nothing |
| On a light menu bar the warning tones darken to reach 4.5:1 for the value and 3:1 for the ring (`StatusTone`); raw system orange is 1.9:1 on a light bar. | Review, DESIGN.md › Contrast; M12 allows it |
| A ring on the item shows its own value's share, so ring and number never disagree: CPU fills with use, RAM with memory used (toned by pressure), Free disk with the free share, Agent limit with what is left, Battery with charge (a bolt while charging). The ring specimen drew Free disk's ring as used space beside a free figure; the build follows this line. | Agent, 2026-12-14, on the "TinySift — Menu Bar Item — Ring style" render |
| Session names and app names in the list cut with "…" and are marked `.mayCutOff()`. | Review, AGENTS.md |

| Build fixes from the round 3 reviews (2026-12-14), made in the build, not in the mocks, as master D14 did: the header, list and footer of every state share the tiles' edges, as "B — First open" draws them (Calm, Warning and Search inset them 10 pt less); the warning sample's CPU at 93% is critical (`Severity.cpuCritical`, 90 by default), so it draws red and the footer reads the code's lead warning (`ActiveWarnings` lists readings before the disk: "CPU busy"); a critical value takes the critical tone's text colour (`#FF453A` is 4.2:1 on a tile) and its unit stays `Board.label`; the footer chip is `BoardChipView`'s recipe in the warning or critical tone (M21); the search list's title stays the code's "N matches" (`MenuBarPopoverSearchModel.title`), its rows align with the title, the popover keeps its height while typing, the picked card's figures take `TypeScale` steps and its buttons `Board.pill`, and "Quit <app>" may cut; Network draws stacked (M18), not the specimen's one line; the ring track reaches 3:1 so an unmeasured ring still shows on a light bar. | Reviews of 2026-12-14 (`mock-review`, `kyant-ui-rules`) |
| AGENTS row: up to two sessions show as tiles; with three or more, one session and a More tile `+N` (so never `+1`). | Agent, from `BoardStrips.swift`'s More rule |
| First open: Smart Clean's tile shows "No cleanup scan yet" with no caption, because the popover runs no scan (the render's "37 places · read-only" is the board's scan copy); Top apps shows the whole rows that fit, with the list's measuring mark until its own sample, never three rows on a tall screen. | Review, `PopoverFrameSize.rows`, `MenuBarPopoverCards.swift` |
| Today's Review cleanup turning white on a full disk has no equal: the arrow is always the blue action, and the disk tile's critical tone and triangle (M14) carry the emphasis. | Agent; the owner can object |
| The 2x disk grid draws smaller dots than the board's 6 pt so ten columns fit beside the figure. | Review, `BoardLayout.swift` |
## Data sources

| Part | Figure | Source today |
| --- | --- | --- |
| SYSTEM · CPU | `36%`, "4.3 of 12 cores" | `LookOverviewModel.cpu`, `coresLine`; warming up until two samples |
| SYSTEM · Memory | `62%`, "14.8 of 24 GB" | `LookMemoryModel.reading` |
| SYSTEM · Startup disk | free of total | `OverviewReadings` disk reading, one measurement for every number (AGENTS.md) |
| CLEAN · Smart Clean | found total, scan age | `SmartCleanScanFigures`, `CleanLastScan` (`freshFor` 7 days); "No cleanup scan yet" before a scan |
| AGENTS · limit | "N% of 5-hour limit left" | `CodexLimits`, and Claude's (`ClaudeUsage`, the status-line tap) while the board is on (master D141); there the caption is master D136's, under the value |
| AGENTS · sessions | logo, project folder, cores | `AgentSessions`, `OverviewAgentsModel.coresText`, `ToolLogo` |
| Top apps | name, CPU, memory | `PopoverReadings.processes` (`MenuBarPopover.swift`), as today's Top Processes |
| Search | matches, CPU, memory, Quit | `PopoverSearchPage` (`MenuBarPopoverSearch.swift`), prompt "Search apps" |
| Footer | state words | `PopoverStatePill` (`MenuBarPopoverFrameModel.swift`) |
| Menu bar item | mark, readings, triangle | `MenuBarGlyph`, `MenuBarItemImage`, `MenuBarReadingsSource` (CPU, RAM, Network, Free disk, Agent limit, Battery, Thermal) |

## Behavior and error cases

- **Renders:** the calm, warning, search and first-open states are drawn (round 3). Still needed before the item's build: a ring specimen with M19's corner dot, M20's tool logo and Network stacked (M18). The other states (scanning, a limit low or used up, one or no search result, a refused Quit, a short screen) are built from this list and checked as scenes, not rendered first.
- **States to draw:** calm; startup disk almost full; CPU warming up; never scanned; scanning; no agents running; limit low;
  a short screen (fewer top apps rows); search typing, one result, none, waiting, refused; the item's normal, warning,
  unmeasured ("—") and widest readings.
- **Worst-case data:** a long app or project name cuts with "…" and is marked `.mayCutOff()`; a figure never cuts; the
  item keeps 12 pt at both ends and is as wide as its values (M31).
- **Quit** from a search result goes through the window's existing confirmation (`AppQuit.swift`); nothing is sent before it.

## Acceptance criteria

1. Stitch renders: at least two structurally distinct popover layouts (M9) and both Numbers variants (M8), each reviewed by
   `mock-review` and `kyant-ui-rules` from a fresh read-only agent; the owner picks a layout and a variant, recorded here.
2. Scene renders of the built popover beside the picked render, and a screenshot of the real popover after quitting old
   instances.
3. Logic tests: every popover figure equals its board tile's for the same reading; the top apps list holds at most five rows,
   busiest first; the existing search and Quit tests pass unchanged.
4. Logic test: with `WidgetBoardSwitch.override = false`, the popover (M24) opens the sidebar window's pages from its tiles.
   The item (M25) reads no switch.
5. `menu-bar-item-*` scenes show the redrawn item in light and dark menu bars; the mark is `LogoMark`; no app icon asset changes.
6. `python3 scripts/check-deletion-calls.py`, `cargo fmt --all --check`, `cargo test --workspace --all-targets --locked`,
   `cargo clippy --workspace --all-targets --locked -- -D warnings`, `scripts/test-native.sh` and
   `node scripts/export-site-metadata.mjs --check` pass.
7. The item never draws more than the two readings chosen (M28), with a logic test; the toast's checks live in
   [menubar-toasts](2026-12-16-menubar-toasts.md).

## Constraints

- Fonts name `TypeScale` steps; colours, radii and opacities name tokens (`check-token-values.py`); text that may be cut says
  so (`.mayCutOff()`); no focus ring.
- The menu bar is 22 pt tall; the item's mark is 16 pt (`MenuBarGlyph.height`).
- Swift owns presentation only; the popover adds entry points, not routes.

## Open questions

None. Q1 to Q4 were settled on 2026-12-14 as M13, M11, M12 and M18, each by its recommended answer.


## Status

- Done: 2026-12-14, spec written from the owner's answers (M1 to M9). The current popover and item were rendered from the
  development build for reference (`~/scratch/2026-12-14-menubar-redesign/`, scenes `popover-calm`, `popover-disk-full`,
  `menu-bar-item-logo`, `menu-bar-item-numbers`).
- 2026-12-14: the repository's decisions were copied into Stitch's input file (section 10, master D43). Four renders were
  prompted (layouts A stacked strips, B one strip with Smart Clean first, C a glance row with the apps first, and the item
  specimen with both Numbers variants); Stitch refused every generation with "Precondition check failed", also with a
  minimal prompt and no design system, while reading the project worked. No render exists yet.
- 2026-12-14: the owner rendered the four prompts in Stitch's web app (project "Sift macOS Design System": "TinySift — Menu
  Bar Popover — A (Stacked strips)", "— B (One strip, clean first)", "— C (Glance row, apps first)", "TinySift — Menu Bar
  Item — Specimen") and picked layout B (M10). Generation from the agent's tools still fails on this project; a guess, not
  checked: the tools cannot generate in a project made in the web app.
- 2026-12-14: `mock-review` and `kyant-ui-rules` ran on B and the specimen, each by a fresh read-only agent (HTML saved at `~/scratch/2026-12-14-menubar-redesign/popover-b.html`). Six blocking findings: warnings on tiles and the used/free switch dropped without a decision, the search state not drawn, the Smart Clean bar's falling opacity, the item's warning by colour alone and its warning tones on a light menu bar. The owner settled four as M14 to M17; the rest are in Inferred and the renders still needed. Gates not run: `layout-check.mjs`, `check-mock-shell.sh`, the stamp and `mock-gate.mjs` apply to mock-shell mocks.
- Found outside this spec: sizes round differently in one strip on the board too (`39.92 GB` beside `69.5 GB`, Visual axes 6); the item's warning colours on a light menu bar fail today as well (`MenuBarItemImage.swift`, raw `.systemOrange`).
- Fixes for B seen by the agent on the owner's screenshot: the Codex limit and the `api-server` session draw a generic glyph where the build uses `ToolLogo`; TinySift's row draws a generic icon where the build uses the app's own. (The Smart Clean bar's falling opacity is moot: M17 drops the bar.)
- 2026-12-14, round 2: the owner ran prompts 5 to 9. The edits 5 to 8 were applied to screen B in place, so B now shows only the first open (5 and 8: no bar, aligned edges, `No cleanup scan yet`, `Collecting…`, `No agents running`); the calm reference, the warning and the search are not in the project. The new screen "TinySift — Menu Bar Item — Ring style" draws M8, M11, M12 and M16 as decided, with the light-bar warning tones (the agent's read). Round 3 asks for the calm, warning and search states as new screens (`~/scratch/2026-12-14-menubar-redesign/stitch-prompts.md`, prompts 10 to 12).
- 2026-12-14, round 3: the owner ran prompts 10 to 12 as new screens: "TinySift — Menu Bar Popover — B — Calm", "— B — Warning", "— B — Search"; screen B was renamed "— B — First open". Rendered from their HTML with headless Chrome into `~/scratch/2026-12-14-menubar-redesign/` (`b-calm`, `b-warning`, `b-search`, `b-now`, `item-ring`).
- 2026-12-14: fresh `mock-review` and `kyant-ui-rules` ran on the five renders (B — Calm, Warning, Search, First open; Item — Ring style). Nothing dropped without a decision. Settled by the owner: M19 to M22; the rest became build fixes (Inferred).
- Found outside this spec: the board's free disk dots (`Board.freeDot`, 14% white, `Palette.swift`) are about 1.6:1 on a tile, while DESIGN.md › Board says the dots reach 3:1.
- 2026-12-14, round 4: the owner ran prompt 13; "TinySift — Menu Bar Item — Corner dot" draws M18 to M20 on both menu bars: the dot sits on the glyph's corner with a 2 px cut-out ring of the bar's colour (at 2x), the item's width does not change between calm and warning, the tool logos draw in ink, Network is stacked. The agent's read only, no fresh review: its colours are the ones round 3's `kyant-ui-rules` measured (light-bar tones 4.59:1 and 4.88:1). Build note: the render gives the second reading one 66 pt slot for every reading, which left 25 to 30 pt gaps; M23 settles the spacing. The 5 pt dot's size is judged on a real-window screenshot at 1x.
- 2026-12-14, build 1 (the popover): `MenuBarBoard` ([model](../../macos/Sources/Tiny/MenuBarBoardModel.swift)) derives the rows from `BoardSystem`, `BoardClean` and `BoardAgents` on the popover's own readings; `MenuBarBoardFrame` ([view](../../macos/Sources/Tiny/MenuBarBoardFrame.swift)) draws layout B; `BoardTileContent.severity` draws M14; `BoardStrip(label: nil)` is the strip with no label; `Graphic.halfDots` is the 2x grid; a tile's click goes through `AppState.openFromPopoverBoard`. The owner put it on for release (M24), so the same change deletes `PopoverFrame`, its cards (`MenuBarPopoverCards.swift`, the Disk card, the strip, Top Processes), `PopoverFrameModel` and the old scenes (`popover-disk-full`, `popover-limit`, `popover-worst`); `popover-calm`, `popover-warning`, `popover-short` and `popover-first-open` now draw the new popover, and the `popover-search-*` scenes draw it with text typed. Logic checks `MenuBarBoardTests`, `MenuBarPopoverFrameTests`.
- With the board on, master D68 (#145) keeps the window on the board: a popover tile whose board tile has no sheet (CPU, Memory, Agents, a session) brings the board forward with D68's toast `<Page> isn't on the board yet.`; Smart Clean, its groups and the disk open their sheets. With the board off (a release), each opens its page.
- Not in build 1: the search's results keep today's cards (the picked app's card and `N matches` table) inside the new frame, not B — Search's restyle; a `%` figure draws its sign at the figure's size, as the board's tiles do (`BoardFigure.split` splits size units only), where the renders draw it at the unit step: changing it changes the board too. `PopoverReadings` keeps fields only the old cards drew (`diskFreeLine`, `memoryShare`, `diskFullWords`, `tightestLimit`) and their checks.
- 2026-12-15, build 2 (the item): [`MenuBarItemImage`](../../macos/Sources/Tiny/MenuBarItemImage.swift) draws M8, M11, M12, M18 to M20 and M23 from "Item — Corner dot": a 14 pt ring of `MenuBarReadingValue.level` (CPU's use, RAM's used share, Free disk's free share, Battery's charge), the tool's logo or a thermometer, then the value at the `label` step (12.6 pt) on one line; Network keeps its two stacked rates; the 5 pt dot with a 1 pt cut-out is `MenuBarItemImage.cornerDot`, also on the logo (`MenuBarGlyph`). Light-bar tones are `Theme.MenuBarItem`. The status item's tooltip is `MenuBarItemState.toolTip`, one reading a line. The owner put it on for release (M25) and placed the disk's dot (M26), so the same change deletes the two-line drawing, the divider and the triangle. Logic checks `MenuBarItemImageTests` (rewritten) and the glyph check in `MenuBarPopoverTests`; scenes `menu-bar-item-*` and `settings-menu-bar` draw the new item.
- 2026-12-15: the owner saw the corner dot on the real bar and accepted it (M19's 5 pt dot judged on the running item). They then asked why CPU and RAM did not wear their own icons; build 3 (`feat/menubar-item-icons`) draws M27: each reading's page icon in place of the ring, `MenuBarReadingValue.level` and the ring's track token removed, and the disk mark (`MenuBarItemState.showsDiskMark`) in place of the dot on the first reading. Agent logos are the tools' own since #151 and #152 (AGENTS.md rule).
- 2026-12-16: M28 decided; the toast's design is prompt 14 in `~/scratch/2026-12-14-menubar-redesign/stitch-prompts.md` (the agent's Stitch tools still fail with "Precondition check failed" on this project). The first render (four panels) was reviewed by a fresh agent: the orange and light-bar panels draw states the app never reaches; the owner settled D1 to D6 as recommended (M29). Prompt 15 redraws it. The second render (four panels, dark toast, red) was reviewed by a second fresh agent: no blocking finding; the long `Review Smart Clean` action led to M30. Prompt 16 edits that screen in place. The third render had no blocking finding; the owner then widened the toast to every alert (spec menubar-toasts, 2026-12-16), which owns it from here.
- 2026-12-28: M28's removal of the drive icon is in every build, with the toasts' release.
- 2026-12-29: M32 to M35 built on `claude/project-thread-wodfm0` behind `PopoverRefreshSwitch` (`DevFlag.popoverRefresh`), off in a release. Inferred: with two limits shown, a third tool's sessions are on the Agents sheet only; a stale limit's age takes the place of its session count; a projected run-out keeps its words in the caption.
- 2026-12-30: M32 to M35 on for release with no switch (owner, for 0.17.7); the row of session tiles is deleted. Native checks: not run.
- Remaining: the real-popover screenshot (AC2).
- Checkout / branch / PR: `tinysift-core`; the spec merged as #137, the popover as #146, popover search order as #147, the item on `feat/menubar-item-rings`.
- Checks run (build 1): see the pull request.
- Blockers: none; the agent's tools cannot generate in this Stitch project, so new renders go through the owner.

/goal The popover and the menu bar item match the owner's picked Stitch renders behind WidgetBoardSwitch, AC1 to AC6 pass.
