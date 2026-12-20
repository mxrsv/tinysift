# The main window is a board of live tiles

Started: 2026-12-13 · Owner: maintainer · Repos: tinysift-core (`macos/`; no Rust or FFI change planned for steps 1 to 3)

## Goal

The main window becomes one **board**: live tiles in five dark strips (SYSTEM, CLEAN, TOOLS, APPS, AGENTS) under a thin
top bar, with no sidebar. Each tile shows one real figure the code already produces and opens its details in a popover or
a sheet. A person sees the state of the Mac and what can be cleaned at a glance, and every former page is one click away.
The board is built region by region behind a development-only switch and replaces the sidebar window only when the owner
turns it on for release.

Why: the owner chose a widget board over the sidebar-and-pages dashboard on 2026-12-13, taking CoolDock's structure (a dock
of tiles), not only its tokens, after rounds of Stitch renders.

Visual rules live in [DESIGN.md › Board](../../DESIGN.md#board). The Stitch
renders and their input file are evidence (see [Sources](#sources)); this spec is the record of decisions.

## Scope

- The board window: top bar, five strips, every tile and its states, in the dark appearance.
- The "…" menu and Edit Board.
- The Agents tab and an agent session's popover (D125 to D127), and Settings' S11 switch ahead of the Settings redesign (D128).
- The CPU and Memory popovers, the Empty Trash confirmation, the Smart Clean Review sheet (which is also CLEAN's More).
- The Startup disk sheet (content approved, D31; render seen and reviewed on 2026-12-13).
- The development-only switch and the cut-over that deletes the sidebar window.
- Settings, redesigned in the board's look behind the same switch: owned by its own spec,
  [Settings looks like the board and reaches deeper](2026-12-14-settings-redesign.md); the cut-over waits for it.
- The menu bar popover and item, redesigned as a mini board behind the same switch: owned by its own spec,
  [The menu bar popover and item look like the board](2026-12-14-menubar-board.md); the cut-over waits for it.

## Out of scope

- The light appearance: designed later (D7); the board stays behind the switch until then.
- A product rename to "Sift" (D3).
- The remaining sheets (Large Files, Duplicates, Projects, Docker, Browsers, Applications, Login
  Items, the full process list), motion timing, and narrow-window wrapping: each is
  designed before its build step.
- Changes to cleanup, consent or the FFI. The board calls the operations the app already has.
- Moving a tile to another strip (D4).

## Decisions

All decisions are the owner's, 2026-12-13, on Stitch renders, unless dated otherwise.

| ID | Owner's decision (confirmed, in English) | Requirement | Acceptance check |
| --- | --- | --- | --- |
| D1 | A widget board instead of a sidebar and pages; take CoolDock's structure, not only its tokens. | The main window draws the board; no sidebar. | AC3, AC12 |
| D2 | The top bar holds the wordmark, a segmented control `Board · Agents`, a warning chip and a circular "…" button. No Clean tab; no `+` (customizing lives in "…" › Edit Board). | Top bar with exactly these four parts. | AC3 |
| D3 | The top-bar wordmark stays "TinySift", not "Sift"; a product rename is a separate decision. | Wordmark text is "TinySift". | AC3 |
| D4 | Edit Board: drag to reorder tiles within their own strip, hide or show any tile, reorder strips. A tile never moves to another strip; free drag across strips is deferred. | Reorder is per strip; no cross-strip drop. | AC7 |
| D5 | Monochrome white on black; colour appears only on live data. | Only the roles in DESIGN.md › Board › Colour roles take colour. | AC3 |
| D6 | Details open in a popover or a sheet from a tile, never inside the tile. | No tile expands in place. | AC3 |
| D7 | Build the dark appearance only first; the light appearance is designed later, and the board stays behind a development-only switch until then. | `WidgetBoardSwitch` on only in development builds; the released app keeps the sidebar window. | AC1 |
| D8 | Green marks only the Smart Clean total and a small dot before a cleanable caption; coloring every size green was rejected (round 2). | Green on those two marks only. | AC3 |
| D9 | Every tile is 100 pt tall; more content means a wider tile (1x 100, 2x 210, 3x 320, 4x 430), never a taller one. | Tile height is fixed; width is one of four classes. | AC4 |
| D10 | Tiles keep their width class; strips hug their tiles and are centred in the window; tiles never stretch; each strip's label sits above its own strip. | Layout as stated. | AC4 |
| D11 | Tile anatomy: a context row (14 pt glyph or real app icon, then the label), then one value and one caption as a tight group, plus at most one graphic. | Every tile follows it. | AC3 |
| D12 | Icons: a monochrome white SF Symbol from `SmartCleanGroupSymbol`, no coloured page tiles; the real app icon only where the tile is one app (Xcode, Docker, agents through `ToolLogo`); one 14 pt box; no icon mosaics. | As stated. | AC3 |
| D13 | Five strips, one rule per strip (SYSTEM live, no scan; CLEAN only Smart Clean cards adding up to its total; TOOLS own scan, own sheet, not in the total; APPS; AGENTS). Every old sidebar page has a tile. | Strip contents per [Tiles and their data](#tiles-and-their-data). | AC5 |
| D14 | The second 5-strip render ("Sift — Main Board", four rows, real figures, per-account limits) is the reference board. Fix at build, not in the mock: one baseline per strip (Smart Clean's value sits about 25 pt high), row 3 is wider than the rest (Applications may drop to 1x), 2x labels sit about 5 pt low, App caches' icon mosaic and Codex's generic glyph. | The build matches the reference with those fixes. | AC3, AC12 |
| D15 | CLEAN shows Smart Clean 3x, the four biggest groups by size (1x each), then a 1x More ("+18", "groups") summing the rest, so the strip adds up to the total. | As stated. | AC5 |
| D16 | TOOLS and APPS share one row, TOOLS left, each with its own label; the board reads as four rows. | As stated. | AC4 |
| D17 | Only real figures: a tile shows a figure the code already produces, in the code's unit; no figure yet is a state ("Scan", "Scanned 2 days ago"); figures from a scan say how old they are. | No invented or placeholder numbers. | AC5 |
| D18 | CPU and Memory tiles: the big value ("36%") with its caption ("4.3 of 12 cores") on the strip's baseline; the glyph is a 14 pt ring at the same level (cyan, purple; round caps; 10% white track). No value inside a ring, no corner ring. | As stated. | AC3 |
| D19 | Undo appears only where the code has it (Large Files, Duplicates, Browsers). Smart Clean and its groups have no Undo; their result says "drag it out of the Trash to keep it", as today. Amended 2026-12-16 by D77: the Result sheet does not say it. | No new Undo. | AC9 |
| D20 | Sheets are designed anew in the board's style, one by one; they do not port the old pages' layout. | Each sheet has its own approved render before its build; D201 drops it for two. | AC12 |
| D21 | Order of the missing screens: "…" menu and Edit Board, CPU and Memory popovers, Empty Trash confirmation, CLEAN's More; then the other sheets and the Agents tab. | Design order. | n/a (process) |
| D22 | The Pressure tile opens the Memory popover; there is no separate Pressure popover. | As stated. | AC8 |
| D23 | The "…" menu holds Edit Board, Search (⌘K) and Settings… (⌘,). Check for Updates, Help and Quit stay in the macOS menu bar. Search keeps ⌘K and its modal; no search button in the top bar. | As stated. | AC6 |
| D24 | Edit Board edits in place: the top bar shows Edit Board, Reset Board and Done instead of the segmented control and chip; each tile gets "−" and drags within its strip; strips reorder with their label's arrows; hidden tiles wait in a HIDDEN tray with "+"; a right click offers Move Left, Move Right and Hide. | As stated. | AC7 |
| D25 | Tiles the app generates are locked in Edit Board (CLEAN's children and More, agent sessions): no "−", no drag, no lock glyph; a gray note beside the strip label says why once per strip (CLEAN "Groups sort by size after each scan", AGENTS "Sessions come and go"). Fixed tiles stay editable. | As stated. | AC7 |
| D26 | Reorder works per row; TOOLS and APPS move together with one pair of arrows; the first row cannot move up nor the last down; an edge tile's Move Left or Move Right is disabled. (Accepted recommendation.) | As stated. | AC7 |
| D27 | CPU and Memory popovers open below their tile, arrow up, board not dimmed; Esc or a click outside closes them. Content: the main figure and caption, one graphic (CPU: usage over the last hour, cyan line from the machine record; Memory: "Where it went" as one bar of apps, wired, compressed and macOS adding up to the used figure, legend 2 × 2 with swatches), the top five apps, and "Show all processes" opening a sheet (designed later). A row's Quit appears on hover and goes through the existing confirmation; Force Quit lives only in the sheet. They replace "Open CPU" and "Open RAM". | As stated. | AC8 |
| D28 | Empty Trash: a centred `ConfirmDialog` over the dimmed board, never a popover; the app's copy (title "Empty the Trash?", message from `CleanCopy.confirmation`); no list of the Trash's contents; Cancel is the default for Return and Escape; "Empty Trash" is the red button. | As stated. | AC10 |
| D29 | CLEAN's More opens the Smart Clean Review sheet scrolled to the groups after the top four; one list, one place to tick; no separate More sheet. | As stated. | AC9 |
| D30 | Review sheet: one flat list of groups, largest first, a quiet divider after the top four ("Not on the board · 18 groups"); each group keeps its `CleanCatalog` safety pill in small gray text, "Can't undo" in red text; ticks start as the code sets them (`tickedAhead`); report-only groups show a size and no checkbox; the footer splits the selection ("X to the Trash · Y removed for good") before "Clean <selected>", which opens the confirmation. | As stated; consent contract unchanged. | AC9 |
| D31 | Startup disk sheet: opened by the Startup disk tile and the disk chip; a summary (free of total, 24 h change, "Full in about N days" when known, Smart Clean's found figure with a way into Review), then Measure Disk's seven groups largest first and "Not measured", in the code's words; never measured shows an intro and "Measure Disk", and opening never starts a measurement; drill-down in place with a breadcrumb and Back, no stacked sheets; gray shades, "Not measured" hatched; read-only, Reveal in Finder on hover. | As stated. | AC11 |
| D32 | Never scanned: CLEAN shows the Smart Clean tile alone at 3x (no ranking before a scan). At rest there is no popover; the Full Disk Access popover opens only after the arrow is pressed and only while the question stands. | As stated. | AC6 |
| D33 | No welcome step: the board opens directly on first launch; the first-launch "Set up permissions" step (`PermissionCopy.introTitle`, shown after `WelcomeLookPage`'s look picker) goes, with the board, behind the switch. Full Disk Access is asked only by the first-scan popover and from Settings › Permissions. | As stated. | AC6 |
| D34 | While scanning, Smart Clean's progress bar is white; green stays for results only. | As stated. | AC6 |
| D35 | On a rescan, CLEAN's children and More keep their last figures dimmed and swap when the scan ends; no dashes. | As stated. | AC6 |
| D36 | A tile whose tool is not on this Mac (Docker, Homebrew, Claude Code, Codex) stays and says so in the app's words ("Docker isn't on this Mac"); it is not hidden automatically. | As stated. | AC6 |
| D37 | A Smart Clean scan that finds nothing leaves the Smart Clean tile alone in CLEAN: "Nothing to clean", "scanned just now". The strip stays. | As stated. | AC6 |
| D38 | Errors show on their own tile, never in the top-bar chip (the chip is for machine alerts such as the disk): last figure dimmed, a small orange triangle with "Scan failed", a click opens a popover with the reason and "Scan Again"; unreadable live readings say "Unavailable". | As stated. | AC6 |
| D39 | Clean partly failed: the result sheet adds a "Stayed" section, one line per cause in the app's words (`CleanRunFailures.swift`) with its one action; freed, moved to the Trash and stayed are separate figures. | As stated. | AC9 |
| D40 | Option A of 2026-12-13: the board looks like Stitch to the eye. Its colours stay Stitch's; the white label on a System Blue button is accepted as macOS's own push-button convention (4.0:1), recorded as a board exception; the red destructive button takes the app's `Theme.destructiveFill` instead of `#FF383C`. | Board tokens carry Stitch's colours; blue buttons use `NSColor.systemBlue` with a white label; the Empty Trash button uses `Theme.destructiveFill`. | AC2, AC3 |
| D41 | Option A: no Inter. Words draw in SF Pro and numbers in SF Pro Rounded; Stitch's px sizes are read as drawn sizes and take the nearest `TypeScale` step: 11 → `caption`, 12 → `body`, 13 → `label`, 20 → `title`, 28 → `figure`. | Every board text names one of these steps; no new font or size. | AC3, AC13 |
| D42 | Option A: when a row of strips does not fit the window, it wraps strip by strip (APPS drops below TOOLS); a strip never splits and a tile never shrinks. | Rows wrap by strip at narrow widths, down to the 1024 pt minimum. | AC4 |
| D43 | The repository is the source of truth: this spec and DESIGN.md are authoritative. The scratch design file (`.stitch/DESIGN.md`) is only Stitch's input; changes flow one way, from the repository to the scratch file, before a Stitch session (owner, 2026-12-13). | A decision is recorded here first; a Stitch session starts by copying the repository's rules into the scratch file; nothing is read back from it as a decision. | n/a (process) |
| D44 | DESIGN.md changes incrementally while the board is behind the switch: the Board section sits beside the current rules, which stay because the released app still has the sidebar. Shared rules (TypeScale, no focus ring, `.mayCutOff()`, radii, contrast) apply to the board too. At cut-over, the same commit removes the sidebar, page and old Overview rules and drops the development-only label from Board (owner, 2026-12-13). | As stated. | AC12 |
| D45 | The top-bar disk chip follows the `diskFull` alert: its words, its level (95% used by default, settable from 86% to 99%) and its on/off switch. The menu bar's 85% "getting full" does not show the chip (owner, 2026-12-13, Q9). | The chip shows exactly when `AlertKind.diskFull` would fire; turned off, no chip. | AC6 |
| D46 | A CLEAN child's caption is its group's `CleanCatalog` safety pill ("Rebuilds itself", "Downloads again"), so the board shows the risk class; no new caption copy (owner, 2026-12-13, Q10). | Child captions read from the catalogue's pill. | AC5 |
| D47 | A TOOLS tile's scan age joins its caption ("23 · 2 days ago"); when it does not fit the tile's width, the age moves to the tile's popover (owner, 2026-12-13, Q17). | Every scan-backed TOOLS figure shows its age on the tile or in its popover. | AC6 |
| D48 | The Claude limit tile is not built until the request `ClaudeUsage` sends to `api.anthropic.com` sits behind a switch the user can see and turn off (PRODUCT.md); AGENTS ships with sessions first. When two accounts share a tool, each limit tile names its account (owner, 2026-12-13, Q13). | No Claude limit tile before that switch exists; account name shown when accounts share a tool. | AC5 |
| D49 | The board window opens at a size that hugs the board, not at the sidebar window's 1440 × 850: the Stitch frame left about 200 pt empty on each side, and tiles never stretch, so a wider window only adds empty space (owner, 2026-12-13). | Default width = the widest row (TOOLS and APPS, 1030 pt with Docker) + 40 pt on each side, 1110 pt; default height = the top bar, four rows and their gaps, about 720 pt; both computed from `BoardLayout`, not typed. The user can still resize; the minimum stays 1024 pt wide (D42 wraps APPS below TOOLS there). The sidebar window keeps its sizes. | AC4 |
| D50 | **Superseded on 2026-12-14 by D52.** The board window has a minimum size and cannot be shrunk all the way down (owner, 2026-12-14, Q24). The minimum is the whole board, the D49 default size, so the board never wraps, clips or scrolls. | While `WidgetBoardSwitch` is on, the window's minimum width and height are `BoardLayout.minimumWindow` (= `defaultWindow`); the sidebar window's minimums are unchanged. | AC4 |
| D51 | A CLEAN group whose name does not fit a 1x tile's label takes a short board name (`Xcode`, `Logs`, `Fonts`, `Site Data`, `Installers`, as the renders' `Xcode` does); VoiceOver still says the whole name. The green dot is dropped only where the catalogue pill leaves it no room (`Downloads again`, `Large downloads`) (owner, 2026-12-14, Q23). | `CleanCatalog.boardNames` holds a short name for every group whose `cardNames` name is wider than the label's room; no CLEAN label cuts. | AC3 |
| D52 | The board's strips scroll vertically, only when the window is shorter than them (the minimum width wraps APPS below TOOLS into a fifth row); the top bar stays (owner, 2026-12-14, Q24, chosen again over D50 when the two met). | One `ScrollView` in `BoardView`, listed in `scripts/scroll-view-sites.txt`; the minimum height stays four rows. | AC4 |
| D53 | Memory's "Where it went" has three parts: apps, compressed and macOS, where macOS is the wired memory the app already calls macOS (`RAMComposition`), so every part has a source in core; this replaces D27's four parts (owner, 2026-12-14, Q11). | The bar and its legend show three parts that add up to the used figure. | AC8 |
| D54 | **CLEAN group popovers superseded on 2026-12-16 by D79; an agent session's popover stays (D61).** A group popover (Xcode, Homebrew, AI models, App caches, Trash, Updates, each agent) and the Review sheet share one selection per scan; the popover's button names the ticked part of its group ("Clean 7.3 GB"), not the group's whole figure (owner, 2026-12-14, Q3). | Ticking in either place changes the other; a popover's button size is the sum of its group's ticked items. | AC9 |
| D55 | The Review sheet's footer reuses the parts and words of the code's confirmation (`CleanCopy` split parts, "at most" for what a tool prunes) instead of D30's two parts; a group cleaned by a tool says "up to" on its tile (owner, 2026-12-14, Q12). | Footer parts and words come from `CleanCopy`; tool-run groups read "up to". | AC9 |
| D56 | Smart Clean's bar is one full green, its segments split by 2 pt gaps in the children's order, never by falling opacity (owner, 2026-12-14, Q21). | Every segment reaches 3:1; segments follow the children's order. | AC3 |
| D57 | Reset Board acts at once with no confirmation and offers Undo in place for the rest of the session (owner, 2026-12-14, Q18; the session is Edit Board's, D121). | Reset Board then Undo restores the previous layout; no dialog. | AC7 |
| D58 | Smart Clean cannot be hidden: its tile has no "−" in Edit Board, so CLEAN always keeps a way to scan (owner, 2026-12-14, Q19). | No hide control or menu item on the Smart Clean tile. | AC7 |
| D59 | The selected tile keeps its 2 pt blue ring: it marks a state (selection), not keyboard focus, which stays a tint (`statsActivatable`); `ConfirmDialog` keeps its own default-button face (owner, 2026-12-14, Q6). | The app's no-focus-ring rule holds; the ring shows only on the selected tile. | AC3 |
| D60 | The remaining sheets (Large Files, Duplicates, Projects, Docker, Browsers, Applications, Login Items, the full process list, group popovers beyond the Xcode recipe) are each designed before their build in step 5, in D21's order; until then their tile opens the old page (owner, 2026-12-14, Q1; superseded by D68: a toast instead; amended by D201). | No sheet is built without its approved render, except D201's two. | AC12 |
| D61 | The Agents tab is designed before the cut-over and the AGENTS strip ships first. The tab gives a home to what the Agents page does today: moving a worktree to the Trash (`AgentWorktreesCard`; superseded by D124: worktrees stay on the Projects sheet), the Claude limits offer (`ClaudeLimitsOffer`) and the weekly limit (owner, 2026-12-14, Q2). | The cut-over waits for the built Agents tab. | AC12 |
| D62 | The light appearance is designed once steps 1 to 4 are built, before the cut-over (owner, 2026-12-14, Q4). | The cut-over waits for the light appearance. | AC12 |
| D63 | The board keeps CoolDock's structure (D1); before the cut-over the real window is compared with CoolDock's landing side by side, and any detail that reads as CoolDock changes (owner, 2026-12-14, Q5). | A side-by-side comparison is recorded before the cut-over. | AC12 |
| D64 | Every capability of the sidebar window gets a "kept → where" line in this spec before the cut-over, or the owner's OK to drop it. The inventory so far: rescan after results (⌘R, `LookRescanButton`; Smart Clean's arrow opens Review once results exist), folder scope for Smart Clean, Large Files, Duplicates and Storage (`FolderScope`), the held-app line ("Quit Safari and Arc to scan Browser Caches", `SmartCleanHeldQuit`), CPU and Memory history ranges, drag-to-quit (`DropToQuitZone`), and D61's Agents items (owner, 2026-12-14, Q15). | Each item has a line or an OK. | AC12 |
| D65 | The welcome page's look picker ("Choose a look", `WelcomeLookPage`) goes with the welcome step (D33); the look stays in Settings. The board's Liquid Glass look is undesigned (owner, 2026-12-14, Q20). | With the switch on, first launch shows no look picker; Settings still offers it. | AC6 |
| D66 | While `WidgetBoardSwitch` is on, the board's sizes (D49, D52) win over both sets of `WindowPolicySwitch` (`WindowLayout.policy`); the window policy is settled for the board before the cut-over (owner, 2026-12-14, Q22). | With both switches on, the window opens at `BoardLayout.defaultWindow`. | AC4 |
| D67 | Every line the agent proposed in [Kept → where](#kept--where-d64) is accepted, the five drops included: Overview's warning count, the sidebar's update box, Overview's status line and pill actions, drag-to-quit, and "What Smart Clean checks" (owner, 2026-12-14, D64). | The board keeps each capability where its line says; the five dropped capabilities have no home. | AC12 |
| D68 | While `WidgetBoardSwitch` is on, the board is the whole window: no tile, sheet, popover, menu bar item, Search result or notification opens a sidebar page. A page the board has no sheet for yet stays shut, the window stays on the board (an open sheet stays open), and a toast says `<Page> isn't on the board yet.` This supersedes D60's "until then their tile opens the old page" (owner, 2026-12-14). | `AppState.screen` never leaves `.overview` with the switch on (`BoardScanTests`). | AC12 |
| D69 | A tile's label draws brighter and heavier so tiles are easier to tell apart: `caption` at the title weight (semibold) in `ink` (`Board.tileLabel`, 13.3:1 on `Board.tile`, was `ink2` at the value weight, 10.1:1); size, glyph and strip labels stay. Chosen from four renders (brighter, heavier, both, bigger); `body` cut four 1x labels. At semibold `App Caches` (64.3 pt) passes the 64 pt label room, so by D51 it takes the board name `App Cache`. The released menu bar popover keeps the older label until the board is on for release (owner, 2026-12-15). | Every 1x label fits at semibold (`BoardStripsTests`). | AC3 |
| D70 | The Smart Clean Result sheet opens by itself over the board when a clean ends, as Done does today (owner, 2026-12-15). | A finished run shows the Result sheet without a click. | AC9 |
| D71 | The Result sheet has no "Left to clean" table: one line with what is left and Review, which opens the Review sheet, so ticks live in one place (D29) (owner, 2026-12-15). | One "Left to clean" line; no ticks on the Result sheet. | AC9 |
| D72 | (The Trash figure's words amended by D83 on 2026-12-16: `moved to the Trash`.) The Result sheet leads with the freed figure in green, with "in the Trash" (and Empty Trash) and "stayed" smaller beside it, then Free now (owner, 2026-12-15). | Three separate figures, the freed one first and green (D39). | AC9 |
| D73 | The Result sheet's Stayed lists one row per cause in the app's words with its one action, always open, not folded (owner, 2026-12-15). | One row per `CleanFailureGroup`, each with its action. | AC9 |
| D74 | Every board sheet moves as it opens and closes, the Result sheet included: the dimmed board fades in while the card fades in and rises 16 pt, within `slow`; closing, or another sheet taking its place, fades it out within `base`. Reduced motion keeps only the fades. Popovers and the confirmation dialog keep the motion macOS and `ConfirmDialog` already give them (owner asked for motion on every sheet, 2026-12-15; the rise stays inside DESIGN.md's `distance`, inferred). | `BoardLayout.sheetRise` is at most `Motion.distance` and 0 under reduced motion (`BoardTests`); watched on the running build with and without reduced motion (DESIGN.md › Motion › Review). | AC3 |
| D75 | The Result sheet hugs its content: 760 pt wide like every board sheet, as tall as its parts and at most 85% of the window, so a run with nothing left over leaves no empty card (owner, 2026-12-16). | `BoardSheetFrame` takes the Result sheet's height from its content, capped at the sheets' 85%. | AC9 |
| D76 | When a run freed nothing (every item went to the Trash, or nothing could be removed), the largest non-zero figure of "in the Trash" and "stayed" leads, in white; a green `0 KB` never leads. When something was freed, D72 holds: freed leads, green (owner, 2026-12-16). | The lead figure is freed when it is above zero, else the larger of the Trash and stayed figures; green only on freed. | AC9 |
| D77 | The Result sheet does not say "drag it out of the Trash to keep it": AGENTS.md forbids describing a move to the Trash as recoverable (Finder may delete later), and the live Done view never drew it (`CleanCopy.restoreFromTrash` has no caller there). Its Trash line is the code's `<size> moved to the Trash` with Empty Trash. D19's "no new Undo" stands (owner, 2026-12-16). | No restore promise on the Result sheet. | AC9 |
| D78 | A running clean shows on the Smart Clean tile the way its scan does, with no render: the value is what the run has processed so far, in white (`processedText`); the caption is `Cleaning · N of M · P%` (`SmartCleanRefreshRun`); the white bar (D34) fills by the meter's level; the whole tile is Stop (`CleanState.cancel`). While macOS's password dialog holds the run, the caption reads `Waiting for authentication…` and Stop is held, as on the page. CLEAN's children and More keep their figures dimmed until the report, as on a rescan (D35) (owner, 2026-12-16: follows the scanning tile, no render). | The tile's cleaning state reads the same meter and words as the page's Cleaning band; Stop is off while authentication waits. | AC6, AC9 |
| D79 | No CLEAN group popovers: a CLEAN child tile opens the Review sheet at its row with that group's items open (D80), so ticks live in one place (D29). This supersedes D54's group popovers and the "Sift — Xcode Popover" render; an agent session's popover (D61, track C) is not a group popover and stays (owner, 2026-12-16). | `BoardTarget.cleanGroup` opens the Review sheet at the group's row, open; no popover is built for a CLEAN group. | AC9 |
| D80 | A Review row opens its group's items inside the row, in place of `›` to the old page (D67); one group is open at a time, and opening another closes it (owner, 2026-12-16). | One open group at most; the row's control discloses, never navigates. | AC9 |
| D81 | An open group lists its ten largest items, then `Show N more · <size>`, which lists the rest inside the row (owner, 2026-12-16). | At most ten items before `Show N more`; the shown items plus the rest add up to the group's figure. | AC9 |
| D82 | The renders "Sift — Result Sheet — Stayed", "Sift — Result Sheet — All clean" and "TinySift — Review Sheet — App Caches" are approved as the comparison for their build; where a render departs from this spec, the spec wins, and the review's findings are build lines under "Inferred, not decided" rather than render fixes (owner, 2026-12-16, as for step 4 on 2026-12-14). | Each build matches its render except where a spec line says otherwise. | AC3, AC9 |
| D83 | The Result sheet's Trash figure reads `<size> moved to the Trash`, the code's `trashLine`, not D72's "in the Trash": it is what this run moved, not the whole Trash, which Empty Trash empties (owner, 2026-12-16). | The Trash figure's words are `CleanDoneModel.trashLine`'s. | AC9 |
| D84 | A closed Result sheet can be opened again: while the run's report stands (until the next scan drops it, as Done today), the Review sheet's header carries one line, `Last clean: <freed> freed · <stayed> stayed`, with a control that reopens the Result sheet (owner, 2026-12-16). | The line shows exactly while `SmartCleanRefreshDone.make` returns a result; its control opens the Result sheet with the same figures. | AC9 |
| D85 | `Show N more · <size>` draws in white with a chevron, not in System Blue: blue text on a row reads 4.0 to 4.4:1, under the 4.5:1 text rule, and D40's exception covers only a white label on a blue button (owner, 2026-12-16). | The line meets 4.5:1. | AC3 |
| D90 | Track B's tool sheets (Large Files, Duplicates, Projects, Docker, Browsers) take the Review sheet's recipe, not a hero per sheet: a header with the title, `<figure> found · scanned <age>`, Scan Again (⌘R; Stop while a scan runs) and Close; a summary card with the figure and one bar; one flat list of 52 pt rows; a footer over a 1 pt rim with the selection's words and the blue button naming its action and size (owner, 2026-12-16, track B Q1). | Every tool sheet has these four parts in this order. | AC12 |
| D91 | In a tool sheet an item's details open inside its row, as D80 does in the Review sheet, one row at a time: a Duplicates group's copies (with the kept copy and its choice), a project's folders, a browser profile's parts, a large file's facts (owner, 2026-12-16, Q2). | No item opens a level, a modal or a second sheet; one row open at most. | AC12 |
| D92 | After a move to the Trash (Large Files, Duplicates) or a Browsers clean, the result is one line under the sheet's header with its figures, Undo where the code has it (D19) and Empty Trash where files went to the Trash; it stays until the next scan or its close, as long as the code's Undo lasts, not as a 4-second toast (owner, 2026-12-16, Q3). | The result line and its Undo last until the next scan or a close. | AC9 |
| D93 | A tool sheet's filters are one row of chips under the summary card, each with its count, showing only kinds that have items: Large Files' kinds with its size floor as the last chip (a menu: 100 MB, 500 MB, 1 GB), Duplicates' kinds, Projects' All and Sleeping (owner, 2026-12-16, Q4). Projects' kind chips: D232, D233, D237. | Filters are chips, never only in a menu. | AC12 |
| D94 | Opening a tool sheet never starts a scan, as D31 for the disk: a sheet never scanned says what it looks at and that it is read-only, with Scan; a scan keeps running when the sheet closes, and its tile shows the progress. Applications and Login Items load on their own, as today (owner, 2026-12-16, Q5). | Opening a tool sheet reaches no scan. | AC11 |
| D95 | The Duplicates sheet's result line has Empty Trash, as Large Files' has, through D28's dialog: the old page's words sent the user to the Trash with no control, and the board has no Trash tile (owner, 2026-12-16, Q6). | Empty Trash on the Duplicates result line opens D28's dialog. | AC10 |
| D96 | The Browsers sheet has a segmented control `Clean · Extensions · Open tabs`. Clean lists profiles grouped by browser, a row opening its three parts (Space, Offline site data, Privacy) with ticks (D91); Extensions and Open tabs are lists with no tick (owner, 2026-12-16, Q7). | Ticks exist only under Clean. | AC12 |
| D97 | Applications' uninstall review takes the Applications sheet's place in the same frame, titled `Uninstall <app>` with Back to the list: it stays a sheet (Kept → where) and never stacks (D31); when it ends, the list shows its result line with Show Details (owner, 2026-12-16, Q8). | One sheet frame at a time; Back returns to the list. | AC12 |
| D98 | Login Items keep the Undo the code offers after a switch turns an item off: D19 forbids a new Undo, not an existing one, and the Kept → where row lists it (owner, 2026-12-16, Q9). | The Login Items sheet offers Undo where `LoginItemsState` does. | AC9 |
| D99 | The full process list is one `Processes` sheet, 760 pt like every board sheet, with a `CPU · Memory` switch; an app's or a process's detail opens as a level of the same sheet with a crumb (`Processes › Chrome`) and Back (⌘[), not beside the table, because the old 400 pt panel leaves no room for it (owner, 2026-12-16, Q10). | Show all processes opens this sheet on the popover's measure; the detail is a level. | AC8, AC12 |
| D100 | The CPU page's `Top by CPU` and the Memory page's `Memory by Application` treemap are dropped: the sheet's table, sorted by the measure, shows what uses the most, and the popovers keep their top five (owner, 2026-12-16, Q11; a drop under D64). | Neither is drawn on the board. | AC12 |
| D101 | The Processes sheet's Memory breakdown is D53's three parts (apps, compressed, macOS) plus free, so it agrees with the Memory popover; agents show through the table's Agents tab. CPU's keeps apps, agents, macOS and idle (owner, 2026-12-16, Q12). | Memory's parts and free add up to the whole RAM; the parts equal the popover's. | AC8 |
| D102 | The Startup disk sheet's folder level: a folder item opens its own level, measuring that folder when pressed (read-only, with Stop); the crumb grows and Back goes up one level (⌘[); a folder row's menu holds Open in Finder, Quick Look, Reveal in Finder, Copy Path, Clean Inside This Folder and Find Large Files Here; the header's `⋯` adds Choose Folder… and Search Folders. This supersedes the inferred line that a folder item does not open its own level (owner, 2026-12-16, Q13). | A folder item opens a level; opening the sheet still starts no measurement (AC11). | AC11, AC12 |
| D103 | Clean Inside runs Smart Clean on that folder (`SmartCleanFolder`, its own state beside the whole Mac's) and the Review sheet takes the disk sheet's place with a scope chip (`~/Projects ×`, whose × returns to the whole Mac); the Smart Clean tile keeps the whole Mac's result. Find Large Files Here opens the Large Files sheet with the folder's chip and scans that folder (owner, 2026-12-16, Q14). | A folder's Smart Clean never changes the tile's figures. | AC9, AC12 |
| D104 | A tool sheet's result line has no ×: it stays until the next scan, and closing and reopening the sheet keeps it, so Undo is never dropped by a dismiss (the code's `dismissNotice` clears the move's Undo) (owner, 2026-12-16, Large Files review Q1). | No dismiss control on a result line that carries Undo. | AC9 |
| D105 | The `All` chip has no count, as in the code; the Virtual machines chip carries `listed only, not in the total`, so the chips never contradict the summary's file count (owner, 2026-12-16, Q2). | `All` shows no number. | AC5 |
| D106 | Each figure shows in one place on a tool sheet: the header's caption names the scope and the age (`Home folder · scanned 2 days ago`, later the folder's chip); the summary card holds the found figure, its bar and `<size> picked` as the bar's legend; the footer reads `N of M picked` with no size; the button names the size. This refines D90's header caption (owner, 2026-12-16, Q3). | No figure repeats between header, card and footer. | AC12 |
| D107 | An open Large Files row has no Move to Trash… of its own: a file moves only by its tick and the footer's button, so one button never acts on a different set than the ticks (owner, 2026-12-16, Q4). | No per-row move control. | AC12 |
| D108 | A tool sheet's group lists ten items, then `Show N more · <size>` (D81, D85), not the old page's five (owner, 2026-12-16, Q5). | At most ten rows per group before `Show N more`. | AC12 |
| D109 | "TinySift — Large Files Sheet" and "TinySift — Large Files Sheet — Moved" are approved as the comparison for the Large Files sheet's build: where a render departs from this spec, the spec wins, and the review's findings are build lines under "Inferred, not decided", as D82 (owner, 2026-12-16, Q6). | The build matches the renders except where a spec line says otherwise. | AC3 |
| D110 | After a Duplicates move the remaining groups can be ticked and moved again while the result line and its Undo stay; Undo restores the last move only, as Large Files'. Today's code locks the list until the next scan or a dismiss (`DuplicatesState` `.done`), and D104 removed the dismiss, so the build lets `.done` edit while the last run stands (owner, 2026-12-17, Duplicates review Q1). | Ticking and moving work after a move; Undo puts back only the last move. | AC9 |
| D111 | Every board sheet says `selected` for what is ticked, as the Review sheet does (`6.2 GB selected`, `2 of 5 selected`, `Nothing selected`); Large Files' `picked` becomes `selected`. This sets D106's words (owner, 2026-12-17, Q2). | No board sheet says `picked`. | AC12 |
| D112 | In an open Duplicates group each copy line offers Quick Look and Reveal in Finder for that copy on hover or keyboard focus (Space is Quick Look), so the user can compare before choosing the copy to keep; the render's two buttons at the group's foot go (owner, 2026-12-17, Q3). | The actions name one copy; read-only. | AC12 |
| D113 | "TinySift — Duplicates Sheet" and "TinySift — Duplicates Sheet — Moved" are approved as the comparison for the Duplicates sheet's build, with the review's findings as build lines, as D109 (owner, 2026-12-17, Q4). | The build matches the renders except where a spec line says otherwise. | AC3 |
| D114 | The Projects sheet draws no coloured state dots: a project's and a worktree's state are the code's gray words (`Sleeping · 5 months ago`, `Active · Today`, `Not checked`, `Merged`, `Managed by Codex`), and a locked worktree shows a lock with its reason on hover or focus. The old page's green, blue, orange and red dots would break D5 and D8 (owner, 2026-12-17). Under a kind chip: D239. | No colour on a Projects row's state. | AC3 |
| D115 | After a Projects clean the result is the same line under the header as D92's, with no Undo (D19) and no × (D104): `<size> moved to the Trash` with Empty Trash, and a refusal or a stop in that line in the code's words; it replaces the old hero's `Cleaned` figure and stays until the next scan (owner, 2026-12-17, Projects review Q1). | Every tool sheet reports its run in one result line. | AC9 |
| D116 | "TinySift — Projects Sheet" and "TinySift — Projects Sheet — Confirm" are approved as the comparison for the Projects sheet's build, with the review's findings as build lines, as D109; the confirmation is the built `ConfirmDialogCard`, not the render's card (owner, 2026-12-17, Q2). | The build matches the renders except where a spec line says otherwise. | AC3 |
| D117 | After a Docker removal the sheet does what the code does: removed rows leave the list, each kind recounts, and the list stays locked until the next scan, because removing a container changes which images are locked; the footer's one button becomes Scan Again (⌘R), not a disabled Clean (owner, 2026-12-17, Docker review Q1). | No removed row on the sheet; after a removal the footer's button is Scan Again. | AC9 |
| D118 | Volumes' `Comes back: no. It holds data` carries a white warning triangle, so the sign that a volume's data is lost survives without the code's orange, which the board's colour roles do not list (owner, 2026-12-17, Q2). | A neutral triangle on Volumes' caption; no orange. | AC3 |
| D119 | When Docker's runtime is not running, the sheet offers `Open <runtime>` beside Scan Again: it only opens the app, and the header's caption names the runtime alone so the title is not said twice (owner, 2026-12-17, Q3). | The not-running state has Open and Scan Again. | AC6 |
| D200 | "TinySift — Docker Sheet", "— Done" and "— Not running" are approved as the comparison for the Docker sheet's build, with the review's findings as build lines, as D109. Track B's decision IDs run on from D200 to D249 once D90 to D119 are used up (owner, 2026-12-17, Q4). | The build matches the renders except where a spec line says otherwise. | AC3 |
| D201 | Login Items and the Startup disk sheet's folder level get no render: they follow the frame the four approved tool sheets set (760 pt, the header's scope and age, the result line with no ×, ten rows then `Show N more`, `selected`, `ConfirmDialogCard`; D104, D106, D108, D111, D116). Before each build the agent reads that page's code and asks the owner the sheet's own questions in one round, as the render reviews did; the owner judges the build on a real-window screenshot of a development build. Applications and the Processes sheet keep a render each, because an uninstall review inside the sheet, and a table with a measure switch, history ranges and a detail level (D99), do not fit that frame. Browsers keeps its render, since it was drawn and reviewed before this decision (owner, 2026-12-17). Amends D20 and D60. | Two renders fewer; neither is built before its questions are answered. | AC3, AC12 |
| D202 | On the Browsers sheet Scan Again stays on while a privacy clean's Undo stands and ends that Undo; the result line says `Scanning again ends Undo.` beforehand. Only an Undo that failed and offers `Try Undo again` keeps the scan held. Today's code holds the scan until the notice's dismiss, which D104 removed (`BrowsersState.scan`, `offersUndo`), so the build changes that (owner, 2026-12-17, Browsers review Q1). | Scan Again is never held by a standing Undo, except a retryable failed one. | AC9 |
| D203 | The Open tabs result line (`Closed 2 tabs` with Undo) lasts while the sheet is open: a later close replaces it, and Undo reopens the last close only; closing the sheet ends it (owner, 2026-12-17, Q2). | The tabs line never outlives the sheet. | AC9 |
| D204 | A board sheet's held-app line takes the orange triangle, as the Review sheet's does (DESIGN.md Colour roles), and says what Clean does: on the Browsers sheet `<browser> is open · Clean quits it first.` with `Quit <browser>…`, since a running browser's Space and Privacy stay tickable and Clean quits it first (owner, 2026-12-17, Q3). | Orange only on held-app lines and the other listed roles; the line's words match the behaviour. | AC3 |
| D205 | An open tab shows the code's gray globe, not the site's favicon: TinySift reads no favicon, and reading browsers' favicon caches would be a new read of private data (owner, 2026-12-17, Q4). | No favicon on a tab row. | AC12 |
| D206 | "TinySift — Browsers Sheet", "— Extensions" and "— Open tabs" are approved as the comparison for the Browsers sheet's build, with the review's findings as build lines, as D109 (owner, 2026-12-17, Q5). | The build matches the renders except where a spec line says otherwise. | AC3 |
| D207 | The Applications sheet is one list of apps: Homebrew's updates show as `Update All (N)…` beside the filter and an `Update` pill on each app that has one, not as a separate segment (owner, 2026-12-17, Applications Q1). | No Updates segment; every update is reachable from the list. | AC12 |
| D208 | An app's actions sit on its row, on hover, keyboard focus and its context menu: Open or Quit, Reveal in Finder, Uninstall…, and Copy Path in the menu. Rows have no tick and the sheet no footer: an uninstall acts on one app, and its review takes the sheet's place (D97) (owner, 2026-12-17, Q2). | No checkbox or footer on the list; Uninstall… is a row action. | AC12 |
| D209 | The Applications sheet has no summary card: it cleans nothing, and the code has no total of the apps' sizes, which load one by one; the header's caption counts the apps (owner, 2026-12-17, Q3). | No card and no invented total. | AC5 |
| D210 | Uninstall… on a running app first asks `Quit “<app>” to uninstall it?` (`ActionCopy.requestBeforeUninstall`, written and never called) through `ConfirmDialogCard`, Cancel the default, and opens the review only after the app quits. Today's code quits it without asking (`AppQuitControl.quitWithoutAsking`), against the app's rule that every Quit asks and the review's own words (`TinySift asks before it quits any app`) (owner, 2026-12-17, Q4). | No app quits for an uninstall without the question. | AC8, AC12 |
| D211 | An app TinySift will not uninstall (a Homebrew cask, a part of macOS) keeps `Uninstall…` on its row, turned off, and the row says why in words on hover and keyboard focus (`UninstallCopy.blocked`), not in a tooltip alone. The render's Slack review cannot open, since every app with an `Update` pill is a cask the code blocks (`blocked_reason`); the render stands for any app's review (owner, 2026-12-17, Applications review Q1). | A blocked app's reason is readable without a tooltip. | AC12 |
| D212 | The uninstall review keeps the code's footer and button words (`3 items · 1.9 GB selected`, `Move 3 items to Trash…`, `UninstallCopy`): D106 and D111 cover the tool sheets, not this review (owner, 2026-12-17, Q2). | The review's copy is today's. | AC12 |
| D213 | The cask update review (`CaskUpdateSheet`, from `Update All (N)…` or a row's `Update`) and the uninstall report (Show Details, `UninstallReportView`) take the Applications sheet's place, as the uninstall review does (D97), with Back and Esc to the list; no sheet opens over the sheet (owner, 2026-12-17, Q3). | No second sheet over the Applications sheet. | AC12 |
| D214 | Last Used keeps the code's short date (`2/12/26`, never `N days ago`), `—` with its tooltip when macOS has none, and a spinner while sizes load; the render's relative words are sample text (owner, 2026-12-17, Q4). | No relative dates in Last Used. | AC12 |
| D215 | The Applications list scrolls through every app; D108's `Show N more` does not apply, since filter and sort are how an app is found (owner, 2026-12-17, Q5). | Every app is reachable by scrolling. | AC12 |
| D216 | When the app refuses the quit D210 asks for, the result line says so, and the next `Uninstall…` opens the review with its app-running banner, as today's code does (`failedQuits`) (owner, 2026-12-17, Q6). | A running app that will not quit can still be reviewed. | AC8, AC12 |
| D217 | "TinySift — Applications Sheet" and "— Uninstall" are approved as the comparison for the Applications sheet's build, with the review's findings as build lines, as D109 (owner, 2026-12-17, Q7). | The build matches the renders except where a spec line says otherwise. | AC3 |
| D218 | The Processes sheet stacks its top: the measure's lane across the sheet's width with the range control (`15m · 1h · 6h · 24h`, `Since HH:MM` when the history is shorter) at its right, then the Breakdown as one bar with a one-line legend (D101's parts), then the table; not today's two columns, which leave a lane too short at 760 pt (owner, 2026-12-17, Processes Q1). | One column above the table. | AC8 |
| D219 | An app's or a process's detail level keeps every part of today's panel: its figures, the 5-minute strip, the process tree with each process's Quit, Force Quit and Copy PID, and Ports; Reveal in Finder, Force Quit and Quit (Quit all N on a fold) move to the sheet's footer, as on the other board sheets, and Force Quit stays only here (D27) (owner, 2026-12-17, Q2). | Nothing of the panel is dropped; the level's actions sit in its footer. | AC8, AC12 |
| D220 | An agent session's row in the table opens a level like an app's, `Processes › <Tool · folder>`, with D127's facts and its process tree, and Quit…, Force Quit, Open Folder and Copy Path in the footer; no popover opens over the sheet (owner, 2026-12-17, Q3). | Every row of the table opens a level. | AC8 |
| D221 | The sheet's `⋯` holds Open in Activity Monitor and Monitor Settings…, beside a Refresh button (⌘R) in the header, as today's CPU and Memory pages' `⋯` (owner, 2026-12-17, Q4). | Both items reachable from the sheet. | AC12 |
| D222 | An app's detail level lists its processes in today's kind groups (Tabs & web pages, Graphics, Extensions, Background; `ProcessKindGroups`), each a 52 pt row that opens inside itself as D91, with no `Show N more`; not the render's flat list cut at six (owner, 2026-12-17, Processes Q1). | The process tree keeps its groups; no cut in the list. | AC8, AC12 |
| D223 | A row of the detail level's process list shows both CPU and Memory in fixed columns, sorted by the measure the sheet shows; today's panel shows only that measure (owner, 2026-12-17, Q2). | Both figures on every process row, each column on one right edge. | AC8 |
| D224 | CPU's breakdown draws its parts in solid cyan tints, as Memory's purple ones, so each part reaches 3:1 on the sheet; parts are told apart by the 2 pt gap and the legend, as Memory's purple tints are; never faded opacities (today's `StatsCategories.shade`). Idle keeps the track's fill and its legend swatch is outlined (owner, 2026-12-17, Q3). | No breakdown part is an opacity of the data colour. | AC12 |
| D225 | A table row ends in a chevron-right and opens its level on click or Return; arrow keys move between rows; a right-click holds today's View Details and Reveal in Finder (`LookTableRows.menu`), which the header's `⋯` (D221) does not (owner, 2026-12-17, Q4). | Every row reaches its level and its menu. | AC12 |
| D226 | A level's footer follows DESIGN.md's Quit and Force Quit: Force Quit takes the destructive fill, Quit the footer's blue button, and neither label ends in `…`, since both ask through `ConfirmDialog`. Amends D220's `Quit…` (owner, 2026-12-17, Q5). | Force Quit is red on every level; no Quit label ends in `…`. | AC12 |
| D227 | "TinySift — Processes Sheet", "— Memory" and "— Detail" are approved as the comparison for the Processes sheet's build, with the review's findings as build lines, as D109 (owner, 2026-12-17, Q6). | The build matches the renders except where a spec line says otherwise. | AC3 |
| D228 | CPU's and Memory's rings and an agent's logo draw 12 pt across inside the 14 pt glyph box, a `small` SF Symbol's optical size, so they read no larger than the symbols beside them; an app's own icon keeps the whole box, its art having its own margin. A tile's dot grid stands its last row on the caption's baseline. Amends D18's 14 pt ring (owner, 2026-12-19, the board's axis review). | Rings and logos 12 pt in the 14 pt box; the grid's foot on the caption's baseline. | AC3 |
| D229 | Every board sheet's header centres its title on the 32 pt line of its buttons, its caption under both; the summary card's sides take the rows' 14 pt inset, so the card's figure and bar start and end with the rows' ticks and chevrons; a crumb stands 12 pt above the list on every sheet; a group's heading inside a list starts on the rows' inset; a footer keeps a button's height when it shows none; a warning line inside a list takes the notice's face (no fill); a row's capsule has 12 pt sides; a filter field is 28 pt, as the chips beside it; Projects' size column is 132 pt; Docker's Scan Again in a body is the blue action (owner, 2026-12-19, the board's axis review). | Each as stated, measured on the scene renders. | AC3 |
| D230 | A popover's app rows put their icon and figure on the popover's content edges, their hover fill reaching 8 pt into its inset; the board's scroll fades in over its top 20 pt, so the top strip's shadow, and a strip scrolled under the top bar, soften there instead of ending in a hard line (owner, 2026-12-19, the board's axis review, which recommended `.scrollClipDisabled()`; a fade keeps a scrolled strip from drawing over the top bar). | No hard line under the top bar; the popover's rows on its content edges. | AC3 |
| D231 | A bar along a tile's foot (Smart Clean's scan, clean and result, a limit) stands on the 10 pt bottom inset, 4 pt under the caption, its foot level with the arrow's or the Stop's, and its round ends clear the 20 pt corners; a strip or menu bar row showing a tile that can draw one (`BoardTileContent.barLane`) keeps that 8 pt lane under every tile's value, so the strip keeps one baseline (D14) whether a bar shows or not. Amends D34's and D136's bar in the bottom inset, which sat 3 pt off the foot and ran into the corner's rim (owner, 2026-12-20, A). | CLEAN's and AGENTS' values 8 pt higher than SYSTEM's; every bar's foot 10 pt above the tile's; no bar touches the rim. | AC3 |
| D232 | The Projects sheet names and clears folders by kind: beside All and Sleeping, one chip per kind of build output found, so a person can clear only `node_modules` (owner, 2026-12-20, from the ask "a node_modules tile on the main board"). `node_modules` always has its own chip when a scan finds any; the three largest other kinds have one each; the rest share `Other`. A kind is the folder's real kind, not core's path string (`kind` is relative to the manifest folder, so `src/pkg/__pycache__` and `target/debug` occur): `node_modules`, `target`, `Python`, `DerivedData`, and a build folder by its last name (`.build`, `.next`, `dist`, `.turbo`). Amends D93's chips for Projects only. | Kind chips come from the scan's outputs; `node_modules` is never inside `Other`; at most four kind chips plus `Other`. | AC12 |
| D233 | A kind chip both filters and selects: pressing it shows only that kind's folders and sets the ticks to exactly D234's set of them, clearing every other tick, worktrees and hand ticks included, so nothing hidden stays ticked. Ticking a project row under a kind chip ticks only that row's folders of the kind. Pressing the selected chip again does nothing; All leaves the kind (D238). Large Files' and Duplicates' chips stay filters (owner, 2026-12-20). | After a kind chip, the ticked IDs are a subset of the shown folders; `hidden by filter` counts by folder. | AC12 |
| D234 | A kind chip ticks the folders of projects untouched for at least the Settings › Clean idle days (`buildOutputIdleDays`: 7, 14 or 30, 7 by default), with git's answer proven (`activity_proven`) and no process holding the folder; kept folders never. A scan's own start ticks and the Sleeping chip keep core's 90 days (`PROJECT_SLEEP_DAYS`). Swift only, from the FFI's `last_activity_at` and `activity_proven` (owner, 2026-12-20; chosen over 90 days, which ticks almost nothing on a working developer's Mac, and over every folder, which deletes deps of a project in progress). | A project 10 days idle is ticked at the 7-day setting; one 3 days idle, `Not checked`, or held by a process is not. | AC12 |
| D235 | The Projects tile's caption names `node_modules`: before a scan `node_modules, target and more`; after one `<size> in node_modules · <age>`, the size over the same projects as the tile's figure; a scan with no `node_modules` shows the age alone; scanning, failed and stopped keep their D153, D38 and D150 words. The `node_modules` size is saved with the tile's last-scan figure so it survives a relaunch, and the saved record is rewritten when that size changes even if the total does not (owner, 2026-12-20). | The caption states every tile state; the saved size reads back after a relaunch. | AC5 |
| D236 | The kind chips are on for release, with no `DevFlag` (owner, 2026-12-20, the release-switch question of AGENTS.md). | No switch gates D232 to D235. | AC1 |
| D237 | A kind chip shows its size (`node_modules 2.27 GB`); Sleeping keeps its count; amends D93's "each with its count" for kind chips (owner's batch, 2026-12-20). | Kind chip sizes add up to the found figure's build output. | AC5 |
| D238 | All only changes the view: leaving a kind chip keeps the ticks it set; the scan's start ticks come back only with Scan Again (owner's batch, 2026-12-20). | Pressing All never changes the ticked IDs. | AC12 |
| D239 | Under a kind chip a project row shows that kind's size and `Last touched <age>` instead of D114's `Active` or `Sleeping` word, since D234 may tick a project the All view calls Active; All keeps D114 (owner's batch, 2026-12-20). | No row under a kind chip reads `Active` while ticked. | AC12 |
| D240 | `Other` behaves as a kind chip; the chip row is single-select (a kind chip deselects Sleeping); a selected kind chip stays after its own clean empties it, as Sleeping does, and chips are keyed by kind, never by rank; no kind chip shows before a scan (D94); a kind chip's spoken label says it selects (agent's call, 2026-12-20, owner may correct). | As stated. | AC12 |
| D241 | Settings › Clean's `Build output is idle after` also sets D234's ticks, and the desktop guide says so when D232 to D235 ship (agent's call, 2026-12-20). | `docs/user/desktop.md` names both uses. | AC12 |
| D120 | The render "Sift — Edit Board" is Edit Board's approved reference; where it departs from this spec, the spec wins and the build fixes it: Smart Clean has no "−" (D58), every "−", "+" and row arrow has a hit area of at least 20 pt, tiles keep full opacity while editing, the wordmark is TinySift (D3), no Claude limit tile before D128's switch (D48), Done is `Board.action`. No redraw (owner, 2026-12-16, on the review by `mock-review` and `kyant-ui-rules`). | Edit Board is built from this spec and the render; the listed departures are not built. | AC7 |
| D121 | Reset Board's Undo lasts until Done: after a reset, Reset Board becomes Undo Reset in the same place until Edit Board closes; leaving Edit Board forgets it. This reads D57's "for the rest of the session" as the edit session (owner, 2026-12-16). | Undo Reset shows from a reset until Done; reopening Edit Board shows Reset Board. | AC7 |
| D122 | An AGENTS limit tile is a fixed tile: it has "−" and drags within AGENTS; only session tiles and their More are locked (D25). Its saved place is keyed by tool and account (owner, 2026-12-16). | Limit tiles are editable; the saved layout keys them by tool and account, never by their order. | AC7 |
| D123 | The first time the board opens, the pages hidden in Settings › Monitor › Sidebar pages (`hiddenSidebarPages`) put their tiles in the HIDDEN tray, once; after that the setting is no longer read (owner, 2026-12-16; completes the Settings spec's S16). | A hidden sidebar page's tile starts hidden on the board; later changes come only from Edit Board. | AC7 |
| D124 | Agent worktrees stay on the Projects sheet only, as the owner decided on 2026-12-06 (`AgentWorktreesSwitch`): the Agents tab has no worktree list and no Move to Trash. This supersedes D61's worktree part (owner, 2026-12-16). | No worktree control on the Agents tab; the Projects sheet keeps worktrees and their move (track B). | AC12 |
| D125 | The Agents tab, reached from the top bar's `Agents` segment, is tiles above a list: an AGENTS strip on top (a Sessions tile with the live count, then one 2x limit tile per tool window: 5-hour and weekly each have their own), then a SESSIONS card with one 52 pt row per repo that opens in place to its sessions, `End Idle Sessions…` in the card's header and ended sessions at its foot (owner, 2026-12-16). | The tab draws one strip and one list card; repos are rows, never tiles. | AC12 |
| D126 | The Agents tab has no repo panel: a repo row's `⋯` holds Open Folder, Copy Path and `End all N idle…`; an opened row lists its sessions, each with End… when idle or Quit… when working, through the existing confirmations (`AgentsEnd`); the memory idle sessions would free reads in the card's header ("about X GB back") (owner, 2026-12-16). | No detail panel on the tab; every panel action is on its row. | AC12 |
| D127 | An AGENTS session tile opens a session popover like CPU's (D27): a header with the tool's logo, the folder and the branch (`SessionPopoverModel.subtitle`), the session's cores and caption, Ran, Cost and Ports, its top five processes, and a footer with Quit… (the existing confirmation), Open Folder and Copy Path. Force Quit and the whole process tree live on the Agents tab (owner, 2026-12-16; the tree moved to the process list sheet by D133). | The popover has no Force Quit and at most five process rows. | AC8 |
| D128 | Settings' S11 moves into track C ahead of the Settings redesign: the switch "Ask Anthropic for Claude Code limits" is built first in today's Settings › Agents while `WidgetBoardSwitch` is on; once it exists, the Claude limit tile (D48) and the Agents tab's Claude limits ship (owner, 2026-12-16). | Off, `ClaudeUsageClient` sends nothing; no Claude limit tile is built before the switch. | AC5 |
| D129 | Arrow keys between tiles and Pressure's swap line need no render: they follow the Main Board render and the rules already set. The board records swap itself (today `MachineRecord` records it only while the RAM page samples), the line spans from launch up to the record's 6 hours, and the caption drops "last 6 h" (owner, 2026-12-16). | Pressure draws swap on the board with no RAM page open; no "last 6 h" words. | AC3 |
| D130 | The light appearance (D62) is designed after tracks A and B are built, so every sheet is designed once in it (owner, 2026-12-16). | No light render before tracks A and B are built. | AC12 |
| D131 | Settings' renders are drawn now, in their own session, from the prompts written on 2026-12-14 (Settings spec S13); the CoolDock comparison (D63) runs last, on the real window once tracks A to C are built (owner, 2026-12-16). | Order as stated. | AC12 |
| D132 | The Agents tab's SESSIONS list sits on the sheet's fill (`Board.sheet`, `#161618`) with its 10% white rim and the strip's 30 pt radius, not on a strip's near-black: on the board a strip holds only tiles, and words straight on `#050505` read as a hole (owner, 2026-12-16, on the render "TinySift — Agents Tab"). | The list's panel takes `Board.sheet` and `Board.sheetRim`; only the AGENTS strip above it is a strip. | AC3 |
| D133 | The Agents tab keeps two levels, repo and session, and draws no process tree: a session line has no fill and no chevron, its End… or Quit… beside a `⋯` holding Force Quit…, Open Folder and Copy Path, and a click on it opens the session popover (D127, top five processes); the whole tree with per-process Quit, Force Quit and Copy PID is the process list sheet's (D27, track B). Supersedes D127's "the whole process tree lives on the Agents tab" (owner, 2026-12-16, on the render). | Two levels on the tab; Force Quit in the session line's `⋯`; no process rows on the tab. | AC12 |
| D134 | The Agents tab's empty states (no sessions, the Claude limits offer and its popover, agents switched off, waiting for a sample) and the session popover (D127) get no Stitch render: they are built from this spec, the Agents Tab render and the popover recipe (DESIGN.md › Board › Interaction recipes), and the owner reviews them on scenes and the real window (owner, 2026-12-16). This is an exception to D20 for these two surfaces. | Their scenes and a real-window screenshot stand in for a render at review. | AC3, AC12 |
| D135 | The SESSIONS panel keeps the sheet's `#161618` although it is darker than the window: its 10% white rim draws its edge, so it reads as a list's frame, not a hole. This is a recorded exception to DESIGN.md's Layers rule for this panel only (owner, 2026-12-16, after the `kyant-ui-rules` review raised it). | DESIGN.md › Board › Layers names the exception. | AC3 |
| D136 | A limit tile is labelled by its tool alone and its caption names the window and the time, on the board and the tab alike: `of 5-hour limit left · resets 15:30`, or `· out ~13:50` when a run-out before the reset is projected; window words are lower case (`of weekly limit left`). The tile's popover holds the run-out, the reset, the reading's age and, for Claude, Turn off Claude limits (owner, 2026-12-16). | Captions as stated; no window word in the context row; no duplicate label. | AC3, AC5 |
| D137 | On the Agents tab a limit at 10% or less and a repo's "N above one core" pill take the warning orange with a small filled triangle, as a tile's "Scan failed" does; the run-out tick is orange with a 1 pt gap on each side, so it reaches 3:1 on the white fill. Red stays for irreversible actions (owner, 2026-12-16). | DESIGN.md › Board › Colour roles lists these orange uses; no red on the tab outside Force Quit's confirmation. | AC3 |
| D138 | The Agents tab has no status sentence: run-out and reset sit on the limit tiles (D136), warnings on the tile and the pill (D137), as D67 dropped Overview's (owner, 2026-12-16). | No sentence above the strip. | AC12 |
| D139 | The render "TinySift — Agents Tab", as patched after the reviews on 2026-12-16 (idle memory `about 1.9 GB back`, D136 captions, D137 orange, plain `+N more ended`, `idle 42 min`), is the Agents tab's approved reference; its logos are Stitch's drawings and the build uses `ToolLogo`'s vectors (owner, 2026-12-16). | The tab is built from this spec and the render. | AC3, AC12 |
| D140 | Smart Clean's `ai` group ("AI & Automation", board name "AI Tools") is split in two, because it held no AI: old coding agent releases (`codex-runtimes`, `codex-releases`, `agent-releases`) become **Old Agent Versions** (board `Old Agents`, `clock.arrow.circlepath`, "Downloads again"), and Puppeteer's, Playwright's and Cypress's browsers become **Test Browsers** (board `Test Tools`, `testtube.2`, "Review first"); AI Models keeps `brain` alone. Puppeteer stops being ticked ahead: it downloads its browser only from its install script, which current package managers block by default (puppeteer docs, installation guide), so it comes back by hand like the other two. A kept last scan that still names `ai` drops it until the next scan, as every kept-card reader does. On for release, as a change to the released Smart Clean page (owner, 2026-12-16; decided from an independent agent's investigation). | `CleanCatalogTests`, `BoardStripsTests` (every label fits), `OverviewDiskMapModelTests` (a retired kept card is dropped). | AC3 |
| D141 | S11's switch is on for release ahead of the board: every build shows `Ask Anthropic for Claude Code limits` in Settings › Agents, because a release already sends the request and PRODUCT.md asks for a switch the user can see and turn off. The Claude limit tile stays behind `WidgetBoardSwitch` (owner, 2026-12-17). Amends D128's "while `WidgetBoardSwitch` is on" for the row. | A distribution build shows the row and draws no Claude limit tile. | AC5 |
| D150 | A tile whose scan failed or whose reading is unavailable opens a reason popover under it, never D68's toast or a page: Large Files, Duplicates, Projects, Browsers and Docker after a failed scan; Applications, Login Items and an AGENTS limit while they read `Unavailable`. It follows the popover recipe (D27: 360 pt, under the tile, the board not dimmed): the tile's glyph and name with the round close, one sentence of why in the code's words (the state's own failure message; a limit's `noReading` or `unrecognised` takes new copy, since the code has none), and one System Blue button that tries again in place, Scan Again for a scan and Try Again for a read (Applications' list, Login Items). For a limit tile this is the unavailable state of D136's popover. This draws D38's "a click opens a popover with the reason and Scan Again" and extends it to `Unavailable` (owner, 2026-12-17, polish Q1). | No failed or unavailable tile ends in a toast; the popover's sentence is the state's message; its button starts no Clean. | AC6 |
| D151 | Smart Clean's failed tile opens the same reason popover (D150) instead of the Review sheet: the sentence is `CleanState.error`'s message, the blue Scan Again scans on the board (`boardScanSmartClean`, asking D32's first-scan question first where it stands), and while the last figures stay dimmed on the board (D38) a gray `Review Last Scan` opens the Review sheet, which keeps its notice line. Every failed tile then behaves alike (owner, 2026-12-17, polish Q2). | A failed Smart Clean tile opens the popover; `Review Last Scan` shows only with kept figures. | AC6 |
| D152 | A disabled control on a board sheet says why in words on the sheet, not only in its tooltip, and adds no line: in the Review sheet the footer's words become the reason while a control is held (Clean's `BoardReviewClean.held`, then Scan Again's `CleanReviewPanelModel.lockReason`; with nothing held and nothing ticked the words stay `Nothing selected`); in the Startup disk sheet the status line under the title adds the reason after its own words while Measure is held (`Measured 2 days ago · <DiskBreakdownState.heldReason>`). Tool sheets (D90) do the same in their footer. The tooltip stays, and nothing moves as the control comes and goes (frontend.md: never hover alone; explain unavailable actions) (owner, 2026-12-17, polish Q3). | Every disabled control on a board sheet has its reason in text on that sheet. | AC9, AC11 |
| D153 | A scan looks the same on its tile and in its sheet: the code's words and count (`Scanning · Xcode · 21 of 54 places`, `Scanning · 41,203 checked`, `Measuring · <count>`), D34's white bar only where the code knows the total (Smart Clean's places; never a bar the code cannot fill), and Stop. A TOOLS tile shows its scan's words and count as its caption under the dimmed last figure (D35) and has no Stop of its own, since a 1x tile has no room: a click opens its sheet, whose header holds Stop (D90; D68's toast until that sheet is built). Smart Clean's tile keeps its whole-tile Stop. A sheet's body while it scans shows its tile's words, count and bar in place of a bare spinner (the Review sheet's `Scanning…`, the Startup disk sheet's spinner); a scan that reports no count (Projects, Docker) shows its words alone (owner, 2026-12-17, polish Q4). | Tile and sheet read the same words, count and bar for one scan; no bar without a total. | AC6, AC11 |
| D154 | A sheet opened from another sheet takes its place in the same frame with a crumb and Back, never a second sheet and never a dead end: the Startup disk sheet's Review (and D103's Clean Inside and Find Large Files Here), the Result sheet's Review (Left to clean) and Show Disk (D155), the Review sheet's Show Result. The crumb names the sheet it came from, then this one (`Macintosh HD › Smart Clean`); Back (⌘[) returns to that sheet where it was (its open level or group, its scroll). A sheet opened from a tile, the chip, a toast, Search or the menu bar starts with no crumb; Esc and a click on the dimmed board close the whole trail. This carries D31's "a level opens in place with a crumb and Back" from levels to sheets, as D97 and D99 do inside one sheet (owner, 2026-12-17, polish Q5). | Back returns to the sheet it came from with its level and scroll; Esc closes every sheet of the trail. | AC9, AC11, AC12 |
| D155 | The Result sheet's `Free now <x> · was <y>` line ends in a small gray `Show Disk` button (10% white, as Empty Trash) that opens the Startup disk sheet in the Result sheet's place (D154): after a clean, seeing what else holds the disk is one click. The disk sheet still starts no measurement (AC11) (owner, 2026-12-17, polish Q6). | Show Disk opens the disk sheet with Back to the Result sheet. | AC9, AC11 |
| D156 | A Stayed row opens its items inside the row, as a Review group does (D80, D81, D85): a disclosure on the row, the cause's ten largest paths, then `Show N more · <size>`; each item a 36 pt line with its name (`.mayCutOff()`), its folder as one caption line and its size, Show in Finder on hover or keyboard focus and as an accessibility action; read-only, no tick. The row's one action stays. `CleanFailureGroup` keeps each path's size from the report (Swift only, no core change) (owner, 2026-12-17, polish Q7). | An open Stayed row lists its cause's paths largest first, and their sizes add up to the row's figure. | AC9 |
| D157 | A sheet's title carries no symbol, as the Review, Result and tool sheets (the D90 renders) already draw it: the Startup disk sheet drops the `internaldrive` beside its volume's name. A popover's header keeps its reading's symbol at `.icon(.medium)`, the size of its `lead` title; DESIGN.md's `large` row ("beside a title") means a title at `title` size, and DESIGN.md › Board says so, so this is no exception (owner, 2026-12-17, polish Q8, on the scene renders `board-disk` and `board-cpu`). | No symbol beside a sheet's title; a popover's header symbol is `.icon(.medium)`. | AC3 |
| D158 | The crumb between sheets (D154) is the one crumb line a sheet draws, never a second line above its title: the Startup disk sheet keeps its own place under the summary, and a sheet with no summary draws it under its header. It names only where the person came from (`‹ Macintosh HD`, earlier steps in caption gray as links), and the current level only where it is not the sheet's title, so it never repeats the title. One Back (⌘[) steps back one at a time, a level first, then the sheet. This refines D154's `Macintosh HD › Smart Clean` and the render's crumb above the title (owner, 2026-12-17, polish Q9, on the review of "TinySift — Review Sheet — From Disk"). | One crumb line per sheet, never repeating the title; Back and ⌘[ go one step at a time. | AC11, AC12 |
| D159 | The Startup disk sheet starts no measurement when Show Disk opens it (D31, AC11): while its measurement predates the last clean whose report stands, its status line reads `Measured before this clean` in place of the age, and Measure Again is its button, so the person sees why its free figure and groups differ from the Result sheet's `Free now` (owner, 2026-12-17, polish Q10). | After a clean, the disk sheet says its measurement is from before it and offers Measure Again. | AC11 |
| D160 | The renders "TinySift — Board — Scan Failed", "TinySift — Review Sheet — Held", "TinySift — Review Sheet — Scanning", "TinySift — Review Sheet — From Disk" and "TinySift — Result Sheet — Stayed Open" are approved as the comparison for the polish round's build, with the reviews' findings as build lines, as D109: where a render departs from this spec, the spec wins (owner, 2026-12-17, polish Q11). | The build matches the renders except where a spec line says otherwise. | AC3 |

## Inferred, not decided

| Line | Source |
| --- | --- |
| Layer order strip `#050505` → window `#1C1C1E` → tile `#2A2A2C`, the tile rim and highlight, the strip shadow, sheets `#161618` at 96% with blur. | Owner's design file, section 2 (pixel-verified on a render, no status mark) |
| System Blue for buttons, the selected tile ring, links and the selected segment; cyan CPU, purple Memory, orange warning chip, red only for irreversible actions. | Owner's design file, section 2 |
| Values sit on one baseline across a strip; labels never wrap; no duplicate labels on the board. | "Seen" in the design file |
| A selected tile shows a 2 pt blue ring; Esc or a click outside clears it; arrow keys move between tiles; a hovered tile gets a pointer and a brighter rim. | Design file, section 5 (no status) |
| Recently used items show a gray "Used recently" chip and start unticked. | Design file, section 5 (no status). Not in the code (2026-12-16): no such chip exists; an item's fact line says it (`Opened today`, `In use · edited <ago>`), and D81's rows follow the code |
| Superseded by D79 (no CLEAN group popover). Popover recipe from the Xcode render: header with icon, title, count chip and close; 10 pt rows at 5% white; footer naming the route and a blue "Clean <size>" pill. | "Seen" on "Sift — Xcode Popover" |
| Superseded by D79. A child tile's popover footer follows its route: "Moves to Trash", a tool command ("Runs brew cleanup, can't undo"), or "Review first" items unticked. | Design file, notes from the code |
| Startup disk sheet build notes: hovering a row lights its segment of the bar and the reverse (adjacent gray shades are hard to tell apart); at the top level the breadcrumb is hidden, since it only repeats the title, and appears once a group is opened. | "Seen" on "Sift — Startup Disk Sheet", 2026-12-13 (render reviewed, passes; it still draws "Sift", D3 wins) |
| The sheet geometry: 85% height, 30 pt top radius, grab handle, board dimmed. | "Proposed" in the design file |
| Smart Clean's arrow becomes Stop while scanning ("Read-only. Stopping changes nothing."); caption "Scanning · <place> · 21 of 37 places"; TOOLS tiles show a turning arc; Large Files' caption "41,203 checked"; a second press queues ("Waiting"); stopped and failed copy. | Draft section 6 and the `DRAFT — Board — Scanning` render |
| Full Disk Access: read at launch and on activation, never polled; no board-wide banner; the first-scan popover's copy and buttons "Scan Without It" and "Allow Full Disk Access", no default key, asked once; lower bounds carry "+"; "Some folders couldn't be read"; "Safari needs access". | Draft section 6, `PermissionCopy.swift` |
| A Smart Clean result older than 7 days counts as never scanned; never-scanned copy "Scan this Mac", "37 places · read-only"; TOOLS tiles never scanned show a gray "Scan" pill; Applications and Login Items load on their own. | Draft section 6, `CleanLastScan.freshFor` |
| On the Agents tab, the Board segment shows a small spinner while any scan runs. | Draft section 6 |
| The 10 pt strip padding and tile gap stand as a board geometry exception to Visual axes rule 3, because the approved widths depend on them; the tile radius 20 and strip radius 30 become board `rounded` tokens. | Agent, from D9 |
| The board's colours become `Theme.Look.Board` tokens in `Palette.swift`; the window reuses `Theme.Look.page` (same value). | Agent, against `check-token-values.py` |
| The switch is named `WidgetBoardSwitch`, in the pattern of `DockerPageSwitch` (on under `TINY_SNAPSHOTS`, `override` for checks). | Agent |
| Step 2: a tile opens the page that holds the same thing by setting the window's screen; the board is the Overview screen, so the page's sidebar Overview row comes back to it. SYSTEM's tiles open CPU, Memory (Pressure too) and Storage until step 3's popovers and D31's sheet; the disk chip opens what the Startup disk tile opens. | Agent, step 2 (the spec allows a sheet or switching back; switching back keeps each page's confirmations, toasts and compact width working) |
| Step 2: TOOLS tiles show each page's found size, the figure the sidebar keeps across launches (`foundTotals`), not the counts the renders show (`23`, `3 browsers`): a count is not kept after a relaunch. Docker's caption is its runtime's name. Applications counts `UninstallState`'s list, its updates Homebrew's outdated casks; Login Items counts the items turned on. | Agent, step 2, against D17 |
| Step 2: a size's unit draws at the figure's unit step (`TypeScale.Step.figure.unit`, `caption`), as the renders draw `12.1 GB`, so a 1x tile holds it. | Agent, step 2 (the renders, D41) |
| Step 2: a caption that does not fit its tile falls back in order: its short form (TOOLS: the words without the age, D47), then the words without the green dot. `Downloads again` and `Large downloads` (about 82 pt at 10 pt) never fit beside the dot in a 1x tile's 84 pt, so those two groups show no dot (D50). | Agent, step 2 |
| Step 2: the disk chip draws on the app's warning wash (`Theme.Look.warningWash`, as `PopoverWarningPill`) with no rim. | Agent, step 2 |
| Step 2: AGENTS shows three sessions, most CPU first, and a More for the rest when there are five or more; with no session and no limit it shows one 2x Agents tile, `0` over `No agents running` (`LookAgentsStatus.noAgents`). | Agent, step 2 |
| Step 2: the board window's minimum height is its four rows (D49), so the board never clips when wide; at the minimum width APPS wraps below TOOLS and the board needs five rows (about 860 pt), which scroll (D52). | Agent, step 2 |
| Board scenes are named by screen: `board`, `board-first-scan`, `board-scanning`, `board-edit`, `board-menu`, `board-cpu`, `board-memory`, `board-empty-trash`, `board-review`. | Agent, scene naming rule in AGENTS.md |
| Step 3: a popover's top five are the CPU or Memory page's rows of the Apps and Agents kinds (`BoardPopoverRow.top`); macOS's own processes and background tools stay in the full list. An agent session's row has no Quit: its processes are quit one by one in the list. | Agent, step 3 (D27 says "the top five apps") |
| Step 3: a row's Quit shows on hover or keyboard focus and is the row's VoiceOver action; a press closes the popover and asks the window's own Quit question (`ActionCopy.request(app:)`, `AppQuitControl`). "Show all processes" closes it and says `The full process list isn't on the board yet.` until the process list's sheet is built (D60, D68). | Agent, step 3 |
| Step 3: CPU's caption adds the hour's peak from the line it draws (`4.3 of 12 cores · peak 82% in the last hour`, or `in the last 12 min` while the record is younger) and its title the chip's name (`cpuBrand`); Memory's caption adds the swap (`1.2 GB swap`, `no swap`) and its title the pressure word (`Pressure: Normal`). The load reads `Load 3.2 / 2.8 / 2.5`. | Agent, step 3, from the renders |
| Step 3: Memory's three parts draw in the Memory purple and two lighter tints of it (`#CB8FEA`, `#E3C2F3`), each over 3:1 on the popover; the render's 70% and 45% shades read 2.8:1 and 1.8:1, under DESIGN.md's 3:1 for a bar part. | Agent, step 3 (DESIGN.md › Board › Contrast) |
| Step 3: a popover hangs from the tile pressed (Pressure's from Pressure, D22), centred under it as macOS centres a popover; the render drew it flush with the tile's left edge. The tile shows the selected ring while its popover is open, and the popover keeps the render's round close button beside Esc and a click outside. | Agent, step 3 |
| Startup disk sheet, step 5 (D31): its summary takes free and whole from the measurement shown, beside its groups, and the live reading only before any measurement (AGENTS.md: one measurement for every number of Storage's summary), so after a few days the sheet's free figure can differ from the tile's; "Measured 2 days ago" says which. The last day's change and "Full in about N days" are today's disk, so beside a measurement they show only while it is under an hour old (`DiskRecord.minimumSpan`), never against an older figure. | Agent, 2026-12-14 (code review) |
| Startup disk sheet: the groups' gray shades run from white to `#6B6B6B` (`Board.diskShades`), lifting the render's last `#5B5B5B` (2.7:1 on the sheet) to 3.4:1, so every bar part reaches 3:1. | Agent, 2026-12-14, against DESIGN.md "Board › Colour roles" |
| Startup disk sheet: drill-down goes one level (a group's ten largest items and `N smaller items`, or `Not measured`'s causes and its action); a folder item reveals in Finder on hover and does not open its own level, which the Storage page keeps until the folder level is designed. A group row has no Reveal: a group is not one folder. | Agent, 2026-12-14 (the render shows Reveal on a group row; a group spans many folders) |
| Startup disk sheet: Esc and a click on the dimmed board close it, and so does leaving the board (any change of `AppState.screen`), so it never reopens alone; ⌘K waits while it is open; a running measurement keeps running and its result shows when the sheet opens again. Find Large Files and Review close the sheet and open their page. The list scrolls with the summary on the shared row scroll (`lookTableScroll`), whose scene is `board-disk-group`. | Agent, 2026-12-14 |
| Smart Clean's scan runs on the board: `Scan this Mac` scans in place (`AppState.boardScanSmartClean`) and the window stays on the board. A press while Clean scans or cleans waits for it, as the page's press does (SN6), and the tile says `Waiting to scan`. Only a case the board cannot draw opens the Smart Clean page as before: a folder on that page, a folder scan still settling, a review open there, or a write elsewhere. Stop is the page's Stop (`CleanState.cancel`), so it also drops a press waiting behind the scan. | Agent, 2026-12-14 (owner: "clicking Scan opens the old page while we redesigned the UI") |
| While Smart Clean scans, its whole tile is Stop (`stop.fill` on a 40 pt circle at 15% white, the Quit pill's fill), as the whole tile was the arrow before; stopping is read-only. The caption is `Scanning · <place> · N of M places`, then `Scanning · N of M places` where the place does not fit, `Scanning…` before core's first count. The white bar (D34) sits in the tile's 10 pt bottom inset and ends before the Stop, so the value stays on the strip's baseline (D14); the draft put it under the caption, which lifted the value. Superseded by D231: the bar stands on the inset, in a lane the whole strip keeps. | Agent, 2026-12-14, from the scanning draft |
| The first-scan popover hangs below Smart Clean's tile (D27), not above it as the draft drew; 360 pt wide like CPU's and Memory's, the draft's copy, and its two buttons at their own widths at the trailing edge: two equal halves cut `Allow Full Disk Access` at larger text sizes. `Allow Full Disk Access` keeps the scan as `PendingScan.boardSmartClean`, so the relaunch macOS offers scans on the board, while one asked on the Smart Clean page still reopens that page. | Agent, 2026-12-14, from the first-scan draft |
| Step 4: the Review sheet lists the groups of `SmartCleanRefreshResults` (the Smart Clean page's), in CLEAN's order (`BoardClean.ordered`), so its first four are the board's children; its ticks start as the page's do after a scan, `CleanCatalog.startsSelected` (`tickedAhead` plus the build-output groups) through `scopedStart`, which D30's "`tickedAhead`" names in short. Report-only groups are the page's "TinySift can't remove these for you" lines (a size and Get Xcode… or Copy command, no tick), and the groups with nothing to clean follow under "Nothing to clean". | Agent, step 4 (D30, Kept → where) |
| Step 4: after a relaunch, with only the last scan kept, the sheet lists its groups' figures with no tick and no `›`, "These figures are from the last scan. Scan again to choose what to clean.", and Scan Again in the footer (⌘R): nothing can be ticked before a scan (D17). A first scan that must ask for Full Disk Access goes to Smart Clean's page, which asks. | Agent, step 4 |
| Step 4: Clean is the round button's (the selected groups, `SmartCleanRefreshConfirmation`'s hooks) through `CleanCardsOperations.requestClean`; the Trash alone is named "the Trash", so its "Empty the Trash?" message reads `1 item · 15.9 GB from the Trash.` as Done's Empty Trash does. A confirmed run closes the sheet and shows on Smart Clean's page (its Cleaning and Done) until the Result sheet is built in step 4's second pull request (superseded 2026-12-16: the run closes the sheet and its Result sheet opens by itself, D70). | Agent, step 4 (D28, D30, D39) |
| Step 4: a group's `›` closes the sheet and opens its Review panel on Smart Clean's page (or its own page, Browsers) until its items open inside the row (D67); the Startup disk sheet's Review opens this sheet in its place. | Agent, step 4 |
| Result sheet (D39, D70 to D77): the header is the run's words, `Cleanup complete` or `Cleanup stopped` (`SmartCleanRefreshDone`'s titles in the page status's sentence case), over `Smart Clean · <age>`, with Close; Esc and a click on the dimmed board close it too; no footer. Then the figures row (freed `<size> freed`, `<size> in the Trash` with Empty Trash, `<size> stayed` from `CleanDoneModel.couldntBytes`, which no view draws today), then `Free now <x> · was <y>` (`LookSmartCleanFreeSpace.line`), then the requested and holds-space lines as captions when they apply, then Stayed, the star invite under its own rule (D67: freed above zero, not stopped, nothing stayed), and the Left to clean row with Review (D71). A stopped run changes only the title; what Stop left is in no Stayed row (RD8). | Agent, 2026-12-16, from `SmartCleanRefreshRunModel.swift`, `CleanDoneModel.swift`, `LookSmartCleanHub.swift` |
| Result sheet: the in-use cause gets its own Stayed row with Scan again (D73: one row per `CleanFailureGroup`), though the live Done view puts it on the group's row in Left to clean, which the Result sheet no longer lists (D71). | Agent, 2026-12-16 |
| Items inside a Review row (D80, D81): each item is the old Review panel's row (`CleanReviewPanelModel`): a tick where the panel shows one, the name (`.mayCutOff()`), one fact line (`CleanReviewPanesModel.fact`: the owner, the route and the age for a cache, `Looks private`, `In use by <process>` in the warning orange, `Not opened for N days`), the folder only when the items do not share one, and the size. The group's own checkbox is its tick-all, so the panel's `Tick all` line goes. Show in Finder and Always keep… appear on hover or keyboard focus and are accessibility actions; Space is Quick Look. Sections inside a group keep the panel's order (what Clean can take, then what an app holds, then report only), and a held or report-only item has no tick. The Trash row lists its five largest items with no tick, as the panel does (the Trash empties whole). | Agent, 2026-12-16, from `CleanReviewPanelModel.swift`, `CleanReviewPanelRows.swift` |
| Review of the track A renders, 2026-12-16 (`mock-review` and `kyant-ui-rules`, each by a fresh read-only agent; HTML read as source, not rendered), build lines (D82): (1) "— App Caches" draws `18.3 GB selected` while its visible ticks add up to 21.1 GB, a fault of the agent's prompt; the build takes every figure from the ticks. (2) An unticked checkbox's edge is at least 45% white (DESIGN.md), not the renders' 25% (2.3:1); the earlier "Sift — Review Sheet" render has the same fault. (3) The disclosure is a button with the group's name and its open state for VoiceOver, never a drawn glyph. (4) A Stayed row grows to fit its sentence and never cuts it: the app's own sentences fit their place, and the administrator row's "deletes it for good" must stay readable. (5) An item's tick sits under its group's symbol and its size on the group figures' right edge. (6) A row's catalogue pill is caption gray with no fill, as the built sheet draws it (the render's 8% fill reads 4.2:1). (7) The board behind follows the same report: the Startup disk tile, CLEAN's children and the Smart Clean tile read the figures after the run, and the tile's scan age is what `CleanLastScan` says (whether a run updates it is to check at build). (8) The footer's words are the built sheet's (`CleanCopy.splitLine`, D55), not the renders' "removed for good". (9) Capsule buttons on one sheet share one height, and glyphs take `.icon` steps. | Agent, 2026-12-16 |
| Result sheet actions (build lines): Scan Again closes the sheet and scans on the board (`boardScanSmartClean`); Allow Full Disk Access opens the Full Disk Access guide over the board (the window root's `permissionSheet`); Copy Command copies and then reads Scan Again, as Done does; Show in Finder reveals the group's first path (`CleanFailureGroup.action`). The words are the board's one word per action since 2026-12-17 (they read `Scan again`, `Allow access…`, `Copy command` and `Reveal in Finder` before). Empty Trash opens D28's dialog, whose message already names the whole Trash and `emptyTrashReach`; an Empty Trash that Automation refuses shows as its Stayed row. Not drawn, built from the code: nothing freed (D76), a stopped run (title only), the requested and holds-space lines, an "up to" freed figure, the star's `Starring…` and `Starred. Thank you.`, Left to clean with nothing left (the row goes). | Agent, 2026-12-16 |
| Items inside a row (build lines): after `Show N more` the whole list stays in the row with `Show fewer` at its end; with nothing ticked, Clean is off and the footer has no split; while a scan or clean runs the items' ticks are locked with the panel's words; whether App Caches reads mixed or ticked with its in-use and private-looking items left out is the code's `mark`, not the render's. Not drawn, built from the code: a report-only or app-held item (no tick), the Trash row (five largest, no tick). | Agent, 2026-12-16 |
| Track B (agent's choices, 2026-12-16): Docker's footer button is the blue `Clean <size>…` and its confirmation's `Remove <size>` is the red one, as in the Review sheet, since Docker has no Trash; Volumes never get a kind tick (DK4). Projects' worktree rows stay visible, indented under their project, so a ticked worktree is never hidden in a closed row; a project's folders open inside its row (D91). The process detail is a level (D99), unlike D91, because a process tree, ports and the actions do not fit a row. | Agent, from the code read of 2026-12-16 |
| Track B code facts the sheets keep (read 2026-12-16, three read-only agents; not run): Large Files' five groups, Copies' rule that a copy goes only while its original stays, Undo until the Trash is emptied; Duplicates' kept copy with its reason and `your pick`, clone families ticked together; Projects' start ticks only on proven sleeping projects, worktree locks and `Git forgets it` (no restore promise, AGENTS.md), no Undo; Docker's not installed, not running and remote states and `This can't be undone. Docker has no Trash.`; Browsers' running-browser Quit line and Full Disk Access gate; Applications' system and Homebrew refusals and the 15-minute review; Login Items' locked reasons and `System Settings`; the process list's Quit and Force Quit questions and protected processes. Drag-to-quit stays dropped (D67) though the detail panel still draws it. | Agent, 2026-12-16 |
| Edit Board: every change applies and is saved at once; Esc and Return act as Done; there is no Cancel (Undo Reset and the HIDDEN tray take changes back). The "…" button and ⌘K are off while editing; ⌘, still opens Settings. | Agent, 2026-12-16, from the render review (shown to the owner beside D120) |
| Edit Board: a click on a tile only selects it (D59's ring); no popover, sheet or scan opens, and Smart Clean's arrow is inert. | Agent, 2026-12-16 |
| Edit Board: a drag shows only an insertion line drawn in the 10 pt gap, taking no room, and the strip reflows on the drop; Esc cancels a drag and a drop outside the strip puts the tile back; nothing drops on the tray. Under reduced motion the lifted tile shows no scale and tiles move at once. | Agent, 2026-12-16 (render review: the render's insertion line widened the strip) |
| Edit Board: a restored tile returns to its last place in its own strip, or its default place if that is gone. A strip with every tile hidden keeps its label, arrows and an empty slot while editing and is not drawn outside it; TOOLS' arrows move the TOOLS and APPS pair even when APPS wraps below it (D42). The HIDDEN tray is drawn while editing even when empty, ordered by strip, each tile at its width class, wrapping. | Agent, 2026-12-16 |
| Edit Board: each tile offers Move Left, Move Right and Hide (Show in the tray) as accessibility actions, and each strip label Move Up and Move Down; hidden tiles keep their label at `Board.tileLabel`. The saved layout keys tiles by stable IDs, never a page's title; a tile new to the board (an update, a tool installed) appears in its default place, and a hidden tile stays hidden. | Agent, 2026-12-16 (render review: `screen.rawValue` is the page's title today) |
| Edit Board closes, as Done, when the window leaves the board or a sheet, the first-scan question or a popover asked from outside opens. A popover asked from outside whose tiles are all hidden has nothing to hang from, so a toast says they are hidden and where to show them again. | Agent, 2026-12-17, from building |
| Agents tab: the Live sessions card's squares become the Sessions tile's count and caption (`2 working · 3 idle`); the ended count leaves the tile and stays at the list's foot. | Agent, 2026-12-16; seen by the owner on the approved render (D139) |
| Agents tab: the board's limit tile keeps the shortest window (`BoardAgents.Limit`); the tab shows every window. | Agent, 2026-12-16; to confirm on the render |
| Agents tab: the Claude limits offer is a 2x tile in its strip (`Claude Code`, `Show limits`) whose popover holds the offer's words (`ClaudeLimitsOffer.question()`), Show Claude limits and Not now; Turn off Claude limits sits in the Claude limit tile's popover. | Agent, 2026-12-16; to confirm on the render |
| Agents tab, from the render reviews: CPU reads in cores, as on the board (today's page says `61%`); the AGENTS strip wraps its tiles onto a second line inside itself when wider than the window (five 2x tiles are 1110 pt, two Claude accounts seven), unlike D42 on the board; the Sessions tile opens nothing, a limit tile opens its popover (D136), a whole repo row toggles, repos start open and keep their held order (`AgentsHeldOrder`); a tool with no reading shows the board's Unavailable or Waiting tile state; End… on a working session is disabled with "Only idle sessions can end"; repo, session and ended names are one line with `.mayCutOff()`; `+N more ended` is plain text (only six are kept on screen, `EndedSessions`). | Agent, 2026-12-16 (shown to the owner beside D135 to D139) |
| Agents tab: with S11's switch off, the Claude tiles still show from the status-line step when it is set up, since that reading stays on the Mac and sends nothing; "Show Claude limits" sets up the status-line step only, as today. | Agent, 2026-12-16, from D128 |
| S11 (D128), built 2026-12-17: the row sits under `Claude Code limits` in today's Settings › Agents and is never disabled, so the request can be turned off even where Claude Code is not set up; the row is in every build since D141; off drops the server's last answer, and on again asks at the client's next turn, at most once per 180 s, as the note promises. | Agent, 2026-12-17, building S11 |
| A limit tile on the board (D136): the caption takes its own line under the value and the bar the tile's 10 pt bottom inset, as a scan's bar does (the Agents Tab render draws value, caption, bar), so the value keeps the strip's baseline (D231 moves the bar onto the inset, in the strip's lane); a caption too wide for the tile (`of weekly limit left · resets Mon 9:00 AM` in a 12-hour locale) falls back to the window's words alone, its time then only in the tile's popover. The released menu bar popover keeps its caption beside the value with the bar on its line, words unchanged, until the board is on for release (`BoardLayout.limitCaptionUnder`). | Agent, 2026-12-17, building D136 |
| S11 and the limit tiles, after `build-review` (2026-12-17): turning S11's switch off also drops Claude's limit history, since a point does not say which source wrote it and the menu bar's reading, the alerts and the run-out are made from it; the status-line step's reading joins it again. In the popover's AGENTS row, a limit with a figure and the least left takes the slot beside running sessions, so Claude's tile never hides Codex's low limit. | Agent, 2026-12-17 |
| Session popover (D127, D134): its facts also keep Memory, PID and Parent from today's panel (`SessionPopoverModel`), and its five process rows read in cores, as its figure does. | Agent, 2026-12-16 (render review: Kept → where lists memory) |
| Large Files sheet, review of 2026-12-16 (`mock-review` and `kyant-ui-rules`, each by a fresh read-only agent; HTML read as source), build lines (D109). The result line also has the code's other forms: moving (`Large Files is moving N files to the Trash…` with Stop), a refusal or stayed reason (the copy-and-original rule `Unpick “…” or “…”: a copy goes only while its original stays.`, `Kept: a path you always keep covers it…`, the list out of date, a move it could not confirm), a partial Undo, Empty Trash refused by Finder; Undo's help `Undo restores the last move only`. Copy comes from the code, not the render: a copy's reason is `LargeFilesCopiesCopy.reason` (`Copy of the .mp4 in this folder, which stays · 1:42`), and an open row draws `LargeFilesDetails` (what it is as one sentence, what removing it does, where it is, on disk). A copy's kept original is listed in its own group, as core leaves it; the render's sample left it out. Picks a filter hides read `N picked · N hidden by filter` with Show and Clear. Not drawn, built from the code: never scanned, the first scan's Full Disk Access question, scanning with its count, Stop and Esc, stopped, failed, busy, nothing found, unreadable folders with Review Permissions, an empty filter, the folder's chip, `up to` figures, `Frees nothing: …`, a move held by another scan. Geometry and type: one right edge for every size (the chevron's column reserved in group headers); `Open in <app>` on hover or focus, as the code; the result line at the rows' 14 pt inset; chips at a `BoardLayout` button height, the kind chips scrolling with the size chip pinned last, the selected chip's count in full white; group notes at `caption`; numbers in rounded numerals; the bar's gap `sheetBarGap`; SF Symbols at `.icon` steps; each file's real icon (a video's frame with its length, an installer's app); GB with one decimal (`32.0 GB`); the app's sentences wrap, names cut in the middle with `.mayCutOff()`; the disclosure and checkboxes are buttons named with their state; a group's tick-all shows as the code does. The Large files tile behind shows its found size (step 2's inferred line), not the render's count. | Agent, 2026-12-16 |
| Duplicates sheet, review of 2026-12-17 (`mock-review` and `kyant-ui-rules`, fresh read-only agents; HTML read as source), build lines (D113), beyond those Large Files' already carry: the Keep radio draws in white ink as the code does, not System Blue (Colour roles list no radio), with a small `Keep` caption over the radio column of an open group, since the sentence names a mark; a copy's tick sits under its group's symbol and its radio at the name's edge, each a button named with its state at the code's 16 pt in a 22 pt hit column; a group's caption cuts only its folder, in the middle, never the reason, and a copy's path drops the shared folder (`DuplicatesPaths.within`); the open group also says `The ticked copies go to the Trash. Undo puts them back.` and the clone fact where it applies; a clone family shows its figure once with `clone of the other, frees one copy together`, and a copy that frees nothing has a disabled tick with its note; `+N link`; `2.4 GB each` only when the copy lines are cut by `Show N more`; the result sentence wraps with its glyph on the first line; `Select all` sits on a control-height line and reads `Select all video` under a filter; the header's age needs the scan's time, which `DuplicatesState` does not store yet. Empty Trash (D95) opens D28's dialog and then ends Undo. Not drawn, built from the code: never scanned (`Find Duplicates` with its two sentences), the three scan stages with Checked, Candidates, Read and Stop or Esc, stopped, busy, failed, empty and empty-blocked, unreadable folders, a chip's `· N ticked`, a partly ticked group, a keeper change waiting on core, the confirmation's keeper list and note, moving with Stop, stopped, nothing moved, skipped groups with their reasons, `changed since the scan`, a partial Undo, the list out of date, a move not confirmed. | Agent, 2026-12-17 |
| Projects sheet, review of 2026-12-17 (`mock-review` and `kyant-ui-rules`, fresh read-only agents; HTML read as source), build lines (D116), beyond the sibling sheets': a tool's logo is `ToolLogo` (the render drew a Claude mark by hand and OpenAI's logo for Codex, both forbidden by AGENTS.md); a project whose folders and unlocked worktrees are partly ticked shows the mixed tick and `1.2 of 3.2 GB` in white (`ProjectsModel` counts takeable worktrees in the row), and its caption keeps ` · N worktrees`; a worktree's title and caption are the code's (a managed worktree is titled by its path; the caption is its folder, cut in the middle); child ticks share one column under the project's symbol; the state words sit in one fixed left-aligned column (the code's 130 pt) with `.mayCutOff()`; `Last touched …` shows only when it adds to the state (`Has uncommitted changes, so it counts as active.`, `No activity could be read.`); a lock's reason shows on hover and keyboard focus and is in its VoiceOver label; an open worktree row says `Moves to the Trash`, `Git forgets it` (no restore promise, AGENTS.md), its status and folder, or its lock's reason; the project's ecosystem symbol in white, not a generic folder; the confirmation is `ConfirmDialogCard` (its width, icon, the action's own face, the paths cut in the middle with their icons, no focus ring), including the for-good form (`Clean <size>?`, a red `Clean`, `Worktree space frees when you empty the Trash.`). Worktrees reach the sheet only once their list is on: `AgentWorktreesSwitch.built` is false in every build since 2026-12-06, so the build adds a `DevFlag` for it (AGENTS.md) and a state with worktrees off. Not drawn, built from the code: never scanned, scanning with Stop and ⌘R, failed, empty, an empty Sleeping filter, hidden ticks with Show and Clear (gray, `selected`), kept folders and `in use by <app>`, worktree sizes measuring or unmeasurable with Clean held, other lock reasons, a worktree tick dropped when its commit moves, cleaning with its run line and Stop, `Stopped before the worktrees moved…`, refusals. The Projects tile behind follows the sheet's figures. | Agent, 2026-12-17 |
| Docker sheet, review of 2026-12-17 (`mock-review` and `kyant-ui-rules`, fresh read-only agents; HTML read as source), build lines (D200), beyond the sibling sheets'. The prompt's data was wrong in three places the build takes from the code: an image a stopped container uses is locked with `Tick <container> first` (the render's `node` row); the footer reads `N of M selected` over tickable rows, not a count of Docker objects; a selection with build cache is a ceiling, so `up to 9.3 GB selected` and `Clean up to 9.3 GB…`. The card's words are the code's (`Docker holds 14.1 GB`), not the render's `inside Docker`; a kind's tick-all is ticked when its only tickable row is; after a removal the bar and the disk line go and the result line holds the disk's before and after (D106). Docker's icon is the installed app's (D12), on the tile too, where the build draws an SF Symbol today; a symbol stays the fallback for other runtimes. Kind headers: the symbol in its own column reserved in rows, so names share one edge, the figure on the title's baseline. A lock's reason is a tooltip only where the row does not already say it. Name and tag join (`node:20-alpine`), the detail cuts first, both `.mayCutOff()`. A Docker scan cannot be stopped (`dockerScan` takes no token), so Stop is the removal's only; the header's age needs a scan time `DockerState` does not store. Not drawn, built from the code: never scanned, scanning, removing with Stop and the rows' Waiting, Removing…, Not removed marks, not installed with or without a leftover disk (D36), remote, error, failed, Docker holds nothing, a failed removal that spends the scan, an unsized volume (`at least`), `+N` tags, the confirmation (`Remove N items from Docker?`, `This can't be undone. Docker has no Trash.`, one line per volume, a red `Remove up to …`). | Agent, 2026-12-17 |
| Browsers sheet, review of 2026-12-17 (`mock-review` and `kyant-ui-rules`, fresh read-only agents; HTML read as source), build lines (D206), beyond the sibling sheets'. Figures are the code's: a profile row shows what its tick takes (Space, `1.4 of 1.8 GB` beside the offline data the card counts), the Cookies column the cookies a clean takes (312, not the profile's 612), and the button names every part (`Clean 4.0 GB · 312 cookies · 2,140 history entries…`); a running browser's offline data has no tick and says why. The Clean segment's result line is the code's (`Cleaned 1.4 GB · 312 cookies · 2,140 history entries`, `Moved to the Trash. You're still signed in.`) with Undo, which puts back cookies and history only, and Empty Trash when caches moved; with both a clean's and the tabs' lines standing, each shows under its own segment. Extensions list flagged ones first, as the code does; `Remove in <browser>` keeps its tooltip (the page opens in the last profile used when the browser is open) and shows on hover or focus beside a size column that ends on one edge; the stale flag's triangle is white. The segmented control is the app's compact `LookSegmented`, the left edge on the title's; its selected segment is System Blue (Colour roles; settled at build, 2026-12-18). One button height per kind (32 header and footer, 24 in rows); an open row's part ticks indent to the name's edge under a 1 pt rule, Privacy's figure is its count and its sentences a note after the parts; tab rows and the Allow row take the built row heights; a tab's Close shows on hover and keyboard focus and is an accessibility action; `N more` follows D108 and D85. Browser and extension icons are the real ones (`BrowserPictures.icon`, the manifest's icon). Not drawn, built from the code: never scanned, scanning per browser with Stop, no browsers, failed, Full Disk Access needed with Open Settings, Safari's cookie and history notes with Open Safari, unread `—`, Nothing to clean, the privacy confirmation (D28's dialog), cleaning with `Clearing cookies and history…` and Stop, `Stopped before cookies and history were cleared…`, `Put back …`, Try Undo again, the quit line's other forms (several copies, can't tell which, a copy left after the quit, `Quitting…`) and the rescan after a quit, Firefox's and Opera's extension and tab limits, `Reading tabs…`, tabs denied with Open Settings, no answer with Try Again, Refresh, `Opening…`, tabs not reopened, `No open tabs`, Show fewer. | Agent, 2026-12-17 |
| Applications sheet, review of 2026-12-17 (`mock-review` and `kyant-ui-rules`, fresh read-only agents; HTML read as source), build lines (D217), beyond the sibling sheets'. Rows are 52 pt (D90), not the render's 44; columns keep their widths on hover, the row's actions taking a reserved trailing slot as today's code does, so sizes end on one edge. The tile and the header give one app count (the render's 142 against 128). Names and paths cut in the middle with `.mayCutOff()`. App icons are the apps' own; Quit uses `power`, as today. A row whose sizes are loading stays in name order with a spinner in Last Used (D214), not `Not recorded`. In the review the App row's tick is the fixed `Always included` one, and a `Shown, never moved` row keeps an empty tick slot so its path lines up. Not drawn, built from the code: no apps (`No apps found in /Applications.`), the list failing with Try Again, waiting on another task, a filter with no match, Homebrew missing or the update check failing, `Update All (N)…` off with nothing to update, a row's `Updating…`, TinySift's own row with no Quit, a protected Apple app, the result line with Show Details (D97); in the review the Finder consent note, the banners (app running, running state unknown, leftovers not searched, errors with Review Again or Close and Refresh), `Could not be checked` with the held-by pill, the confirmation `Move “<app>” to the Trash?`, the move with Stop, an expired review, an app with no leftovers, and Esc or Back while a move runs. | Agent, 2026-12-17 |
| Processes sheet, review of 2026-12-17 (`mock-review` and `kyant-ui-rules`, fresh read-only agents; HTML read as source), build lines (D227), beyond the sibling sheets'. Agent logos are the tools' own through `AgentTool.logoSource` (`claude.svg`; Codex `openai.svg`), not the render's drawn asterisk and stroked knot; app icons are the apps' own, and a process with no icon keeps its plain filled gear with no tile. Rows are 52 pt (D90), the level's too (the render's 40); a kind group's processes open inside it as 36 pt rows. Names cut in the middle with `.mayCutOff()`. The level keeps today's figures (D219): on CPU the lead figure in `% of one core` with `<n>% of this Mac` beside it (`CPUScale`), and the stats of `ProcessDetailClustersModel.stats` (CPU: `5 min peak`, `Memory`, `5 min`, `Of RAM`; Memory: `Of RAM`, `5 min`, `CPU`, `CPU peak`), where `5 min` is the signed memory change, not a CPU average; the 5-minute strip on CPU only; a process's CPU there is a share of one core, as today, while the table's is a share of the Mac. Ports are today's `:<port> ↗` chips that open localhost in the browser (the FFI carries address and port only; no `TCP · listening`). Every live process line shows its `⋯` (Quit, Force Quit, Copy PID), not on hover only; the app's own line and a protected process show no Quit, the latter its reason. The board's tiles and the sheet take one measurement (the render's Memory tile reads 14.8 of 24 GB against the sheet's 11.2 of 16 GB, and the AGENTS tile 1.3 cores against the row's 4.8%); the lane ends on the header's figure; Memory's caption keeps the share (`70% of 16 GB · Pressure normal`); the lane's right end reads `Now` with today's ticks; `Since HH:MM` is the lane's left end label, not a line under the range control, so switching measures moves nothing. Process, the measure and Last 5 min each sort, a second click reversing. One range serves both measures, and a step with too little history is dimmed with `Available after …` (`LookRange`). A row's hover lights its kind's part of the breakdown and the reverse (DESIGN.md › Board). The filter's placeholder reads `Filter processes`, the count staying in the header; the selected chip is System Blue as on the sibling sheets, and Tools and Other show only when present (`LookTableRows.tabs`). The table drops today's share bar under the figure, as drawn. Not drawn, built from the code: `Collecting…` before the first sample and `Unavailable`; the CPU heat status; a Memory breakdown with no parts; `No matches`; the ports error; a process or app ending while its level is open (`This process has ended.`, no buttons); a fold's `Quit all N` and `Force Quit all N`; Quit refused, the confirmation, another action running; Agents turned off; the agent session's level (D220: the CPU lead, `Ran`, `Cost`, `Memory`, `Of RAM`, `Spends`, its tree); the level opened from Memory; Esc closing and ⌘[ going Back; the `⋯` menus open. | Agent, 2026-12-17 |
| Polish round, group A (D150 to D153), agent's lines to confirm on the renders: a limit tile's reason popover has no Try Again, because its source (Codex's session files, Claude's status-line step or server) is read on its own schedule and a press would change nothing; it keeps D136's actions. In a sheet, a scan with no total keeps a small spinner beside its words; a tile shows none (its count moving says it runs). A reason popover from a tile with a kept figure adds no figure of its own: the dimmed tile above it already shows it. | Agent, 2026-12-17 |
| Polish round, group B (D154 to D157), agent's lines to confirm on the renders: a trail holds each sheet once, so opening a sheet already in it goes back to it (the Result sheet's Review, then that Review's Show Result, returns to the first Result sheet rather than stacking a loop); a sheet whose source is gone (the run's report dropped by a new scan) leaves the trail and Back skips it. A Stayed item gone since the run says `Gone` in its caption and has no Show in Finder. With a Stayed row open the Result sheet can pass D75's 85%: the parts between its header and the Left to clean row then scroll, the header fixed, where the build of 2026-12-16 drew no scroll because closed rows always fit. The crumb from one sheet to another is the Startup disk sheet's own crumb (a round Back, the earlier steps in caption gray as links), placed as D158 says. | Agent, 2026-12-17 |
| Review of the polish round's renders, 2026-12-17 (`mock-review` and `kyant-ui-rules`, each by a fresh read-only agent; HTML read as source, not rendered), build lines (D160): (1) a 1x TOOLS tile's scan caption falls back to its count alone (`41,203 checked`), as the Scanning draft drew, because `Scanning · 41,203 checked` (about 120 pt at `micro`) passes a 1x tile's 84 pt; a wider tile keeps the words. (2) The reason popover takes the built popover's sizes (glyph `.icon(.medium)`, title `lead`, close `BoardLayout.Popover.close`) and the popover window's own shadow, not the render's `0 24 64` at 65%, which `Palette.swift` records dimming the tile; its buttons take `BoardScanAskView`'s face; its header has no quiet `Scan failed` word, since the tile above says it and Smart Clean's sentence begins with it. (3) On a failed Smart Clean tile the arrow stays as part of the one tile button and opens the popover; VoiceOver names it `Show why`, never `Run`. (4) Every tile caption is `micro` in `Board.caption` (render 3 drew 12 pt label ink); a rescanning Smart Clean keeps its dimmed figure and dimmed children (D35); the board behind a held Review sheet shows the scan that holds it (D153). (5) While Smart Clean scans, the Review sheet's header keeps the code's subtitle and its body carries the words, count and bar; its footer has no button and reads `Wait for the scan to finish.` (`CleanCopy.waitForScan`), not `Nothing selected`. (6) A hovered item line replaces its row's 5% with `Board.rowHover` (8%), never stacks on it: stacked, the folder caption falls to about 4.2:1. (7) Stayed items take the Review items' type (name `body`, folder `caption`), the folder cut in the middle with `.mayCutOff()`; Stayed sentences wrap and never cut (track A's line (4)). (8) Show Disk is Empty Trash's button, one face with a `caption` label. (9) Only figures take rounded numerals (`Theme.number`), never a whole caption (`Free now … · was …`, the Review header's). Not drawn, built from the spec: Try Again on Applications and Login Items, a limit tile's reason, a long reason, `Show N more` in a Stayed row, a `Gone` item, a cause with one path, the crumb beside D103's scope chip, a long volume name, the disk sheet after Show Disk (D159). The base renders' faults (a 1160 pt sheet, ticks that do not add up to `selected`, `in the Trash`, old tile captions, faded bar shades, `#FF383C` for `Can't undo`, a 25% checkbox edge) are already decided by this spec and are not built. Found on the way, outside this round: at `Board.dimmed` (0.45) a dimmed figure's unit reads about 4.15:1. | Agent, 2026-12-17 |

## Tiles and their data

Every figure must come from a source the code already has (D17). Sources found on 2026-12-13; line numbers drift, the
names do not.

| Strip · tile | Figure on the tile | Source today | Gap or note |
| --- | --- | --- | --- |
| SYSTEM · CPU 1x | `36%`, "4.3 of 12 cores" | Core sampler [`machine.rs`](../../crates/tiny-core/src/processes/machine.rs) (`MachineSampler`), FFI `machine_usage` ([`processes.rs`](../../crates/tiny-ffi/src/processes.rs)), Swift `LookOverviewModel.cpu` and `coresLine` ([`LookOverviewModel.swift`](../../macos/Sources/Tiny/LookOverviewModel.swift)) | Warming up until two samples (`cpu_measured`): the tile shows a state, not 0%. |
| SYSTEM · Memory 1x | `62%`, "14.8 of 24 GB" | `LookMemoryModel.reading` ([`LookMemoryModel.swift`](../../macos/Sources/Tiny/LookMemoryModel.swift)); bytes from core `memory_parts` ([`sys.rs`](../../crates/tiny-core/src/sys.rs)) | The app's copy today is "11.2 GB" over "47% of 24 GB"; the board leads with the percent. |
| SYSTEM · Pressure 2x | "Normal", swap line over 6 h, "0 B swap" | Level: core `read_memory_pressure` ([`pressure.rs`](../../crates/tiny-core/src/processes/pressure.rs)), word `LookMemoryModel.word`; swap history: `MachineRecord` ([`MachineRecord.swift`](../../macos/Sources/Tiny/MachineRecord.swift), 6 h window, 10 s samples) | The record lives in memory and starts empty at launch, and holds swap only while the RAM region is sampled; no pressure history exists (the line is swap, not pressure). |
| SYSTEM · Startup disk 4x | dot grid, "69.5 GB free", "of 494.4 GB" | `OverviewReadings` disk reading ([`OverviewReadings.swift`](../../macos/Sources/Tiny/OverviewReadings.swift)); green dots from the last Smart Clean scan | One measurement for every number (AGENTS.md); green only after a scan. |
| Top bar · chip | "Startup disk almost full" | `AlertKind.diskFull` title ([`Alerts.swift`](../../macos/Sources/Tiny/Alerts.swift)); cut-offs `Severity.diskWarning` 85% and the user's critical level, 95% by default ([`Severity.swift`](../../macos/Sources/Tiny/Severity.swift)) | The menu bar popover says "Startup disk getting full" at warning; the chip follows `diskFull` only (D45). |
| CLEAN · Smart Clean 3x | found total, age, segmented bar | `SmartCleanScanFigures` found bytes ([`SmartCleanRefreshModel.swift`](../../macos/Sources/Tiny/SmartCleanRefreshModel.swift)); age `CleanLastScan` ([`CleanLastScan.swift`](../../macos/Sources/Tiny/CleanLastScan.swift), `freshFor` 7 days); places `SmartCleanPlaces` ([`SmartCleanModel.swift`](../../macos/Sources/Tiny/SmartCleanModel.swift)) | The places count follows `ProjectsPageSwitch`; a second count (`cleanPlaces` from core) is not exported yet. |
| CLEAN · four children 1x, More 1x | group size, green dot, short caption; "+18", "groups" | `CleanCatalog.cards` ([`CleanCatalog.swift`](../../macos/Sources/Tiny/CleanCatalog.swift), 23 cards), symbol `SmartCleanGroupSymbol` ([`SmartCleanGroupSymbol.swift`](../../macos/Sources/Tiny/SmartCleanGroupSymbol.swift)), a card's own figure `CleanHeadroomBasis.ownClean` ([`CleanHeadroom.swift`](../../macos/Sources/Tiny/CleanHeadroom.swift)) | Captions are the catalogue's safety pill (D46), not the renders' "simulators", "old versions". |
| TOOLS · Large files 1x | count, "over 100 MB" | Core floor `SCAN_FLOOR_BYTES` ([`discovery.rs`](../../crates/tiny-core/src/clean/large_files/discovery.rs)); Swift filter `LargeFilesFilter.minBytes` | Undo exists (`LargeFilesState.canUndo`). |
| TOOLS · Duplicates 1x | count or size, or "Scan" | `DuplicatesState` ([`DuplicatesState.swift`](../../macos/Sources/Tiny/DuplicatesState.swift)) | Undo exists. |
| TOOLS · Projects 2x | size, "N sleeping projects" | Core [`projects.rs`](../../crates/tiny-core/src/clean/projects.rs); owns `ProjectsPageSwitch.categoryIDs` | Not in Smart Clean's total. |
| TOOLS · Docker 1x | size | `DockerPageSwitch` ([`DockerPageSwitch.swift`](../../macos/Sources/Tiny/DockerPageSwitch.swift)) | Development builds only; `neverOffered` in `CleanCatalog`. |
| TOOLS · Browsers 1x | count | `BrowsersState` ([`BrowsersState.swift`](../../macos/Sources/Tiny/BrowsersState.swift)) | The app's blocked copy is "Full Disk Access needed" (`BrowsersCopy`); "Safari needs access" is not in the code. Undo exists. |
| APPS · Applications 2x | installed count, updates | Core `list_apps_in` ([`user_apps.rs`](../../crates/tiny-core/src/cask/user_apps.rs)), `list_outdated` ([`outdated.rs`](../../crates/tiny-core/src/cask/outdated.rs)); `AppUpdatesJob` | Updates come from Homebrew casks only. |
| APPS · Login Items 1x | count, "open at login" | Core `discover` ([`login_items/discover.rs`](../../crates/tiny-core/src/login_items/discover.rs)); copy `LoginItemsCopy` ([`LoginItemsCopy.swift`](../../macos/Sources/Tiny/LoginItemsCopy.swift)) | The app's words are "Turned on", "items on", "Open at login". |
| AGENTS · limit 2x per account | `50%`, "of 5-hour limit left", bar | Claude: `ClaudeUsage` ([`ClaudeUsage.swift`](../../macos/Sources/Tiny/ClaudeUsage.swift)) and the status-line tap; Codex: `CodexLimits` ([`AgentLimits.swift`](../../macos/Sources/Tiny/AgentLimits.swift)); copy `OverviewAgentsModel` ([`OverviewAgentsModel.swift`](../../macos/Sources/Tiny/OverviewAgentsModel.swift), "N% left") | No limit source for Antigravity or OpenCode. The Claude limit tile shows with the board on (D48, D141). |
| AGENTS · session 1x | logo, project folder, "1.3 cores" | `AgentSessions` ([`AgentSessions.swift`](../../macos/Sources/Tiny/AgentSessions.swift)), `OverviewAgentsModel.coresText`, `ToolLogo` ([`StatsGlyphs.swift`](../../macos/Sources/Tiny/StatsGlyphs.swift)) | An unknown folder reads "Unknown folder". |

Popovers and sheets:

- CPU popover's last hour: `LookDayRecord` ([`LookDayRecord.swift`](../../macos/Sources/Tiny/LookDayRecord.swift), `recentSpan` 3600 s
  of 10 s samples; 24 h of minute samples kept in `machine-day.json`). Top five apps: `LookTableRows.byCPU`
  ([`LookTableRows.swift`](../../macos/Sources/Tiny/LookTableRows.swift)); the menu bar popover lists three today. Quit:
  `AppQuitControl` ([`AppQuitControl.swift`](../../macos/Sources/Tiny/AppQuitControl.swift)) through `ActionState`.
- Memory's "Where it went": `RAMComposition` ([`RAMCardsModel.swift`](../../macos/Sources/Tiny/RAMCardsModel.swift)) splits into
  `StatsCategory` parts (apps, agents, macOS, tools, compressed, other), not the decided four (apps, wired, compressed, macOS):
  D53 maps them to three parts (apps, compressed, macOS). "Where it went" is not shipped copy yet.
- Empty Trash: `CleanCardsConfirmation.copy` ([`CleanCardsConfirmation.swift`](../../macos/Sources/Tiny/CleanCardsConfirmation.swift)),
  `CleanCopy.confirmation` and its Trash reach sentence ([`CleanCopy.swift`](../../macos/Sources/Tiny/CleanCopy.swift)),
  `ConfirmDialog` ([`ConfirmDialog.swift`](../../macos/Sources/Tiny/ConfirmDialog.swift)).
- Review sheet: pills, `tickedAhead`, report-only and never-offered lists in `CleanCatalog`; selected sum
  `SmartCleanButton.sum` ([`SmartCleanModel.swift`](../../macos/Sources/Tiny/SmartCleanModel.swift)); failures `CleanFailureGroup`
  ([`CleanRunFailures.swift`](../../macos/Sources/Tiny/CleanRunFailures.swift)).
- Startup disk sheet: 24 h change and days to full `DiskRecord` ([`DiskRecord.swift`](../../macos/Sources/Tiny/DiskRecord.swift),
  samples every 600 s, a 30-day horizon); groups `LookDiskGroups` ([`LookDiskBreakdown.swift`](../../macos/Sources/Tiny/LookDiskBreakdown.swift));
  phases `DiskBreakdownState` ([`DiskBreakdownState.swift`](../../macos/Sources/Tiny/DiskBreakdownState.swift)).
- Full Disk Access on the first scan: `PermissionsState.asksBeforeScan` ([`PermissionState.swift`](../../macos/Sources/Tiny/PermissionState.swift)),
  copy in [`PermissionCopy.swift`](../../macos/Sources/Tiny/PermissionCopy.swift) ("Scan without Full Disk Access", "Allow Full Disk Access").
- Search: [`SearchModal.swift`](../../macos/Sources/Tiny/SearchModal.swift) (⌘K). Settings: the `Settings` scene in
  [`TinyApp.swift`](../../macos/Sources/Tiny/TinyApp.swift). Wordmark today: `SidebarBrand` in [`Dock.swift`](../../macos/Sources/Tiny/Dock.swift) draws "Sift".

## Behavior and error cases

- **Smart Clean's two figures.** The tile shows the **found** total ("39.92 GB found"). The Review sheet shows
  "<selected> of <found>": the selected figure is the sum of the ticked cards, as [`SmartCleanButton.sum`](../../macos/Sources/Tiny/SmartCleanModel.swift)
  computes it today. The tile never shows a selected figure, because nothing is ticked on the board.
- **CLEAN adds up.** The four children plus More equal the Smart Clean total for the same scan. Children are the four
  largest groups by size; ties keep the catalogue's order. Docker is never a child or part of the total (`neverOffered`),
  and Projects' build outputs (`ProjectsPageSwitch.categoryIDs`) are not in it either, so the Xcode child has no DerivedData.
- **The Smart Clean arrow** opens the Review sheet (or starts the first scan); it never cleans. Its accessible name is
  "Review Smart Clean" ("Scan this Mac" before a scan). A clean runs only from the Review sheet's confirmation.
- **Empty Trash.** The "Empty the Trash?" dialog appears when the Trash is the only group in the clean
  (`CleanCardsConfirmation`); with other groups ticked, the combined confirmation names the Trash part. The Trash has no
  tile on the board; it is reached from the Review sheet (D79: no group popover).
- **Running and busy.** While a clean runs, the Smart Clean tile shows its progress with Stop (D78) and the other CLEAN controls are held by
  the shared busy gate (`ActionState`); the result opens the Smart Clean Result sheet by itself (D39, D70). Its held-app line stays.
- **Per-account limits.** A limit tile belongs to a tool account: two Claude Code sessions share one 5-hour figure. A tool
  with no limit source (Antigravity, OpenCode) has no limit tile; its sessions still show.
- **Docker** has a tile only while `DockerPageSwitch` is on (development builds today).
- **Large Files'** caption follows the code's floor, 100 MB by default.
- **States** are the decided ones (D32 to D39) plus the draft lines above; every scan-backed tile has never scanned,
  scanning, result (with age), stopped, failed, not installed (where a tool is needed) and, for CLEAN, empty.
- **Worst-case data:** a long agent project name or group name cuts with "…" and is marked `.mayCutOff()`; a figure never
  cuts. A width class is chosen so the label fits on one line at the longest catalogue name.
- **Cleanup safety** is the contract of [clean.md](../internals/clean.md): only listed IDs move, a path covering an unselected
  Review item is excluded, the FFI preview stays single-use. The board adds entry points, not routes.

## Kept → where (D64)

Every capability of the sidebar window, from a read of the code on 2026-12-14 (three read-only agents, one per page group;
not checked in a running build), and where the board keeps it. **Decided** follows from an earlier decision or a built step;
**Owner OK** is a line the agent proposed and the owner accepted on 2026-12-14 (D67); a drop is a capability that goes (AC12).

| Capability today | Where today | Kept → where on the board | Basis |
| --- | --- | --- | --- |
| Page navigation | Sidebar rows | A tile per former page | Decided, D13 |
| A page's figure: CPU %, pressure word, `N working`, free GB, found totals kept 7 days, Login Items count | Sidebar row values ([`AppStateSidebar.swift`](../../macos/Sources/Tiny/AppStateSidebar.swift)) | The tile's value and caption, with the scan's age | Decided, D17, D47 |
| A job's mark: spinner while scanning or cleaning, result words, failure triangle | Sidebar ([`SidebarJobs.swift`](../../macos/Sources/Tiny/SidebarJobs.swift)) | Tile states: scanning, result with age, failed | Decided, D35, D38 |
| The active-warning count on Overview's row | Sidebar ([`ActiveWarnings.swift`](../../macos/Sources/Tiny/ActiveWarnings.swift)) | Dropped: the disk chip shows `diskFull` (D45), errors sit on their tile (D38), notifications still fire | Owner OK, drop (D67) |
| Search: sidebar field and ⌘F | Sidebar, window chrome | "…" › Search and ⌘K (built in `BoardView.swift`) | Decided, D23 |
| Hide Sidebar (⌃⌘S) and the sidebar's width | Sidebar | Dropped with the sidebar | Decided, D1 |
| Send Feedback | Sidebar foot | Help › Report a Problem… in the menu bar | Decided, D23 |
| Settings… | Sidebar foot | "…" › Settings… (⌘,) | Decided, D23 |
| Update box: "Update to <version>", up to date, couldn't check | Sidebar foot (`SidebarRail.swift` (deleted at cut-over)) | The app menu's Check for Updates… and Sparkle's own window; no mark on the board | Owner OK, drop (D67) |
| Settings › Monitor › Sidebar pages | Settings | Edit Board's hide | Decided, D24, Settings spec S16 |
| Search results' actions: Open in <page>, Quit…, Force Quit…, Copy PID, Reveal in Finder, Open repo | Search modal | Unchanged over the board; Open lands on the tile's popover or sheet | Owner OK (D67) |
| Action toasts, the interrupted-action notice | Window foot | The board's foot (built: `ProcessesView` puts `actionToast` over `BoardWindow`) | Decided, built |
| Permission guides (Full Disk Access, Finder Automation) | Window root sheet | The same sheet over the board (built: `permissionSheet` on the window root) | Decided, built |
| Welcome page and the permission step | First launch | Removed with the switch on (#134) | Decided, D33, D65 |
| Menu bar popover: a card opens CPU, Memory, Agents or Storage; an app row opens CPU on that app; Review Smart Clean; Open TinySift | Popover ([`AppUpdater.swift`](../../macos/Sources/Tiny/AppUpdater.swift) `startMenuBar`) | The board, with the matching tile's popover or sheet open | Owner OK (D67) |
| A notification's click: disk full and scheduled scan open Smart Clean's review, limits open Agents, CPU and heat open CPU, memory opens Memory ([`Alerts.swift`](../../macos/Sources/Tiny/Alerts.swift) `AlertKind.page`) | Notifications | The same targets as the popover's routes | Owner OK (D67) |
| Menu bar commands: Check for Updates…, User Guide, Report a Problem…, ⌘, | App menu | Unchanged | Decided, D23 |
| Overview's status line and its pill actions (Open CPU, Open, Find space, Limits, Open a session) | Overview ([`LookOverviewStatus.swift`](../../macos/Sources/Tiny/LookOverviewStatus.swift), [`AttentionRules.swift`](../../macos/Sources/Tiny/AttentionRules.swift)) | Dropped: each tile shows its own level, and notifications carry the alerts | Owner OK, drop (D67) |
| Overview's Smart Clean card: figure, Review and clean, Scan, scan progress | Overview | The Smart Clean tile and its arrow | Decided, D32, D34 |
| Overview's disk map and its block clicks into a group's Review; the Caches and tools and Your files cards | Overview | CLEAN's children and More, opening the Review sheet | Decided, D15, D29 |
| "Grant Access" when folders need Full Disk Access | Overview's disk map | The first-scan popover and Settings › Permissions; lower bounds carry "+" | Decided, D32 |
| Startup disk card, opening Storage | Overview | The Startup disk tile and its sheet | Decided, D31 |
| Usage lanes over 15 min, 1 h, 6 h and 24 h, the range picker, "Since HH:MM" | CPU, Memory | The CPU popover's last hour (D27); the longer ranges in the full process list sheet | Owner OK (D67) |
| Refresh the process list (⌘R) | CPU, Memory | The full process list sheet | Owner OK (D67) |
| Process table: filter, kind tabs, sort, row menu (View Details, Reveal in Finder), arrow keys | CPU, Memory | The full process list sheet ("Show all processes") | Decided, D27, D60 |
| Top by CPU; Memory by Application | CPU, Memory | The popovers' top five apps | Decided, D27 |
| Breakdown: Memory by apps, agents, macOS, free | Memory | Memory's "Where it went" | Decided, D53 |
| Breakdown: CPU by apps, agents, macOS, idle | CPU | The full process list sheet | Owner OK (D67) |
| An app's or a process's detail panel: stats, 5-minute strip, process tree, per-process Quit, Force Quit and Copy PID, ports, Reveal, Quit all | CPU, Memory | Quit on a popover row's hover; the rest, Force Quit included, in the full process list sheet | Decided, D27 |
| Drag a row to "Drop to quit" ([`DropToQuitZone.swift`](../../macos/Sources/Tiny/DropToQuitZone.swift)) | CPU, Memory, Agents | Dropped: Quit lives in popover rows and sheets | Owner OK, drop (D67) |
| Open in Activity Monitor | Page `⋯` on Overview, CPU, Memory | The CPU and Memory popovers' footer | Owner OK (D67) |
| Monitor Settings…, Agents Settings… | Page `⋯` | "…" › Settings… | Decided, D23 |
| An agent session's panel: CPU, memory, processes, ports, Open folder, Copy path, Quit, Force Quit | Overview, CPU and Memory rows | An AGENTS session tile and an Agents tab session line open the session popover (D127); Force Quit in the tab's session line `⋯`; the process tree and per-process actions in the full process list sheet | Owner OK (D67), D127, D133 |
| Limit cards: percent left, run-out marker, reset time | Agents | AGENTS limit tiles (Codex, and Claude since D128's switch, 2026-12-17); further windows, the weekly one included, on the Agents tab | Decided, D48, D61 |
| Show Claude limits, Not now, Turn off Claude limits | Agents | The Agents tab | Decided, D61 |
| Live sessions, repo tiles and panel (End…, End all idle, Open Folder, Copy Path, Quit a session), End Idle Sessions…, ended sessions | Agents | The Agents tab: the Sessions tile, repo rows with the panel's actions on them | Decided, D61, D125, D126 |
| Agent worktrees card (Move to Trash) | Not drawn (`AgentWorktreesSwitch.built` is false) | The Projects sheet, which lists worktrees and moves them once its build turns the list on behind a `DevFlag` (`AgentWorktreesSwitch.built` is false in every build since 2026-12-06; corrected 2026-12-17) | Decided, D124 |
| Smart Clean: Start Scan, Stop, place count | Smart Clean | The Smart Clean tile's arrow, its scanning caption and Stop | Decided, D32 (Stop: draft section 6) |
| Smart Clean: Scan Again (⌘R) once results exist | Smart Clean toolbar | The Review sheet's header, and ⌘R on the board | Owner OK (D67) |
| First-scan Full Disk Access question (Scan Without It, Allow Full Disk Access) | Smart Clean, Large Files, Storage's folder level | The first-scan popover | Decided, D32 |
| Results: ticks, select all, sort, a category's Review (Quick Look, Reveal in Finder, Always keep…), the Trash row | Smart Clean | The Review sheet, a group's items open inside its row; no group popovers | Decided, D29, D30, D79 to D81; items inside the row: Owner OK (D67) |
| Browser Caches opening Browsers | Smart Clean | The Browsers tile | Decided, D13 |
| Clean, its confirmation, the Finder Automation note | Smart Clean | The Review sheet's Clean and its confirmation | Decided, D28, D30 |
| The held-app line (Quit, then Scan Again) | Smart Clean results | The Review sheet | Decided ("Running and busy": the line stays); its place: Owner OK (D67) |
| "TinySift can't remove these for you": Get Xcode…, Copy command | Smart Clean rail | The Review sheet, beside the report-only groups | Owner OK (D67) |
| Currently cleaning, Stop a clean | Smart Clean | The Smart Clean tile's progress, with Stop | Decided ("Running and busy") |
| Done: freed and moved figures, Free now, Left to clean, Empty Trash, one line per cause with its action | Smart Clean | The Smart Clean Result sheet | Decided, D39 |
| Done: the GitHub star invite | Smart Clean | The Result sheet, under the same rule | Owner OK (D67) |
| Scan Folder… and its chip (Smart Clean, Large Files, Duplicates) | Those pages' toolbars ([`FolderScope.swift`](../../macos/Sources/Tiny/FolderScope.swift)) | Large Files' and Duplicates' sheets keep theirs; Smart Clean on a folder is reached from the Startup disk sheet's folder rows ("Clean Inside", "Find Large Files Here") | Owner OK (D67) |
| Scan automatically: schedule, hour, power, notify | Smart Clean rail | Settings › Clean | Decided, Settings spec S3 |
| "What Smart Clean checks" | Smart Clean before a scan | Dropped: the never-scanned tile says "37 places · read-only" | Owner OK, drop (D67) |
| Large Files: scan, lenses, size floor, five groups, picks, details, Quick Look, Reveal, Open an app's copy, Move to Trash, Undo, Empty Trash | Large Files | The Large Files sheet | Decided, D60 |
| Duplicates: scan, kind chips, select all, copies and the kept copy, Move to Trash, Undo | Duplicates | The Duplicates sheet | Decided, D60 |
| Projects: scan, All or Sleeping, projects and folders, agent worktrees, Clean, Stop | Projects | The Projects sheet | Decided, D60 |
| Browsers: profiles, parts, Clean, Undo, extensions, open tabs (close, Undo, Automation) | Browsers | The Browsers sheet | Decided, D60 |
| Docker: scan, four kinds, locks, Clean, Stop, result | Docker | The Docker sheet | Decided, D60 |
| Storage: Measure Disk, Stop, Measure Again, the groups, a group's items (sort, Open in Finder, Quick Look, Reveal, Copy Path), "Not measured" with Grant Full Disk Access | Storage | The Startup disk sheet | Decided, D31 |
| Storage's folder level: walk into folders, Search Folders, smaller items, Scan Home Folder, Choose Folder…, Back (⌘[, swipe) | Storage | The Startup disk sheet, below an opened group | Owner OK (D67) |
| Find Large Files | Storage | The Large Files tile | Decided, D13 |
| Applications: filter, sort, Quit, Open, Reveal, Copy Path, Uninstall… with its review and report, Homebrew updates and Update All | Storage › Applications | The Applications sheet; the uninstall review stays a sheet | Decided, D60 |
| Login Items: switches, Undo, locked reasons, System Settings | Login Items | The Login Items sheet | Decided, D60 |

Not drawn today, so nothing to keep; the cut-over deletes them with the sidebar window (code reading, 2026-12-14):
`LookOverviewGrid` and `LookOverviewReadingTile` (`LookOverviewTiles.swift` (deleted at cut-over)),
`LookAgentsCard` (`LookOverviewCards.swift` (deleted at cut-over)), the classic Smart Clean views
(`SmartCleanRefreshRail`, `SmartCleanRefreshResultsView` with "Review Selected…", `SmartCleanRefreshIdleView`,
`SmartCleanRefreshScanningView`, `SmartCleanRefreshDoneView`, `SmartCleanRefreshCleaningView`, `SmartCleanRefreshSelectedPanel`),
`LookLargeFilesStage` and `KeptPathsButton`. Network, Battery and the three card screens are unlisted; Get Apps and Leftovers are
hidden by `AppsTab.shown`.

## Build order

Each step is one or more pull requests behind `WidgetBoardSwitch`, with scenes for what it draws and a full `scripts/test-native.sh` run.

1. **Blocks.** Board tokens in `Palette.swift` and `TypeScale` mapping; the `BoardTile` (four width classes, anatomy,
   states) and `BoardStrip` (hug, centre, label, shadow) blocks; scenes for every tile state with fixture data.
2. **Shell.** The board window behind the switch: top bar (wordmark, `Board · Agents`, chip, "…" menu with Edit Board
   disabled until step 5, Search, Settings…), all five strips with real data (AGENTS with sessions and the Codex limit; the Claude limit waits for D48's switch), a live SYSTEM strip. Tiles other than SYSTEM
   open the existing pages for now (in a sheet or by switching back), so nothing is lost while sheets are designed.
3. **CPU and Memory popovers** (D27), Pressure opening Memory's (D22).
4. **CLEAN**: Smart Clean and children live, the Review sheet (D29, D30), the Empty Trash dialog (D28), the result's
   Stayed section (D39). This step touches cleanup consent: run the `build-review` skill before its pull request.
5. **Later**: Edit Board (D24 to D26), the Startup disk sheet (D31), the remaining sheets one by one (D20), the Agents
   tab, the light appearance (D7), then the cut-over.

## Remaining work in three tracks

The owner split what is left into three tracks that can run side by side (2026-12-16). Which item goes in which track, and
the Render column, are the agent's proposal from a read of `main` on 2026-12-16 (`9f03d93`); a row marked "needed" waits for
an approved render (D20); the owner draws renders, since the agent's tools cannot generate in this Stitch project.

| Track | Item | Decisions | Render |
| --- | --- | --- | --- |
| A · Smart Clean end to end | The Result sheet with Stayed, opening by itself when a clean ends | D39, D70 to D73, D75 to D77, D83, D84 | Approved 2026-12-16 (D82): "Sift — Result Sheet — Stayed", "Sift — Result Sheet — All clean"; built on `feat/board-result-sheet` |
| A | Cleaning on the Smart Clean tile: progress and Stop | D78 | None: owner OK, follows the scanning tile; built on `feat/board-result-sheet` |
| A | A group's items inside its Review row, replacing `›` to the page | D67, D80, D81, D85 | Approved 2026-12-16 (D82): "TinySift — Review Sheet — App Caches"; built on `feat/board-review-items` |
| A | ~~Group popovers~~ dropped: a child tile opens its Review row with the items open | D79 (supersedes D54's group popovers) | None: owner OK, dropped |
| B · Sheets | Large Files, Duplicates, Projects, Docker, Browsers, Applications (its uninstall review stays a sheet), Login Items, in this order | D20, D21, D60, D90 to D98, D104 to D119, D200 to D227 | Large Files approved 2026-12-16 (D109): "TinySift — Large Files Sheet", "— Moved"; Duplicates approved 2026-12-17 (D113): "TinySift — Duplicates Sheet", "— Moved"; Projects approved 2026-12-17 (D116): "TinySift — Projects Sheet", "— Confirm"; Docker approved 2026-12-17 (D200): "TinySift — Docker Sheet", "— Done", "— Not running"; Browsers approved 2026-12-17 (D206): "TinySift — Browsers Sheet", "— Extensions", "— Open tabs"; Applications approved 2026-12-17 (D217): "TinySift — Applications Sheet", "— Uninstall"; Processes approved 2026-12-17 (D227): "TinySift — Processes Sheet", "— Memory", "— Detail"; Login Items none, questions before the build (D201) |
| B | The full process list: Show all processes, Force Quit, history ranges, ⌘R, CPU's breakdown, an app's detail | D27, D67, D99 to D101, D218 to D227 | Approved 2026-12-17 (D227) |
| B | The Startup disk sheet's folder level, Clean Inside and Find Large Files Here | D31, D67, D102, D103, D201 | None, questions before the build (D201) |
| C · Shell, Agents, cut-over | Edit Board: reorder, hide, HIDDEN tray, Reset Board with Undo, the layout saved | D24 to D26, D57, D58, D120 to D123, AC7 | Approved ("Sift — Edit Board", D120; the spec wins where they differ) |
| C | Arrow keys between tiles; Pressure's swap line | D129, Inferred, Tiles and their data | None (owner, D129) |
| C | Settings' S11 switch first, then the Agents tab and an agent session's popover; the Claude limit tile after the switch | D48, D61, D124 to D139 | Approved ("TinySift — Agents Tab", D139); the empty states and the session popover have none (D134) |
| C | Gates, last: Settings ([its spec](2026-12-14-settings-redesign.md), rendered now in its own session, D131), the light appearance (after tracks A and B, D130), the CoolDock comparison (last, D131), real-window screenshots, the owner's acceptance, then the cut-over pull request | D62, D63, D130, D131, AC3, AC12 | Settings and the light appearance needed |

- Track A touches cleanup consent: each of its pull requests runs `build-review` before it opens (step 4's rule).
- Files every track edits: `BoardView.swift` (the tiles' `open` and the sheet switch), `AppStateBoard.swift`,
  `scripts/test-native.sh`'s source list and the `main` in `ProcessStateTests.swift`, `scripts/scenes.sh`, `SceneSurfaces.swift`
  and this spec's Status. A track adds its own cases there, rebases on `main` before its pull request, and adds one Status line.
- Until a sheet lands, its tile keeps D68's toast.
- Decision IDs per track: track B uses D90 to D119, then D200 to D249 (owner, 2026-12-17).

## The switch and the cut-over

- `WidgetBoardSwitch.isOn` is true under `TINY_SNAPSHOTS` (development builds) and false in a distribution build;
  checks set `override`. With it off, the app is unchanged.
- The cut-over is one pull request, after the owner says yes to release: it deletes the switch, the sidebar window, the
  pages the board replaced, their routing branches and their scenes (AGENTS.md: the commit that cuts a feature over
  deletes the old view). PRODUCT.md's brand line ("the sidebar … wordmark is 'Sift'") and the
  [desktop guide](../user/desktop.md) change in that pull request.
- D64 lines from the Settings spec: **Scan automatically** (Smart Clean's card) → kept in Settings › Clean (owner,
  2026-12-14, S3); **Monitor › Sidebar pages** → dropped, replaced by Edit Board's hide (owner,
  2026-12-14, Settings spec S16). Q14 was settled there as S17.

## Acceptance criteria

1. Logic test: with `WidgetBoardSwitch.override = nil`, a non-snapshot build reports the switch off; a distribution build
   (`scripts/build-native-app.sh --distribution`) opens the sidebar window.
2. `python3 scripts/check-token-values.py` passes with no raised ceiling; the board's colours are named tokens in `Palette.swift`.
3. Scene renders of the board and of each surface, beside the matching Stitch render, show D1 to D3, D5, D6, D8, D11,
   D12, D14 and D18 with the D14 build fixes applied; and a screenshot of the real app window (`screencapture -l`) after
   quitting old instances.
4. Layout logic test: every tile is 100 pt tall and one of 100, 210, 320, 430 pt wide; strips are centred; TOOLS and APPS
   share a row; the board window's default size is the widest row plus 40 pt a side by the rows' height (D49).
5. Logic test with fixture data (`FakeCleanEngine`): CLEAN's four children are the largest groups, More sums the rest, and
   children + More = the Smart Clean found total; no tile shows a figure its source does not produce.
6. Scenes for never scanned, first-scan Full Disk Access popover, scanning, rescan, empty, error, not installed, and the
   "…" menu.
7. Logic tests for Edit Board: Smart Clean has no hide control (D58), Reset Board's Undo restores the layout (D57), reorder within a strip, no cross-strip move, locked tiles, row reorder with TOOLS and APPS
   together, edge moves disabled, hide and restore, Reset Board, and the layout saved across launches.
8. Logic test: a popover's Quit goes through the existing Quit confirmation (`AppQuit.swift`); Pressure opens Memory's;
   Memory's three parts (D53) add up to the used figure.
9. Logic tests: the Review sheet ticks per `tickedAhead`, report-only groups have no checkbox, Clean sends only the ticked
   IDs, and the footer's split adds up to the selection in `CleanCopy`'s parts and words (D55); a CLEAN child tile opens
   the Review sheet at its row with its items open, one group open at a time, ten items before `Show N more` (D79 to D81); `build-review` run on step 4 with no open blocker.
10. Logic test: the Empty Trash dialog's copy equals `CleanCopy.confirmation` and Cancel is the default.
11. Logic test: opening the Startup disk sheet starts no measurement.
12. Before the cut-over: every former sidebar page is reachable from a tile, every capability in D64's inventory has a
    "kept → where" line or the owner's OK to drop it, and the owner accepts the board in the real window.
13. `python3 scripts/check-deletion-calls.py`, `cargo fmt --all --check`, `cargo test --workspace --all-targets --locked`,
    `cargo clippy --workspace --all-targets --locked -- -D warnings`, `scripts/test-native.sh` and
    `node scripts/export-site-metadata.mjs --check` pass.

## Constraints

- Swift owns presentation only; operations, consent and the session gate stay in the Rust workspace.
- Fonts name `TypeScale` steps; colours, radii and opacities name tokens; text that may be cut says so (`.mayCutOff()`).
- The app draws no focus ring (keyboard focus is a tint); the selected tile's blue ring marks selection, a state, not focus (D59).
- On the board only, a System Blue button keeps a white label at 4.0:1 (D40); every other text meets 4.5:1.

## Open questions

None. Q1 to Q6, Q11, Q12, Q15 and Q18 to Q22 were settled on 2026-12-14 by taking their recommended answers (D53 to D66);
the earlier ones became D40 to D52. Q14 (a scheduled first scan and Full Disk Access) was settled in the
[Settings spec](2026-12-14-settings-redesign.md) as S17: a scheduled scan waits until the first-scan question is answered.

## Sources

- Stitch's input file: `~/.t3/scratch/2026-12-13-stitch-extract-design-md-https-1fad13de/.stitch/DESIGN.md` (private scratch).
  It seeded D1 to D39; since D43 it follows this spec and DESIGN.md and is never read back as a decision. The CoolDock
  extraction beside it is evidence only.
- Stitch project "Sift macOS Design System" (ID `14019794208131369945`). Renders approved or seen: "Sift — Main Board",
  "Sift — Menu", "Sift — Edit Board", "Sift — CPU Popover", "Sift — Memory Popover", "Sift — Empty Trash",
  "Sift — Review Sheet", "Sift — Startup Disk Sheet" (seen, reviewed 2026-12-13), for track C "Sift — Edit Board" (approved as the reference with the spec winning, D120, 2026-12-16), "TinySift — Agents Tab" (approved, D139, 2026-12-16; its HTML patched by script after the reviews, kept with the prompts in `~/scratch/2026-12-16-board-track-c/`), and for track A (approved 2026-12-16, D82)
  "Sift — Result Sheet — Stayed", "Sift — Result Sheet — All clean" and "TinySift — Review Sheet — App Caches"; their prompts, HTML
  and the agents' code facts are in `~/scratch/2026-12-16-board-track-a/` (private scratch). Track B: "TinySift — Large Files
  Sheet" and "— Moved" (D109), "TinySift — Duplicates Sheet" and "— Moved" (D113), "TinySift — Projects Sheet" and "— Confirm" (D116), "TinySift — Docker Sheet", "— Done" and "— Not running" (D200), "TinySift — Browsers Sheet", "— Extensions" and "— Open tabs" (D206), "TinySift — Applications Sheet" and "— Uninstall" (D217), "TinySift — Processes Sheet", "— Memory" and "— Detail" (D227); prompts and HTML in `~/scratch/2026-12-16-board-track-b/` (private scratch). Polish round (D160): "TinySift — Board — Scan Failed", "TinySift — Review Sheet — Held", "— Scanning", "— From Disk" and "TinySift — Result Sheet — Stayed Open"; prompts, HTML and the scene renders `board-disk` and `board-cpu` in `~/scratch/2026-12-17-board-polish/` (private scratch). "Sift — Xcode Popover" is superseded (D79). Drafts: "DRAFT — Board — First scan",
  "DRAFT — Board — Scanning". "Sift — Review Smart Clean" is outdated. Renders still draw the old CPU and Memory ring and
  the "Sift" wordmark in places; this spec wins.

## Status

- 2026-12-13: spec written from the owner's design file and the brief of the design thread (D1 to D39); the Board section
  added to [DESIGN.md](../../DESIGN.md#board). Nothing built.
- Reviews of the renders, 2026-12-13 (HTML from Stitch in `~/scratch/2026-12-13-widget-board-renders/`, read as source, not
  rendered): `mock-review` and `kyant-ui-rules`, each by a fresh read-only agent. Doc-level findings are in DESIGN.md's
  Board section and Q6 to Q21. Render fixes for the owner in Stitch before step 4: the Review sheet's ticks (22.9 GB) do not
  match its "23.4 GB selected" and its footer split, because the prompt assumed 0.5 GB ticked inside "13 more groups",
  which the row does not show (fix the render's data; D30 stands); Old Downloads shows a caption where its pill "Your files" belongs; a
  collapsed "13 more groups" row cannot be ticked; the Smart Clean arrow's name "Run Smart Clean" should be "Review Smart
  Clean"; the caption "ready to clean" should be "found"; the scanning draft shows "—" and a green bar against D34 and D35;
  every render still draws "Sift" (D3).
- Not run: the mock gates (`layout-check.mjs` needs Playwright, absent on this Mac; `check-mock-shell.sh`, stamp and
  `mock-gate.mjs` apply to mock-shell mocks, not Stitch renders).
- 2026-12-13: the owner chose option A (D40 to D42), settling Q7, Q8 and Q16; nothing blocks step 1.
- 2026-12-13, step 1 built on branch `feat/board-blocks` (stacked on `docs/widget-board-spec`), no PR yet: `WidgetBoardSwitch`
  (on under `TINY_SNAPSHOTS`; a development build keeps the sidebar window with the `TinyDevSidebarWindow` default),
  `Theme.Look.Board` tokens, `BoardLayout`, `BoardTile` (four width classes; value, warming, unavailable, never scanned,
  scanning, rescanning, failed, not installed), `BoardStrip`, `BoardRingGlyph`, and the minimum of step 2 to reach them:
  `BoardView` with the top bar (wordmark, `Board · Agents` with Agents off, the `…` menu with Search ⌘K and Settings…) and a
  live SYSTEM strip. Scenes `board`, `board-worst`, `blocks-board-tiles`; logic checks `BoardTests` (AC1 for a non-snapshot
  build, AC4's widths and strip width). Not done in step 1: the warning chip, Edit Board, the other strips, the Pressure swap
  line, tiles as buttons, a scrolling board (needs the owner's yes in `scripts/scroll-view-sites.txt`), AC1's distribution-build
  half and AC3's real-window screenshot.
- Step 1's tile caption is Stitch's 10 px fine print, read by D41's rule as `micro`, on one line: `4.3 of 12 cores` and
  `14.8 of 24 GB` fit a 1x tile; `Docker isn't on this Mac` wraps to two lines in its value-less tile. The Startup disk writes
  its free figure and its whole with one rounding rule (`69.5 GB free`, `of 494.4 GB`).
- 2026-12-13, step 2 built on branch `feat/board-shell` (stacked on `feat/board-blocks`, PR #119): every strip with real data
  (`BoardStrips.swift`: `BoardClean`, `BoardTools`, `BoardApps`, `BoardAgents`), the disk chip (`BoardChip`, D45), tiles as
  buttons opening the existing pages, D46 to D48, the window's default size from `BoardLayout.defaultWindow` (D49, 1110 pt
  wide with every tool page listed), and TOOLS and APPS wrapping at narrow widths (D42). Scenes `board`, `board-first-scan`,
  `board-scanning`, `board-worst`; logic checks `BoardStripsTests` (AC5's sum, CLEAN states, TOOLS ages, the chip, no
  Claude limit, the window size). Not in step 2: Smart Clean's progress bar (step 4, Q21), Pressure's swap line, the
  welcome step's removal (D33), the HIDDEN tray and Edit Board (step 5), AC3's real-window screenshot. Open from building:
  Q23; Q24 was settled on 2026-12-14 (D50).
- 2026-12-14: D50 built on `fix/board-window-min-size` (#124): the board window's minimum size is the whole board
  (`BoardLayout.minimumWindow`).
- 2026-12-14: the owner took every recommended answer to the open questions: Q1 to Q6, Q11, Q12, Q15 and Q18 to Q22
  became D53 to D66, and DESIGN.md's Board section follows D56 to D59. Q14 had no recommendation and stays open. Step 3
  is unblocked (D53); step 4 waits only on the Stitch render fixes above (D54 to D56 settle its open questions).
- 2026-12-14: the owner chose again for Q24: the board scrolls (D52), superseding D50; #125 removes `minimumWindow`, so the
  minimum width is 1024 pt again and the minimum height four rows. Q23 settled as D51: 19 of the 24 group names were wider
  than a 1x label's 64 pt (measured at `caption`, medium, 10.8 pt), so `CleanCatalog.boardNames` gives each a short name.
- 2026-12-14: a value too wide for its tile (`987.6 GB` in a 1x tile ran 2 pt past its inset in `board-worst`) steps down to
  `title`, then `subfigure`; `BoardStripsTests` measures every size the app writes against a 1x tile.
- 2026-12-14: D33 and D65 built on `feat/board-no-welcome`: with `WidgetBoardSwitch` on, the first launch opens the board with no
  welcome page and no permission step. A fresh install gets Default stored as an upgrade does (`FirstRunLook.launch`'s
  `hasWelcomePage`); the step counts as skipped, so the first scan asks for Full Disk Access (`beginLaunch(offersWelcomeStep:)`);
  Settings › General drops its `Welcome page` row. Logic checks in `FirstRunLookTests` and `PermissionTests`.
- 2026-12-14: D64's inventory written ([Kept → where](#kept--where-d64)) from a read of the code; the owner accepted every
  proposed line (D67), five drops included. Q14 closed: the Settings spec settled it as S17. AC12's inventory half is met;
  its owner acceptance of the real window is not.
- 2026-12-14: Settings split into [its own spec](2026-12-14-settings-redesign.md) (owner); it ships behind `WidgetBoardSwitch` and
  the cut-over waits for it.
- 2026-12-14, the Startup disk sheet (D31, AC11) built on branch `feat/board-disk-sheet` beside step 3: `BoardDiskSheet`
  (logic, `BoardDiskSheetModel.swift`), `BoardSheetFrame` and `BoardDiskSheetView` (`BoardDiskSheet.swift`), `AppState.openDiskSheet`
  and `boardDiskInputs` (`AppStateBoard.swift`); the Startup disk tile and the disk chip open it in place of the Storage page.
  Scenes `board-disk`, `board-disk-never`, `board-disk-group`, `board-disk-not-measured`, `board-disk-worst`; logic checks
  `BoardDiskSheetTests` (AC11: opening it reaches no engine). Not in it: a folder's own level (the Storage page keeps it), AC3's
  real-window screenshot.
- 2026-12-14: step 3 built on `feat/board-popovers`: CPU's and Memory's popovers under their tiles, Pressure opening Memory's
  (D22, D27, D53; `BoardPopoverModel.swift`, `BoardPopover.swift`), scenes `board-cpu`, `board-memory` and `board-memory-worst`
  (drawn in place: an in-process render draws no popover window), logic checks `BoardPopoverTests` (AC8: the tiles' targets,
  the three parts add up, the CPU caption, the top five, Quit through the window's question). Not in step 3: the process
  list's sheet and its Force Quit (D60), arrow keys between tiles, AC3's real-window screenshot.
- 2026-12-14: Smart Clean's scan in place built on `feat/board-scan-in-place` (D32, D34, D35): `Scan this Mac` scans on the board
  instead of opening the Smart Clean page; while the first-scan question stands it opens the Full Disk Access popover under the
  tile (`BoardScanAsk.swift`); the running scan's tile shows the place and the count, a white bar and Stop, which stops it.
  Scene `board-first-scan-ask`, `board-scanning` and `blocks-board-tiles` updated; logic checks `BoardScanTests`. Smart Clean's
  Review still opens the page until step 4's sheet.
- 2026-12-14: the owner chose to build step 4 from this spec without waiting for the Stitch render fixes (the renders are a
  comparison; where one departs from the spec, the spec wins), in two pull requests. Step 4's first, on `feat/board-review-sheet`:
  the Review sheet (D29, D30, D54, D55; `BoardReviewModel.swift`, `BoardReviewSheet.swift`) and its Empty Trash dialog (D28),
  `AppState.openReviewSheet`; CLEAN's arrow opens it at the top, a child at its row, More at the groups after the board's four
  (`BoardTarget.cleanMore`). Scenes `board-review`, `board-review-kept`, `board-review-worst`, `board-empty-trash`; logic checks
  `BoardReviewTests` (AC9 less the group popovers, which are designed in step 5 (D60), so D54 is checked on the one selection a
  popover will tick; AC10). Not in it: the Result sheet and its Stayed section (D39) and the green bar's segments (D56), both in
  the second pull request (the scanning bar, D34, came with the scan in place); a group's items inside its row (D67); AC3's real-window screenshot. `build-review`
  (read-only agent, xhigh) found no path where Clean sends other IDs than the sheet shows ticked; its two confirmed findings are
  fixed (a failed preview or Clean now says why on the sheet and holds Clean with the reason; a failed first scan offers
  Scan this Mac), and the sheet's Scan Again is the board's scan in place (`boardScanSmartClean`, which leaves a folder's Smart Clean first). Open
  from it: a tick while the preview loads cancels that Clean silently (shared with Smart Clean's page); the footer splits the
  selection while the dialog splits the preview, so they differ when the preview leaves an item out; runtime checks of the
  scroll to a row, Esc and ⌘R, a disabled Clean's tooltip, and Finder Automation refused on an Empty Trash.
- 2026-12-14: D68 built on `feat/board-no-old-pages`: `AppState.screen`'s observer puts the window back on the board and posts the toast
  (`BoardNotYet`), so every way to a page is caught in one place, and `ProcessesView` draws only the board while the switch is on. Every
  way to Smart Clean's scan (Find space, the menu bar, the Review sheet's Scan Again, the relaunch after `Allow Full Disk Access`)
  goes through `boardScanSmartClean`: it scans on the board, opens the first-scan popover under the tile, or says in a toast that it
  cannot scan now; a relaunch's Storage or Large Files scan starts nothing, since the board could not show it. Until each sheet is built, the
  board has no way to Large Files, Duplicates, Projects, Docker, Browsers, Applications, Login Items, Agents, the process lists, or
  Smart Clean's Cleaning and Done (step 4's Result sheet); a Clean confirmed in the Review sheet still runs, unseen except on its tile.
- 2026-12-15: D56 built on `feat/board-clean-bar`: Smart Clean's result draws one full green bar along its tile's foot, a part per
  CLEAN child then More in the strip's order, 2 pt apart, each at least the bar's height wide so a small group still shows
  (`BoardLayout.segmentWidths`); a scan's white bar takes its place, and a failure, a rescan and the menu bar's tile (M17) draw
  none. Logic check in `BoardStripsTests`; scenes `board` and `board-worst` show it. The Result sheet (D39) waits for its render:
  the old "Sift — Smart Clean Result" render predates the board's layout and offers an Undo D19 rules out. The owner chose its
  direction on 2026-12-15: it opens by itself when a clean ends; "Left to clean" is one line whose Review opens the Review sheet;
  the freed figure leads in green with "in the Trash" and "stayed" smaller beside it; Stayed lists one row per cause with its one
  action, always open (D70 to D73). The owner draws its render in Stitch from the agent's prompt (Stitch refused the agent's
  generation twice, "Precondition check failed").
- 2026-12-15: the owner kept the Result sheet opening by itself (D70) over a toast with a sheet only for Stayed, and asked for
  motion on every sheet. D74 built on `feat/board-clean-result`: `BoardSheetFrame` enters and leaves with `BoardSheetMotion`,
  so the Startup disk and Review sheets move and the Result sheet will (#153). 2026-12-16: the owner watched it on the canary (build 451)
  and saw it run; not yet watched with reduced motion.
- Next: the three tracks in [Remaining work](#remaining-work-in-three-tracks) (owner, 2026-12-16), each behind `WidgetBoardSwitch`
  (released: no; on in development and canary builds only, D7). Track A starts with the Result sheet once its render is approved;
  track C can start Edit Board now.
- 2026-12-15: D69 built on `feat/board-label-contrast`: tile labels semibold in `ink` behind `WidgetBoardSwitch`; renders in
  `~/scratch/2026-12-15-board-labels/`.
- 2026-12-16, track A design on `docs/board-track-a-design` (design only, nothing built): facts read from the code, then the owner
  took every recommended answer (D75 to D81). Cleaning on the tile needs no render (D78) and the CLEAN group popovers are dropped
  (D79), so two of track A's four items are settled; the Result sheet and the items inside a Review row wait for the owner's Stitch
  renders from the agent's prompts (private scratch `~/scratch/2026-12-16-board-track-a/`). Track A touches cleanup consent: each of
  its build pull requests runs `build-review` before it opens.
- 2026-12-16: the owner approved the three track A renders with the review's findings as build lines (D82) and settled D83 to D85.
  Every track A item now has an approved render or the owner's OK for none (D78, D79); track A's design is done, and its build is a
  later session, each pull request running `build-review` first.
- 2026-12-16: track B's direction settled, one question at a time, every answer the recommended one (D90 to D103), from a read of
  the old pages' code. Renders: 0 of 9 approved; the owner draws each from the agent's prompt (private scratch
  `~/scratch/2026-12-16-board-track-b/`), Large Files first.
- 2026-12-16, track C design on branch `docs/board-track-c-design`: the owner approved "Sift — Edit Board" as Edit Board's reference with
  the spec winning (D120 to D123) and "TinySift — Agents Tab" (D124 to D139), each after a `mock-review` and a `kyant-ui-rules` review by
  fresh read-only agents (the mock gates do not apply to Stitch renders). Timing settled: arrow keys and the swap line need no render
  (D129), the light appearance after tracks A and B (D130), Settings' renders now in their own session and the CoolDock comparison last
  (D131), S11 built first in track C (D128). Nothing built; next in track C: S11's switch, then Edit Board and the Agents tab.
- 2026-12-16: Large Files' renders reviewed (`mock-review`, `kyant-ui-rules`) and approved with their findings as build lines
  (D104 to D109). Track B renders: 1 of 9 approved; Duplicates next.
- 2026-12-16, track A's first build on `feat/board-result-sheet`: the Result sheet (D39, D70 to D77, D83, D84; `BoardResultModel.swift`,
  `BoardResultSheet.swift`). A Clean confirmed in the Review sheet, or the Result sheet's Empty Trash, hands its run to
  `AppState.boardCleanStarted`: the sheet closes and the Result sheet opens by itself when the report arrives; a run that threw opens the
  Review sheet, which says why; the Startup disk sheet opened meanwhile stays, and a Review sheet opened meanwhile turns into the result. It hugs its content (`BoardSheetFrame(hugsContent:)`), leads
  with freed in green or, with nothing freed, the larger of `moved to the Trash` and `stayed` in white, and lists one Stayed row per cause
  with its action (Copy command then reads Scan again). The Review sheet's `Last clean` line with Show Result stands while the report
  does (D84). Scenes `board-result`, `board-result-clean`, `board-result-trash`, `board-result-worst`, `board-review-after-clean`; logic
  checks `BoardResultTests`. Inferred while building: the sheet does not scroll, since a run leaves at most eight causes; at the window's
  least height a run that leaves all eight grows past its share rather than cutting a row (past D75's 85%). The `Last clean` line names
  every figure the sheet shows, `moved to the Trash` included, where D84's example names freed and stayed only. Stop's note (why core
  stopped the run) is drawn as a warning, as Done draws it; `Free now` reads the recorder's latest reading after the run.
  Cleaning on the tile (D78) is in the same build: the tile reads the page's meter and words (`SmartCleanRefreshRun.caption`, so the
  caption is the page's `Cleaning… N of M · P%`, not D78's `Cleaning ·`), redraws four times a second while the run goes, and Stop is
  held behind macOS's password dialog; scene `board-cleaning`. build-review (read-only, xhigh) found no consent or ID-scope defect; its
  confirmed findings are fixed. Open: a Clean refused after its confirmation (a scan elsewhere, protection not permitted) leaves the
  sheet with no word, as before this build. Not in it: items inside a Review row (D80, D81), AC3's real-window screenshot (a run on the
  real app would clean real files).
- 2026-12-17, track A's last item on `feat/board-review-items`: a group's items inside its Review row (D79 to D81, D85;
  `BoardReviewItems.swift`, `BoardReviewItemsView.swift`). The row's `›` to the old page is gone: its chevron opens the items in
  place, one group at a time, and a child tile opens the sheet with its group open. The rows are the Review panel's
  (`CleanReviewPanelModel`), so an item's tick moves only its own ID in the one selection; Show in Finder and `Always keep…` show on
  hover or keyboard focus (the `Always keep this path?` dialog over the board), Space is Quick Look, Return ticks, ↑↓ move.
  Scenes `board-review-items`, `board-review-items-worst`, `board-review-items-models`; logic checks `BoardReviewItemsTests`.
  Inferred while building: what Clean can take is one list largest first across the group's categories (D81's ten largest), and
  what an app holds or is report only follows it in the panel's order; why an item has no tick is said once after the items, not on
  each; an item a process or an app holds draws its whole line in orange; a click on an item's row moves the keys there and ticks
  nothing (the tick box and Return tick); `Show N more · <size>` counts what the hidden items hold, as each item's size does, so an
  open group's items can add up to more than the row's figure, which is what its tick takes (an unticked private-looking, in-use or
  report-only item is listed and counted): D81's check ("add up to the group's figure") is for the owner to reword or keep.
  build-review (read-only, xhigh) found no way for an item's tick to take an ID Clean should not; its confirmed findings are fixed
  (only the open group's items are built; the Trash keeps Quick Look, keyboard focus and Show in Finder and never shows a tick; the
  keys come back after `Always keep…`; an item's tick box is no focus stop; a note waits for its items; `Show N more` keeps `up to`).
  Open: reopening the same group from the menu bar's board leaves it closed if the person had closed it; Browser Caches' items open
  in the row instead of the Browsers page (D80); runtime checks: VoiceOver's default action on an item, ↑↓ scrolling to an item off
  screen, a focused item's tint, Quick Look on a file gone since the scan. Track A's build is complete with this; its owner
  acceptance and AC3's real-window screenshots remain.
- 2026-12-17: Duplicates' renders reviewed and approved with their findings as build lines (D110 to D113); D111 makes every board
  sheet say `selected`. Track B renders: 2 of 9 approved; Projects next.
- 2026-12-17, on `fix/board-open-built-sheets`: D68 read as written, "a page the board has no sheet for yet stays shut". Since step 4
  (2026-12-14) every way to Smart Clean from outside the board (a notification, Search, a toast's Review, the menu, the Disk map's
  card) still got the toast though the Review sheet was built; the check even asserted it. Now a page the board draws its own way
  opens that (`AppState.openOnBoard`): Smart Clean the Review sheet at its top, a card its own row with its items (D79, D80, Browser
  Caches included), Storage the Startup disk sheet, and CPU's and Memory's alerts their popovers, as the menu bar's tiles open them.
  The toast stays for a page with no board drawing yet: CPU's and Memory's full process list, Large Files and the other track B
  pages, Applications, a folder's Smart Clean.
- 2026-12-17: Projects' renders reviewed and approved with their findings as build lines (D114 to D116); the Kept → where line for agent
  worktrees corrected (their list is off in every build until the Projects sheet's build turns it on). Track B renders: 3 of 9
  approved; Docker next.
- 2026-12-17, track C item 1 of 5 on `feat/claude-usage-switch`: S11's switch (D128) and the Claude limit tile (D48, D136).
  `AppSettings.asksClaudeServer` (on by default, left by Reset, S21; Reset's note names it while the row shows) gates
  `ClaudeUsageClient.reading(at:asks:)` before the token is read; Settings › Agents shows `Ask Anthropic for Claude Code limits` with
  S11's note while `WidgetBoardSwitch` is on (`ClaudeServerAsk`). `AppState.boardLimits` carries Claude's limit only then, with the reset's
  clock and the run-out projected from `LimitHistory`, so the board and the popover in development builds show Claude's tile with D136's
  caption and the released popover shows none. Scenes `board`, `board-worst` and the popover's show the captions; logic checks in
  `ClaudeUsageTests` (Settings AC10: off, no token read and no request; the app's read follows the setting; Claude's tile only with the
  board), `AppSettingsTests` (S21) and `BoardStripsTests` (D136 captions and their fit). Not in it: the limit tile's popover (D136's
  run-out, reset, age and Turn off Claude limits) and a run-out tick on the board's bar, both with the Agents tab (item 4); a tile per
  account (D48), which no source names yet. Decision IDs: D140 is already Smart Clean's `ai` split, so track C's new ones start at D141.
  `build-review` (read-only, xhigh, on `40ad092`) found no path that reads the token or sends the request with the switch off; its two
  confirmed defects are fixed (the server's figures stayed in the limit history after off; Claude's tile took the popover's one slot
  from Codex's). Open from it: the board's limit tile shows an old answer with no age until the tile's popover (item 4); opening
  Settings › Agents with the switch on can ask once before the person turns it off; a release still asks with no visible switch until
  the board is on for release (PRODUCT.md's "a switch the user can see and turn off"), for the owner. Runtime checks: no traffic to
  api.anthropic.com with the switch off, VoiceOver on the caption, a 12-hour locale. Seen in the real window of a development build
  on 2026-12-17: Claude's and Codex's tiles with live figures and D136's captions, and the row in Settings › Agents; the owner's
  acceptance remains.
- 2026-12-17: Docker's renders reviewed and approved with their findings as build lines (D117 to D119, D200); track B's decision IDs
  continue at D200. Track B renders: 4 of 9 approved; Browsers next.
- 2026-12-17: D201 drops the renders for Browsers, Login Items and the Startup disk sheet's folder level; they build on the approved tool sheets' frame after one round of questions each. Renders left to draw: Applications and the Processes sheet (2 of the 9; 4 approved, 3 dropped).
- 2026-12-17: D201 amended: Browsers keeps its render, already drawn and in review on `docs/board-track-b-browsers`; only Login Items and the folder level go without. Renders: 4 approved, Browsers in review, Applications and the Processes sheet to draw, 2 dropped. Track B's next decision ID is D202.
- 2026-12-17: Browsers' renders reviewed and approved with their findings as build lines (D202 to D206); DESIGN.md's orange role now
  covers any board sheet's held-app line (D204). Track B renders: 5 approved, Applications and the Processes sheet to draw, 2 with
  none (D201); Applications next.
- 2026-12-17, on `fix/board-links-and-states`, from a read-only polish audit of the board (links, states, copy, icons): links the
  spec already decides, and silent states. CPU and Memory, from Search's Open and the menu bar's app rows, open their popovers (D67's
  Kept line for Search), and a request for a row the popover may not list is dropped; the popovers' `Show all processes` keeps the
  toast and names the list (`The full process list isn't on the board yet.`), and a toast names Memory, never RAM. The popovers' footer
  carries `Open in Activity Monitor` (D67, Kept). ⌘R on the board scans Smart Clean again once it has results, with no sheet or
  Search open and Clean not busy (a run, a Kept rule being saved) (D67, Kept); `…` › Search waits while a sheet is open, as ⌘K did.
  A run that ends under the Startup disk sheet opens, when that sheet closes, what it would have opened (D70): its Result sheet, or
  the Review sheet for a run that threw; a popover opened meanwhile or Find Large Files forgets it, and the Review sheet's `Last
  clean` line still opens the result (D84). Silent states: a Clean confirmed but refused (a scan elsewhere, the rules being read or
  saved, the guard held) says why in a warning toast before the ticks go back, which clears Clean's error; this closes the open item
  of the 2026-12-16 line, on the board and on Smart Clean's page alike (`CleanCardsOperations`), and `CleanState.execute` now sets the
  reason when the rules stop it, as `requestMove` does. CPU's empty chart says `Unavailable` when the readings failed, as its tile does (D38); `Scan
  Without It` waits, with its reason, while another operation holds the scan, as the page's pair does. Kept as is: a popover row's
  `—` means not measured yet, not unreadable, so D38's `Unavailable` does not apply. The seven items that need a design (errors with
  reasons, disabled reasons, one scanning look, moving between sheets, the header symbol's size) went to their own design session.
  `build-review` (read-only, xhigh, on `626122d`) found no change to consent, the preview's single use or the ticks; its five
  confirmed findings are fixed (the refusal's reason was cleared in the same turn by the ticks going back; ⌘R was on during a run and
  a Kept rule's save; an app row left a waiting result to open late; Find Large Files opened the result; a run that threw under the
  disk sheet opened nothing). Runtime checks outstanding: ⌘R with Search open on a development build; an app row from the menu bar
  with the main window closed; the popover footer's two links at the largest text size; `.help` on the disabled `Scan Without It`;
  Activity Monitor missing (the popover closes and nothing opens). An app row or a Search Open now closes an open Review sheet, even
  under its Clean confirmation, as a CPU alert already did; the dialog still decides, so consent holds.
- 2026-12-17, on `fix/board-review-keep-row-in-view` (owner, testing the canary): opening a group below an open one closed the one
  above, the list slid up under the pointer and left the person at the sheet's bottom, far from the row they clicked. A first fix brought the opened row to
  the list's top; the owner found it still jumped and chose to hold the clicked line still (owner, 2026-12-17): the group above
  fades its items out in place within `quick` (owner, asked for its own transition), then closes at once while the list scrolls the
  line back to where it was on screen (`BoardReviewPlaces`), then only the new items slide
  open below it within `base` (at once under Reduce Motion); `Show fewer` holds its line the same way. No native check drives a
  scroll or a motion: the owner checked both on the canary and accepted them (2026-12-17). The cut-over stays for later (owner).
- 2026-12-17, polish round design on `docs/board-polish-design` (design only, nothing built): a read-only audit of `main` at `8e63415`
  found about 50 small gaps on the board; another session fixes the ones the spec or DESIGN.md already decides, and the seven that change
  the UI come here in two groups. Group A, errors and their reasons: the owner took every recommended answer (D150 to D153), from a read
  of the code (a failed TOOLS tile and an `Unavailable` APPS tile end in D68's toast though each state keeps its failure message; Smart
  Clean's failed tile opens the Review sheet, whose notice line already says why; disabled controls explain only in tooltips; a scan
  draws four different ways). Decision IDs: this round takes D150 onward so track C's next ones (D142 on) do not collide. Three renders wait
  on the owner in Stitch from the agent's prompts (private scratch `~/scratch/2026-12-17-board-polish/`; Stitch refused the agent's
  generation again, "Precondition check failed"). Found on the way, for the fix
  session: a Large Files scan the user stops reads `Scan failed` on its tile (`AppState.pageFound` maps `.cancelled` to `.lost`).
  Group B, moving between sheets, and the title symbol: the owner took every recommended answer (D154 to D157), the last on the scene
  renders `board-disk` and `board-cpu` (`internaldrive` at `.icon(.medium)` sits smaller than its `title`-size volume name; CPU's symbol
  matches its `lead` title). Two more renders wait on the owner (Review from the disk sheet with its crumb; the Result sheet with Show
  Disk and a Stayed row open); D157 needs none. Five renders in all, then `mock-review` and `kyant-ui-rules` on them. The owner drew
  the five; `mock-review` and `kyant-ui-rules` (fresh read-only agents) found nothing that contradicts D150 to D157, one caption that
  passes a 1x tile, and build lines; the owner approved the renders with those lines (D160) and settled the crumb (D158) and Show
  Disk's older measurement (D159). Renders: 5 of 5 approved; the round's design is done. Next: the build, its own task behind
  `WidgetBoardSwitch`, after the fix session's branches land.
- 2026-12-17: Applications' renders reviewed and approved with their findings as build lines (D207 to D217). Track B renders: 6
  approved, the Processes sheet to draw, 2 with none (D201); the Processes sheet next.
- 2026-12-17, on `fix/board-copy-and-icons`: copy and icon consistency from the owner's list after a read-only audit (approved
  2026-12-17). The Review sheet's Clean reads `Clean <size>…` (`Clean…` for ticks that add up to nothing yet clean, `Clean` only while
  it is off), as Done's does; Smart Clean's symbol is its broom on the board, the menu bar's board and the scan toast, Pressure's is
  `memorychip`; a warning is the line triangle and critical the filled octagon on the tiles, the sheets and the floating notice
  (`Severity.symbol`; the Agents tab keeps D137's filled triangle), which `test-native.sh` checks; a tools tile whose scan found nothing
  says `Nothing to clean` on its caption line, never `0 KB` (`BoardTileContent.State.nothing`); one word per action (`Scan Again`,
  `Allow Full Disk Access`, `Show in Finder`, `Copy Command`); `Waiting for your password…`, `Last 24 hours`, `Nothing was quit`, no
  `through gh`; curly apostrophes in the strings the board shows; `Scan Without It` keeps its visible words as its VoiceOver name, with
  a hint; memory's and the disk's figures through `ResourceFormat` (`memoryOf`, `diskSize`; the disk toast now writes the tile's
  `16.6 GB free of 494.4 GB`, as M30 says); tooltips on icon-only buttons; the Startup disk sheet's Show in Finder on keyboard focus
  and as a row's VoiceOver action; OpenCode's logo is LobeHub's frame, without the lower half drawn here. Not in it: the design
  session's items (failed tiles' popovers, Unavailable and disabled reasons, scanning looks, moving between sheets, the header
  symbol's size).
- 2026-12-17, polish round group A built on `feat/board-polish-errors` (D150 to D153, behind `WidgetBoardSwitch`): a failed or
  `Unavailable` tile (Smart Clean, Large Files, Duplicates, Projects, Browsers, Docker, Applications, Login Items, an unreadable
  limit) targets `BoardTarget.reason` and opens `BoardReasonPopoverView` under it, never D68's toast; its sentence is the state's own
  message (`AppState.boardReason(for:)`; Smart Clean's is its scan's own, `CleanState.scanFailure`, never a later preview's or
  run's error), and `Scan Again` or `Try Again` runs that tile's own scan or read in place (`AppState.boardRetry`), opening nothing
  and starting no Clean. A retry another operation holds is off with its reason in words (`AppState.boardRetryHeld`), and
  Applications' read that core answers Busy keeps trying (`loadAutomatically`). Smart Clean's adds `Review Last Scan` while its
  last figures stay dimmed; its arrow stays and VoiceOver names the click `Show why`. The menu bar popover's unreadable limit keeps its Agents page
  (`MenuBarBoard.agentTiles`). The bug found in the design session is fixed: a Large Files scan the person stops is
  `PageFound.stopped`, no failure on the board (its tile reads as before a scan, a stopped rescan's earlier total gone too), while
  the sidebar still blanks the row (sidebar-figures S2). D152: the Review footer's words are Clean's hold, then Scan Again's lock, else the split or `Nothing selected`
  (`BoardReview.footerWords`); the Startup disk sheet's status line adds a held Measure's reason. D153: a TOOLS tile's caption is its
  scan's words and count (`Scanning · 41,203 checked`, the count alone in a 1x tile), no bar and no Stop; the Review sheet's scanning
  body and the disk sheet's measuring body show the words, count and a 320 pt white bar where the total is known. Build line (9) is
  applied to the Review header's subtitle and footer words (no rounded numerals). Inferred, agent: an unreadable limit's sentence, new copy
  (`<tool> wrote its limits in a form this version of TinySift can’t read.`); a 1x tile's count turns compact from 100,000
  (`1.3M checked`), since `999,999 checked` takes the whole 84 pt; the reason popover keeps no Turn off Claude limits, which comes with
  D136's limit popover (track C item 4); a stopped rescan's tile drops its earlier total (Large Files' state keeps none). Build
  review (`read-only-reviewer`, xhigh): the held retry, the Busy read, the misattributed Smart Clean sentence, the footer's
  numerals and the question's close are fixed; outstanding runtime checks: a second click on an open reason tile closes it, the
  reason gives way to the question without a flicker, VoiceOver reads `Show why`, a wrapped disk header line at the largest text
  size. Checks: `BoardReasonTests` (9) and the updated measuring check in `BoardDiskSheetTests`; scenes
  `board-scan-failed`, `board-reason-worst`, `board-review-held`, `board-review-scanning`, `board-disk-held` (renders, not the running
  app). Merged as #193 (`0cac301`). Group B (D154 to D159) is next, on its own branch.
- 2026-12-17: the Processes sheet's renders reviewed and approved with their findings as build lines (D218 to D227). Track B
  renders: 7 approved, 2 with none (D201); track B's design is done. Next: the builds, each its own task behind `WidgetBoardSwitch`.
- 2026-12-17, track C item 2 of 5 on `feat/board-edit`: Edit Board (D4, D24 to D26, D57, D58, D120 to D123), behind `WidgetBoardSwitch`.
  `BoardArrangement` and `BoardEditor` (`BoardArrangement.swift`) hold the order, the hidden tiles and the edit session, saved on every
  change under `board.arrangement`; `BoardEditView.swift` draws the editing strips, the HIDDEN tray and the top bar. Logic checks in
  `BoardEditTests` (AC7); scenes `board-edit` and `board-edit-reset`.
  `build-review` (read-only, xhigh, on `a127bf6`) found no path from Edit Board to a scan, a clean or a quit; its confirmed defects are
  fixed (a drop outside the strip moved the tile; a popover asked for hidden tiles led to a false toast). Runtime checks: a mouse drag
  and Esc during it, Return on a keyboard-focused edit control, VoiceOver actions, closing the window while editing; no screenshot of
  Edit Board in the real window yet; the owner's acceptance remains.
- 2026-12-17, polish round group B built on `feat/board-polish-sheets` (D154 to D159, behind `WidgetBoardSwitch`): a sheet opened
  from another (the disk sheet's Review, the Result sheet's Review and Show Disk, the Review sheet's Show Result) takes its place
  through `AppState.boardFollow`; the sheets behind it stay drawn, hidden and inert (`boardTrail`), so Back (⌘[) and each crumb
  step return to one where it was; a link to a sheet already in the trail goes back to it, so the trail holds each kind at most once;
  closing the open sheet closes the trail, and a sheet from a tile, the chip, a toast, Search or the menu bar or the run's own Result
  sheet starts with none. `BoardSheetCrumb` is the one crumb line: under the disk sheet's summary (which no longer repeats its title
  at its own level) and under the Review and Result headers. Show Disk sits after `Free now`, which drops rounded numerals (build line
  (9)); the disk sheet opened after a clean whose report stands reads `Measured before this clean` (`Inputs.cleanedAt`,
  `AppState.boardLastCleanAt`) and keeps Measure Again; it drops `internaldrive`. A Stayed row opens its paths inside itself with
  their sizes from the report (`CleanFailureGroup.sizes`, Swift only), largest first, ten then `Show N more · <size>`. Inferred,
  agent: D103's Clean Inside and Find Large Files Here are not built yet, so they have no crumb; the disclosure's VoiceOver words
  (`Show the items that stayed`); a Result sheet dropped by the next scan while it waits in the trail leaves only the trail
  (`boardDrop`). The agent's lines are built too: with a Stayed row open the parts between the header and Left to clean scroll
  (`ViewThatFits`, the shared `lookTableScroll`), a path gone since the run says `Gone · <folder>` and offers no Show in Finder, and a
  hovered path paints `rowHover` in place of its row's 5% (D160 build line (6)). Build review (`read-only-reviewer`, xhigh): the
  missing scroll, the `Gone` item, the stacked hover and two stale comments are fixed; the Review sheet's item lines still stack their
  hover on the row (track A code, outside this round). Runtime checks outstanding: a hidden sheet in the trail keeps no keyboard focus
  and takes no Return, Space, Esc, ⌘[ or ⌘R (it is `.disabled`); where focus and VoiceOver land after Back; the dim while one sheet
  fades into another. Checks: `BoardResultTests` (12, with the trail and Stayed paths), `BoardDiskSheetTests` (9, with D159); scenes
  `board-review-from-disk`, `board-disk-after-clean`, `board-result-stayed-open` (renders, not the running app).
- 2026-12-17, track C item 3 of 5 on `feat/board-keys-swap`: arrow keys between tiles and Pressure's swap line (D129), behind
  `WidgetBoardSwitch`. `BoardFocusMove` decides where an arrow goes from the frames the tiles report (TOOLS runs into APPS, a wrapped
  row is its own line) and `boardArrowKeys()` owns the focus. With the board on, `MachineRecorder` records swap at every sample and
  `swapLine` draws it from the first reading to the newest. Logic checks in `BoardKeysTests`; scenes `board` and `board-worst` show the
  line. The keys were driven in an off-screen window of a development build (focus moves, Return opens the tile); Tab order with the
  strips' own focus stop and VoiceOver were not.
- 2026-12-17, track B build 1 of 7 on `feat/board-track-b-build`: the Large Files sheet (D90 to D94, D104 to D112, renders D109),
  behind `WidgetBoardSwitch`, on the shared tool-sheet blocks in `BoardToolSheet.swift` that the next sheets reuse. The tile, Search,
  the menu bar, the disk sheet's Find Large Files and a relaunch's resumed scan open the sheet; D68's toast is gone for this tile.
  Moving goes through the page's own calls (`LargeFilesPageActions.requestMove`, `ConfirmDialog`), no new route. Build review
  (`read-only-reviewer`, xhigh) found no file at risk; fixed: reopening from the tile or the menu bar dropped a folder scan (D94),
  the caption read `not scanned yet` after a relaunch while the tile showed the saved total, Stop took a double click on Scan Again,
  a held Move gave no reason, a notice with no Undo could not be closed. Inferred, agent: the chips wrap onto a second line rather
  than scroll (a new `ScrollView` needs the owner's yes, `scroll-view-sites.txt`); Esc closes the sheet and a scan keeps running (D94),
  where the page's Esc stopped it; Scan Folder… and Whole Home sit in the header; the disk sheet's Find Large Files follows to the sheet
  (`boardFollow`, D154) with the crumb and Back to the disk sheet in the shared tool header (`board-large-files-from-disk`), while a tile,
  Search or the menu bar starts a new trail; Esc and Close close the whole trail, and a folder scan survives reopening. Not built: `Show fewer`, the tile's 2 pt ring while its sheet is open, the disk sheet's per-folder Find
  Large Files Here (D103, with the folder level). Outstanding runtime checks: a real-window screenshot against the renders (AC3), the
  chips at the narrowest window, Esc while the preview is building (the confirmation may then show over the bare board), Finder
  Automation refused, Full Disk Access missing. Scenes `board-large-files*` (renders, not the running app).
- 2026-12-18, track B build: the Duplicates sheet on `feat/board-duplicates-sheet` (D92, D95, D110 to D113), behind `WidgetBoardSwitch`,
  on the shared tool-sheet blocks of build 1. The tile, Search and the menu bar open the sheet; D68's toast is gone for this tile. Moving
  goes through the page's own calls (`DuplicatesPageActions.requestMove`, `ConfirmDialog`), Empty Trash through D28's dialog, no new route.
  With the switch on the list stays editable after a move (D110) and Undo puts back the last move that left files in the Trash; a kept copy
  chosen since is asked of core again, and the result line says so if that fails. Switch off, the page is as before. Where a spec line and
  the render differ the line won: `2 of 5 selected`, `· N selected` on a chip, per-copy Quick Look and Reveal in Finder with no foot
  buttons. Inferred, agent: Esc closes the sheet and a scan keeps running (D94, as build 1); the group list is uncapped and the cap of ten
  applies to a group's copies; the last group moved leaves the empty body with Scan Again, which after Empty Trash still says nothing is left and never that the scan found nothing; a copy any of whose links reached the Trash leaves the list at once, as in core; Empty Trash ends the line and its Undo only when the Trash was emptied (Large Files' line follows the same rule); the result line is hidden while scanning. Not
  built: the tile's 2 pt ring while its sheet is open, Find Duplicates Here on the board (with the folder level). Outstanding runtime
  checks: a real-window screenshot against the renders (AC3), hover and keyboard focus on a copy line, Quick Look, Empty Trash through
  Finder and with Automation refused, Full Disk Access missing, scrolling a list of thousands of groups, Esc while the preview is building.
  Scenes `board-duplicates*` (renders, not the running app).
- 2026-12-18, track B build: the Projects sheet on `feat/board-projects-sheet` (D90 to D94, D104 to D106, D108, D114 to D116,
  D124), behind `WidgetBoardSwitch`, on the shared tool-sheet blocks. It lists projects with their agent worktrees indented under them,
  and one Clean takes the ticked build output and the ticked worktrees. The tile, Search and the menu bar open it on a new trail;
  no sheet links to Projects yet, so `boardFollow(.projects)` is unused and Back has nothing behind it today. Opening scans nothing
  and reads no worktree until the sheet holds a list (D94). Clean goes through the page's own
  `ProjectsState.requestClean` and `ConfirmDialog.confirmMove`, and Empty Trash through the Large Files route
  (`emptyTrashAfterLargeFilesMove`), no new route. Worktrees are read and moved behind `AgentWorktreesSwitch` (Develop menu:
  Agent Worktrees), on the board only; the Agents page stays on `built`. Inferred, agent: a project with uncommitted changes reads
  `Uncommitted` alone; the result line says `<size> freed` (`up to <size> freed` when core's figure is an upper bound, as the Result sheet) for what was
  removed for good beside `<size> moved to the Trash`, carries a × calling `ProjectsState.dismissNotice` (no Undo, D104), and drops the
  Trash part once Empty Trash has run (an emptied Trash with nothing else ends the line); a project row past ten stays shown while it
  is open or holds any tick, a folder's or a worktree's; a worktree row's focus id is prefixed (`worktree:<path>`) because core can list
  a locked linked worktree as a project too, under the same path;
  worktree rows are 52 pt (D90, the render drew 44); a lock's reason takes the caption's line on hover or focus; `in N projects` counts the projects with build output to clean; an open worktree
  says `Git forgets it` and promises no Put Back. Not built: `Show fewer`, the tile's 2 pt ring while its sheet is open, a folder
  scope. Outstanding runtime checks: a real-window screenshot against the renders (AC3), a real Clean with a worktree move, Stop
  during a Clean, Empty Trash with Finder Automation refused, the lock's reason from keyboard focus. Scenes `board-projects*`, `board-projects-freed` the
  for-good line (renders, not the running app).
- 2026-12-18, track B build: the Docker sheet on `feat/board-docker-sheet` (D90, D94, D106, D108, D111, D117 to D119, D200), behind
  `WidgetBoardSwitch` and, as its tile is, `DockerPageSwitch`, on the shared tool-sheet blocks. The tile, Search and the menu bar open it
  as a new trail, a sheet's link follows with the crumb, and with the page's switch off D68's toast stays. Removal goes through the
  page's own calls (`DockerState.requestClean`, `ConfirmDialog`), no new route. Inferred, agent: after a removal the card's figure is the
  sum of the rows still listed, since the scan's total counts what is gone; the header has no Scan Again then, the footer's holds ⌘R;
  Scan Again in a sheet with no list is gray with ⌘R and only the first Scan is blue; `Show N more` counts a kind's images, containers
  or volumes, so `Shared layers` and the cache rows always show, and `Untagged images` is the sheet's first Images row (the page keeps
  its order); the tile reads the card's figure (`BoardDockerSheet.held`: the scan's total, then the rows still listed after a removal);
  turning the Docker page's switch off closes an open Docker sheet and drops it from the trail, and a sheet's link to it refuses; a
  Scan or Scan Again that is held says why in a quiet line under the buttons of a sheet with no list; a tick's spoken label joins name
  and detail as the row's does; the result line has no × and no Undo, since Docker keeps the line until the next scan (no `dismissNotice`); the header has no caption when Docker is not
  installed, remote or errors, since the body's title says it; only Docker Desktop (and a runtime not read yet) takes the app's icon,
  and `Open <runtime>` shows only for Docker Desktop, OrbStack or Rancher Desktop when that app is found. Rows have no hover controls
  and no arrow-key focus: each tick is its own Tab stop. Not built: the tile's 2 pt ring while its sheet is open, `Show fewer`.
  Outstanding runtime checks: a real-window screenshot against the renders (AC3), a removal on a real engine from the sheet, Open on a
  stopped Docker Desktop, the app icon on a Mac with Docker Desktop, VoiceOver. Scenes `board-docker*` (renders, not the running app).
- 2026-12-18, track B build: the Browsers sheet on `feat/board-browsers-sheet` (D92, D96, D202 to D206): the Browsers tile, Search and
  the menu bar open [`BoardBrowsersSheetView`](../../macos/Sources/Tiny/BoardBrowsersSheetView.swift) as a new trail, with segments
  Clean, Extensions and Open tabs; with the switch off the page is unchanged. Every write is the page's own: `BrowsersState.requestClean`
  with its confirmation and quit, its Undo, its extension removal, `BrowserTabsState`'s close and Undo, and Large Files' Empty Trash
  route. Choices no line settled (Inferred, agent): core keeps a privacy clean's backup in the Trash, so Empty Trash ends Undo wherever it
  runs (the shared route, `AppState.emptyTrashAfterLargeFilesMove`, and a Smart Clean run whose report has the Trash row emptied), and
  the result line says so beside the button, with the tooltip's words; an Undo that failed and can be tried again holds Scan Again,
  while a standing Undo and one whose backup is gone (core's `backup` refusal) do not: that line says `Undo is no longer possible: its
  backup is missing.`, offers no Undo and has a ×, which closes it with no scan; a Clean that would quit a browser waits while an Undo
  stands, and the running browser's line then gives that reason (`Scan Again first: cleaning quits <browser> and scans again, which
  ends Undo.`) instead of "Clean quits it first."; the Clean's result line stays across closing the sheet and the tabs line ends with
  it; an open row keeps the page's per-profile `Clean profile…` (B28); opening the sheet scans nothing (only a quit seen later, or
  the window shown again, scans); ⌘R is the header's Scan Again once it shows, and the hub's Scan only before; a row's size is exactly
  what its ticked parts take (`0 MB of 220 MB` with nothing ticked), gray only when its plan is empty; Extensions end in
  `Show N more · <size>` and `Show fewer`; the segments take System Blue for the picked one (DESIGN.md Colour roles), as the render.
  Build lines won over the render: a running browser's offline site data has no tick, and the tabs line names the last close
  alone (D203). Not built: favicons (D205), profile avatars. Outstanding runtime checks: a real-window screenshot against
  the renders (AC3), a real quit and Clean, the Automation prompt, Finder Automation refused, an Undo that keeps failing, an Empty Trash
  in Finder (the app sees none: Undo then fails with its backup missing and ends). Scenes `board-browsers*` (renders, not the running app).
- 2026-12-18, track B build: the Applications sheet on `feat/board-applications-sheet` (D97, D207 to D217), behind `WidgetBoardSwitch`,
  on the shared blocks in `BoardToolSheet.swift` (`BoardToolList` gained a lazy stack that scrolls the row ↑ and ↓ focus into view, and maps an action's focus id to its row). The tile, Search and the menu bar open it on a
  new trail; D68's toast is gone for this tile. The uninstall review, the update review and the uninstall report take the sheet's place
  in the same frame. Uninstall goes through `UninstallState` and `ConfirmDialog.confirmMove`, Quit through `AppQuitControl` and
  `ActionState`, Homebrew updates through `CaskState`; no new route. Inferred, agent: `Running` sits inline after the app's name (the
  approved render), and a blocked app's reason takes a caption line under the name on hover or keyboard focus, so other rows are centred;
  a quit for an uninstall holds Update All and each Update while it runs, and the review it then opens never lands over an open update
  flow (D213); a refused quit is said once, on the result line, with no toast (the page keeps its toast); the update run, the uninstall payoff, a refused quit and a held press
  share the result line under the header; Refresh Apps and Check for Updates sit in the header's `⋯`, with no Scan button and no ⌘R; Esc
  is Back in a review or the report and Stop during a move; Close and the dimmed board are refused while a move runs; closing the sheet
  drops an open review, and a quit that lands after the sheet left opens none. Not built: the Homebrew install flow, the sidebar's seen
  mark for Applications. Logic checks in `BoardApplicationsSheetTests`. Outstanding runtime checks: a real-window screenshot against the
  renders (AC3), a real quit through the D210 dialog, Finder Automation refused, the columns at the narrowest window, VoiceOver and Tab
  through the row actions. Scenes `board-applications*` (renders, not the running app).
- 2026-12-18, track B build: the Processes sheet on `feat/board-processes-sheet` (D27, D53, D67, D99 to D101, D127, D218 to D227), behind
  `WidgetBoardSwitch`, in the board sheet frame, header, crumb and 52 pt rows of `BoardToolSheet.swift` but not in the tool-sheet card and
  footer recipe: a table with a `CPU · Memory` switch, the range control (`15m · 1h · 6h · 24h`, one range for both measures, a step with too
  little history dimmed with `Available after …`), the lane across the width with `Since HH:MM` as its left end label and `Now` at its right,
  the Breakdown as one 8 pt bar with a one-line legend, the filter, the kind chips, sortable column titles and rows ending in a chevron.
  Ways in: the CPU and Memory popovers' `Show all processes` (`AppState.openProcessesSheet`, a new trail on the popover's measure; before, a
  toast). Search's Open and the menu bar's app rows still land on the popover (D67, Kept). Refresh (⌘R) and `⋯` (Open in Activity Monitor,
  Monitor Settings…) are in the header (D221). A row opens its level in place (click, Return, the chevron, View Details in the right-click
  menu with Reveal in Finder; ↑ and ↓ move): an app, background process or fold (`StatsDetailPanelModel`, `ProcessDetailClustersModel.app`)
  or an agent session (`.session`, D220) with the crumb `Processes › <name>` and Back (⌘[), today's figures (`% of one core` with `of this
  Mac`, the stats, `5 min` the signed memory change), the 5-minute strip on CPU, the process tree in today's kind groups opening inside their
  52 pt row as 36 pt rows with no `Show N more` (D222), CPU and Memory on every process (D223), each live process's `⋯` (Quit, Force Quit,
  Copy PID), Ports as `:<port> ↗` chips, and the footer: Reveal in Finder (Open folder, Copy path for a session), Force Quit on
  `Theme.destructiveFill` and Quit on System Blue, `Quit all N` and `Force Quit all N` on a fold, no label ending in `…` (D226). Every action
  goes through `StatsDetailActions` and `AgentsDetailActions`, which only ask through `ConfirmDialog`, bound to PID plus start time; the
  sheet claims the same `ActionState`; no new route. CPU's breakdown takes solid cyan tints (`Board.cpuParts`, D224, DESIGN.md colour
  table). A table row's hover lights its kind's part of the Breakdown and a
  part's hover lights its rows (DESIGN.md › Board); the rows are direct children of the list's lazy stack, so a long table builds only what
  scrolls into view; a kind group's row says the real process names on hover (PD-U03). Inferred, agent: the table's sub-line follows the
  approved render (D227): an agent session `Agent · N processes`, a macOS process `macOS`, an app `N processes`; `Last 5 min` sorts by the
  mean of its trend (today's column does not sort; D99 says each sorts); the rows keep their order while the pointer is inside the list, in
  the table and in a level (`LookRowHold`'s rule, `[I 4]`, D219: `BoardProcessesLevel.holding`); `Agents turned off` keeps today's words, `No
  apps in Agents`; the crumb `Processes › <name>` repeats the level's title, by D99 and the render (an exception to D158); the agent session
  level keeps CPU as its lead and the tree's order even when opened from Memory, as today's session panel does; a 5-minute memory growth at
  the critical line and a low `Spends` line read in the board's orange, not red (red is irreversible); the ports error line is `AppState.listenersError`; the
  figures' columns head the level's list (`CPU`, `Memory`); a measure's switch moves within the open sheet (`BoardSheet.processes(kind)`).
  `BoardToolRow` gained `accessory`, `lit` and `indent`; `LookTrend` and `LookAxisLabels` lost `private`. Not built: the tile's 2 pt ring
  while its sheet is open, drag to `Drop to quit` (dropped, D67), a scene of the `⋯` menus open. Outstanding runtime checks: a real-window
  screenshot against the renders (AC3), a real Quit and Force Quit from a level, the level of an app with real roles (kind groups), the
  agent session's level on a live session, Esc and ⌘[ with the keyboard, VoiceOver on rows and sorts, the 5-second age tick. Scenes
  `board-processes`, `-memory`, `-detail`, `-detail-memory`, `-session`, `-fold`, `-refused`, `-ended`, `-first`, `-unavailable`, `-nomatch`
  and `-worst` (renders, not the running app).
- 2026-12-18, Track B built: all seven sheets (#200, #202 to #207) behind `WidgetBoardSwitch`. The final cross-sheet review
  (`code-reviewer`) found no critical or high issue; this fix moves Browsers' Undo ending out of the sheet view so a Smart Clean
  that empties the Trash ends it wherever it runs. Accepted as page fixes, which also reach the released pages with the board off:
  a partly moved hard-linked duplicate leaves the Duplicates list as core already treats it (`DuplicatesState.apply`); Large
  Files' Empty Trash ends its line only when the Trash was emptied, and an emptied Trash ends the Browsers page's Undo
  (`LargeFilesTrash.outcome`, `LargeFilesScreen`); a Browsers Undo whose backup is gone stops holding Scan
  (`BrowsersState.backupGone`). Left as debt: `BoardToolRow` sets size width, details inset and extra columns two or three ways
  each (fold into `BoardToolRowColumns`); `openOnBoard` repeats the new-trail lines per sheet. Not built in track B: Login Items
  and the Startup disk folder level (questions first, D201), the tile's 2 pt ring while its sheet is open. Outstanding for the
  owner: real-window screenshots of each sheet against its renders (AC3).
- 2026-12-18: cut over (owner: yes, no release yet). The board is the only main window in every build: `WidgetBoardSwitch` and its
  `DevFlag`, the sidebar window, every page view only it drew, the Welcome page and its permission step, the `--stage` tour, their
  scenes and their checks are deleted; "behind `WidgetBoardSwitch`" in the lines above now means on in every build. Until each sheet
  ships, users lose Login Items, the Agents page and Storage's folder levels: their tiles and links keep D68's
  toast. The page states stay for those sheets.
- 2026-12-19: the board's axis review (`detail-review`, read-only, 121 scene renders measured) and its fixes on
  `fix/board-axis-polish` (D228 to D230): the process rows' `⋯` keeps its 24 pt circle and the figures their columns, Edit Board
  keeps every strip where the board has it, each sheet's footer keeps its height with no button, Duplicates' result line grows
  with its text, the sort arrow and a scan's spinner hang beside their word so the word keeps its edge or centre, a disk sheet's
  smaller items keep the picture column, the filter's glass sits 12 pt in, the chart's live dot ends on its edge, and the scene's
  popover arrow is part of the panel. Left: ConfirmDialog's 6 and 14 pt paddings (shared by the whole app, a pull request of its
  own); an empty or scanning sheet body sitting under the header with most of the sheet empty below, and Browsers' Extensions
  slot that moves the size column (both need a design); the Processes sort arrow and the disk sheet's measuring spinner, which
  share the fixed cause but were not in the review's findings; hover, focus and open menus, which no scene draws; AC3's
  real-window screenshots.
- 2026-12-19, on `fix/board-detail-polish`, from a read-only detail review of `main` at `c3dfacf` (icons, copy, states; five read-only
  agents and scene renders) and the owner's picks of its recommendations: held controls say why in words on every tool sheet (the
  footer's hold before `Nothing selected`, a line under a body's Scan; D152), and a body's first Scan takes ⌘R where the header has no
  Scan Again; Large Files' and Duplicates' Scan Folder… keeps the trail and its crumb (D154); Search lists no Overview and calls its
  group `Board`; Settings › Monitor drops Sidebar pages and the stored set no longer filters Search (D123, Settings S16); `Show in
  Finder` everywhere, the Processes sheet included (over D225's word); title case on the Processes level's buttons; curly
  apostrophes in shown strings; one hold sentence (`Wait for Clean to finish.`, `Wait for the current task to finish.`); `Tool prune`
  without `at most` before its `up to`; Projects' `Scan`; a Browsers sheet whose every profile macOS keeps private says Full Disk
  Access with Open Settings, never `Nothing to clean`; the Processes Breakdown with no parts says so; the Processes segments take the
  app's focus tint; Docker holding nothing reads `Nothing to clean`; the disk sheet says `Unavailable` as its tile does; `Empty
  Trash…`; Large Files and Duplicates say `Scanning again ends Undo.` while Undo stands, as Browsers does; `select` for `tick` in
  tooltips; an app with no readable icon draws macOS's generic app icon, not a glyph that read as a tick box; Reset Board is off
  while the board is in its first order; a strip with every tile hidden says so; Reduce Motion drops the Review sheet's fade and its
  wait; the menu bar's Smart Clean keeps `Waiting to scan`. Not in it, for the owner: one rounding rule in a list of sizes (Visual
  axes rule 6 against `ByteCountFormatter`'s dropped zeros), one form for a partly selected figure (Review `4.3 GB of 12.7 GB`,
  Projects and Browsers `1.2 of 3.2 GB`), a permission failure in the reason popover (core names it `Not supported`), the Agents
  segment's `Not built yet` (#208 replaces it), and the Needs design list of the review (tool sheet states across sheets, dates and
  ages, the Applications move, the Processes filter and ports, Edit Board's keys).
- 2026-12-20: D231 built on `fix/board-bar-lane`: a bar on a tile's foot stands on the 10 pt bottom inset, level with the arrow's and
  the Stop's foot, and its round ends no longer run into the 20 pt corner's rim; CLEAN, AGENTS with a limit, and the menu bar
  popover's Smart Clean and agents rows keep the 8 pt lane under every value (`BoardTileContent.barLane`, `\.boardBarLane`). Checked on
  scene renders (`board`, `board-scanning`, `board-worst`, `board-edit`, `board-cleaning`, `board-first-scan`, `popover-calm`,
  `popover-warning`); not on the real window.
- 2026-12-20: D232 to D241 decided through `kyant-intent` and `grilling` (owner). Problem: a JavaScript developer cannot tell from
  the board that the app clears `node_modules`, and cannot clear only `node_modules` in the Projects sheet. Evidence: the Projects
  tile's caption holds only the scan's age (`BoardStrips.swift`); a scan ticks every kind of a sleeping project's output
  (`ProjectsModel.initialTicks`); the CLI already restricts to `--category node-modules`. A read-only dry run on the owner's Mac
  (2026-12-20, 1-day idle) found `.build` 6.69 GB, `target` 5.56 GB, `node_modules` 2.27 GB in 28 folders, `.turbo` 312 MB, `dist`
  96 MB, `.next` 46 MB, `__pycache__` 4 KB: per-name chips would be seven, three under 100 MB, hence D232's top three plus `Other`.
  Assumption: developers want to clear by kind, not only by project. Post-ship check: from the board, tile, chip, Clean and the
  confirmation clear only `node_modules` (four clicks after a scan; a first visit adds Scan, D94). Before the build: check whether
  the scan's `node_modules` sizes count pnpm's hard-linked files that a delete would not free (the caption could overstate).
  A fresh read-only review of the draft found the 90-day tick gap, row ticks re-ticking hidden folders, worktree ticks, unstable
  `kind` strings and a vanishing chip; D233, D234, D232 and D240 settle them. Nothing built.
