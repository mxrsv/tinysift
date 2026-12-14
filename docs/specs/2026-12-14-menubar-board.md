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
| M5 | The popover keeps three strips: SYSTEM (CPU, Memory, Startup disk), CLEAN (Smart Clean's found figure and a way into Review) and AGENTS (limit and sessions). | Each strip's figures come from the board tile's source for the same reading. | AC3 |
| M6 | The search field stays: typing finds an app, a result opens its details or quits it after the existing confirmation. | Today's search behavior (QS-U02 to QS-U05) holds. | AC3 |
| M7 | The top five apps by CPU stay, as a list under the strips; a row opens that app in the window. | Five rows at most, fewer on a short screen, busiest first. | AC3 |
| M8 | Numbers: Stitch renders two variants and the owner picks on the render: (1) label over value as today, redrawn in the board's type; (2) one line with the board's 14 pt ring and the value. Variant 2, if chosen, supersedes DESIGN.md's rule "the item draws numbers only, no graph beside a value" (owner, 2026-11-23). | The chosen variant is recorded here before the item's build. | AC1, AC5 |
| M9 | The popover's structure need not follow today's: order, grouping and arrangement are free; M5 to M7 fix what it holds, not where (owner: the display structure can change and need not look like the current version). | The renders explore layouts, not a reskin of today's cards. | AC1 |

## Inferred, not decided

| Line | Source |
| --- | --- |
| The popover ships behind `WidgetBoardSwitch` and cuts over with the board; with the switch off, the popover and the item are unchanged. | Agent, from master D7 and the Settings spec's pattern |
| Width about 470 pt: one 4x strip (430) plus the strip's 10 pt padding each side, plus a 10 pt inset; the height cap stays 660 pt or the screen's visible height less 34 pt (`PopoverFrameSize`). | Agent, from master D9 and `MenuBarPopoverFrameModel.swift` |
| Nothing cleans or scans from the popover, as today: a tile opens the board window on the surface its board tile opens (its popover or sheet once built, the old page until then); Smart Clean's arrow opens Review and starts nothing. | Agent, from docs/user/desktop.md › Menu bar and master D6 |
| The footer's state words stay, drawn in the board's chip style: "Normal" or the worst warning (`PopoverStatePill`: "Startup disk getting full", "CPU busy", "Mac running hot", "Memory pressure high", "<tool> limit low", "<tool> limit used up", "<tool> limit running out"). | Agent; see Q1, because the board's chip follows `diskFull` only (master D45) |
| `Open TinySift` and Settings stay in the popover; Quit stays in the right-click menu only (FU65). | Agent, from today's footer |
| The Logo style stays a template image without a warning, so the menu bar tints it; the warning stays the filled orange triangle (DESIGN.md › Severity). | Agent, from `MenuBarGlyph` |
| Popover scenes are named by screen and replace today's `popover-*` scenes at cut-over (AGENTS.md: the cut-over deletes the old view and its scenes). | Agent, scene naming rule |

## Data sources

| Part | Figure | Source today |
| --- | --- | --- |
| SYSTEM · CPU | `36%`, "4.3 of 12 cores" | `LookOverviewModel.cpu`, `coresLine`; warming up until two samples |
| SYSTEM · Memory | `62%`, "14.8 of 24 GB" | `LookMemoryModel.reading` |
| SYSTEM · Startup disk | free of total | `OverviewReadings` disk reading, one measurement for every number (AGENTS.md) |
| CLEAN · Smart Clean | found total, scan age | `SmartCleanScanFigures`, `CleanLastScan` (`freshFor` 7 days); "No cleanup scan yet" before a scan |
| AGENTS · limit | "N% of 5-hour limit left" | `CodexLimits`; the Claude limit waits for master D48's switch |
| AGENTS · sessions | logo, project folder, cores | `AgentSessions`, `OverviewAgentsModel.coresText`, `ToolLogo` |
| Top apps | name, CPU, memory | `PopoverReadings.processes` (`MenuBarPopover.swift`), as today's Top Processes |
| Search | matches, CPU, memory, Quit | `PopoverSearchPage` (`MenuBarPopoverSearch.swift`), prompt "Search apps" |
| Footer | state words | `PopoverStatePill` (`MenuBarPopoverFrameModel.swift`) |
| Menu bar item | mark, readings, triangle | `MenuBarGlyph`, `MenuBarItemImage`, `MenuBarReadingsSource` (CPU, RAM, Network, Free disk, Agent limit, Battery, Thermal) |

## Behavior and error cases

- **States to draw:** calm; startup disk almost full; CPU warming up; never scanned; scanning; no agents running; limit low;
  a short screen (fewer top apps rows); search typing, one result, none, waiting, refused; the item's normal, warning,
  unmeasured ("—") and widest readings.
- **Worst-case data:** a long app or project name cuts with "…" and is marked `.mayCutOff()`; a figure never cuts; the
  item's readings keep fixed widths so neighbours in the menu bar never shift.
- **Quit** from a search result goes through the window's existing confirmation (`AppQuit.swift`); nothing is sent before it.

## Acceptance criteria

1. Stitch renders: at least two structurally distinct popover layouts (M9) and both Numbers variants (M8), each reviewed by
   `mock-review` and `kyant-ui-rules` from a fresh read-only agent; the owner picks a layout and a variant, recorded here.
2. Scene renders of the built popover beside the picked render, and a screenshot of the real popover after quitting old
   instances.
3. Logic tests: every popover figure equals its board tile's for the same reading; the top apps list holds at most five rows,
   busiest first; the existing search and Quit tests pass unchanged.
4. Logic test: with `WidgetBoardSwitch.override = false`, the popover and the item draw today's views.
5. `menu-bar-item-*` scenes show the redrawn item in light and dark menu bars; the mark is `LogoMark`; no app icon asset changes.
6. `python3 scripts/check-deletion-calls.py`, `cargo fmt --all --check`, `cargo test --workspace --all-targets --locked`,
   `cargo clippy --workspace --all-targets --locked -- -D warnings`, `scripts/test-native.sh` and
   `node scripts/export-site-metadata.mjs --check` pass.

## Constraints

- Fonts name `TypeScale` steps; colours, radii and opacities name tokens (`check-token-values.py`); text that may be cut says
  so (`.mayCutOff()`); no focus ring.
- The menu bar is 22 pt tall; the item's mark is 16 pt (`MenuBarGlyph.height`).
- Swift owns presentation only; the popover adds entry points, not routes.

## Open questions

- **Q1. The popover's warning words.** The popover warns today about the disk at 85%, CPU, heat, memory pressure and agent
  limits; the board's chip shows only `diskFull` (master D45). Recommended: keep the popover's warnings, drawn as the board's
  chip, because a menu bar glance is where a busy CPU or a low limit is read.

## Status

- Done: 2026-12-14, spec written from the owner's answers (M1 to M9). The current popover and item were rendered from the
  development build for reference (`~/scratch/2026-12-14-menubar-redesign/`, scenes `popover-calm`, `popover-disk-full`,
  `menu-bar-item-logo`, `menu-bar-item-numbers`).
- 2026-12-14: the repository's decisions were copied into Stitch's input file (section 10, master D43). Four renders were
  prompted (layouts A stacked strips, B one strip with Smart Clean first, C a glance row with the apps first, and the item
  specimen with both Numbers variants); Stitch refused every generation with "Precondition check failed", also with a
  minimal prompt and no design system, while reading the project worked. No render exists yet.
- Remaining: Stitch renders (AC1), their reviews, the owner's pick, Q1; then the build.
- Checkout / branch / PR: `tinysift-core`, `docs/menubar-board-spec`, no PR yet.
- Checks run: none yet.
- Blockers: Stitch refuses to generate screens (cause unknown: the account's quota or the service).

/goal The popover and the menu bar item match the owner's picked Stitch renders behind WidgetBoardSwitch, AC1 to AC6 pass.
