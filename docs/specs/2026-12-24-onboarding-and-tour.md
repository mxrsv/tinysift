# A guided first clean, and one place to scan

Started: 2026-12-24 · Owner: maintainer · Repo: `tinysift`

## Goal

A person who opens TinySift for the first time gets from the welcome to their first clean in one flow of five steps: welcome, Smart Clean's tile,
scan, choose, Clean. To make that flow one place, Smart Clean's scan moves into its sheet: today the first scan runs in the tile, the Full Disk Access
question hangs from the tile as a popover, and the next scan starts in the sheet.

- Demand evidence: the owner asked for onboarding and a product tour, then for a tour that mainly teaches how to clean, then noticed that
  Smart Clean scans from two places (all 2026-12-24). No outside user has asked.
- Pre-build test: done on 2026-12-24 with pictures. The owner compared five kinds of onboarding and three rounds of mocks, and approved the last one.
- Post-ship check: the owner opens a build under a new bundle identifier, as a new person would, and reaches the Clean button without
  help. The app has no analytics, so no completion rate is measured.

## Scope

- Part A: every scan of Smart Clean a person starts opens its sheet, which holds the Full Disk Access question, the progress and the results.
- Part B: one welcome card, a step on Smart Clean's tile, then three on its sheet, under a dark overlay, and `Show Tour` in the `…` menu.
- A `DevFlag` for each part.

## Out of scope

- What the Full Disk Access guide says and draws, Finder Automation, and Settings › Permissions.
- What a scan finds, what is ticked ahead, the confirmation, and every deletion route.
- The scans of Large Files, Duplicates, Projects, Docker and Browsers: they already run in their sheets (D94).
- A folder's Smart Clean, which already runs in the sheet (D103).
- A "What's New" screen, a tour of the rest of the board, and any setting inside the welcome.
- A third-party package, and TipKit: Apple's [TipKit page](https://developer.apple.com/documentation/tipkit) says not to use tips to guide people through an app.

## Decisions

| ID | Owner's decision (confirmed, in English) | Requirement | Acceptance check |
| --- | --- | --- | --- |
| D1 | Smart Clean scans in one place, its sheet. | Pressing `Scan this Mac` on the tile opens the sheet and starts there; the question, the progress and the results show in it. No popover hangs from the tile for a scan. | AC1, AC2 |
| D2 | Onboarding and the tour are one flow. | Four dots on the steps after the welcome: the tile, scan, choose, Clean. The welcome has none (2026-12-24: a single card with a row of dots confused the owner). | AC4 |
| D3 | Onboarding is a card with a picture (kind B of the five shown), cut from three cards to one. | The welcome is one card: picture, title, one line, the promise of D6, `Skip`, `Get Started`. | AC4, AC8 |
| D4 | The tour mainly teaches how to clean. | The steps after the welcome point at Smart Clean's tile, Scan, the groups and Clean, and at nothing else. | AC4 |
| D5 | A dark overlay surrounds what a step points at (chosen over no overlay). | Everything but the pointed control is dimmed; the control keeps its colours and wears the blue ring. | AC8 |
| D6 | The welcome says that nothing is deleted without the person's yes; the first scan still asks for access it does not have. | `Nothing is deleted until you confirm.` stands on the card. Full Disk Access is asked when `Scan this Mac` is pressed. | AC2, AC8 |
| D7 | The tour starts on the board; no sheet opens by itself (after trying the first build, 2026-12-24). | `Get Started` and `Show Tour` light Smart Clean's tile alone. The person presses it, the sheet opens, and the next step points at Scan. | AC4, AC5 |
| D8 | Onboarding asks for Full Disk Access right after the welcome, with a button that opens System Settings and `Not Now` (2026-12-24; replaces asking only at the scan). | `Get Started` opens the app's own three-step guide where macOS has not granted access, else goes on. Closing it, granted or not, goes on to the tile. | AC2, AC4 |

These change decisions of [widget-board](2026-12-13-widget-board.md), whose rows are amended in the commit that builds each part:
D32 (the question under the tile) and D151 (the failed tile's Scan Again scans on the board) by D1; D33 and D65 (no welcome step, which D33 also says of Full Disk Access, now asked by D8; the look
picker stays gone) by D3; D27 (the board is not dimmed) by D5; D23 (the `…` menu) by `Show Tour`. D34 stands for the bar in both places.
D265 stands: on a scanning tile only the round Stop takes a click.

## Copy

Drawn in the mock the owner approved, but for the tile's step (D7). The words on the sheet itself are today's, except the question's shorter line.

| Place | Title | Line | Buttons |
| --- | --- | --- | --- |
| Welcome card, with a picture of the board | Welcome to TinySift | See what fills your Mac, and clear it safely. Under it, quieter: Nothing is deleted until you confirm. | Skip, Get Started |
| Step 2, at Smart Clean's tile on the board | Start here | Smart Clean finds what you can clear. | Skip |
| Step 3, at the sheet's `Scan this Mac` | Scan first | It only reads. Nothing is removed. | Skip |
| The question, in the sheet | Full Disk Access | Without it, some folders are left out. Scanning only reads. | Scan Without It, Allow Full Disk Access |
| Step 4, at the groups | Choose what goes | Uncheck anything you want to keep. | Skip, Next |
| Step 5, at the sheet's Clean button | Clean when you’re ready | TinySift asks once more before it starts. | Done |

## Inferred, not decided

| Line | Source |
| --- | --- |
| The sheet already has a body for never scanned and one for scanning (`BoardReview.Body`, [`BoardReviewModel`](../../macos/Sources/Tiny/BoardReviewModel.swift)); Part A adds the question's body and changes who opens the sheet. | Code read |
| "A scan a person starts" is the tile, ⌘R on the board, the menu bar's and Search's scan, a failed tile's `Scan Again`, and the relaunch after `Allow Full Disk Access`. A scheduled scan opens nothing. | Agent's choice |
| Opening the sheet any other way still scans nothing (D94). During the tour the tile opens it without scanning, so the next step can point at the real button; outside the tour the same press scans (D1). | D94; Agent's choice |
| Closing the sheet during a scan does not stop it; the tile shows the progress, as today. | D94 |
| A fresh install is a launch whose defaults hold neither [`PermissionState.introKey`](../../macos/Sources/Tiny/PermissionState.swift) nor a stored look, read where [`FirstRunLook`](../../macos/Sources/Tiny/FirstRunLook.swift) reads them, before this launch writes any key. Today's app writes the first one at every launch that finds it missing. Step 2 of the build checks that the released 0.16 does too; if not, it adds a key 0.16 always writes. | Code read; 0.16 not checked |
| The guide has no dot of its own: it is the app's existing sheet, and a Mac with access granted never sees it. `Show Tour` does not open it. Reopened by macOS within 30 minutes of the guide, the flow goes on at the tile. | Agent's choice |
| The welcome shows once and counts as seen when it appears, so quitting halfway does not bring it back. | Agent's choice, from Apple's onboarding guidance |
| `Skip`, on the card or a step, and Esc end the whole flow and leave the sheet as it is. A click on the dim does nothing, so a stray click does not lose the tour. | Agent's choice |
| Pressing the tile and `Scan this Mac` is how steps 2 and 3 end. In step 4 the ticks work too. In step 5 the Clean button does not act until `Done`: the tour never leads into a deletion by itself. | Agent's choice |
| Between steps 3 and 4, while the question stands or the scan runs, nothing is dimmed and no step shows. | The approved mock |
| Steps are drawn inside the window, found by anchor (`BoardPopoverAnchor`, [`BoardView`](../../macos/Sources/Tiny/BoardView.swift)); a system popover closes on an outside click and sits outside the dim. | Agent's choice |
| The welcome's picture is drawn by the app's own views over fixed sample figures, so it never shows an old design. VoiceOver skips it. | Agent's choice |
| `Show Tour` starts at the tile; pressing it goes on to scan when nothing was scanned, else to choose. It is off while Smart Clean scans or cleans, and while another sheet or Edit Board is open. | Agent's choice |
| D6's promise holds on every page: Smart Clean, Large Files, Duplicates, Projects, Docker, Browsers, Applications and Leftovers each confirm first. `Scheduled Clean`, off for release, moves caches to the Trash with no dialog once chosen in Settings: read the line again before that switch goes on. | Code read |
| Built after 0.17.0, whose scope is frozen (R6 of [release-0.17](2026-12-20-release-0.17.md)). | R6 |

## Behavior and error cases

- Entry: the first time the window appears on a fresh install. A login launch that shows no window keeps the welcome for the first time it
  does. Snapshot, smoke and other noninteractive runs never show it.
- Exit: `Skip`, Esc or `Done`. None of them scans, ticks or cleans.
- States:

  | State | Behavior |
  | --- | --- |
  | The question stands when `Scan this Mac` is pressed | The sheet's body becomes the question. `Scan Without It` scans in the sheet. `Allow Full Disk Access` opens today's guide over it and keeps the scan (`PendingScan`). |
  | macOS quits and reopens TinySift for the access | The kept scan opens the sheet and runs there. In the first flow, step 4 follows it: the flow's place is kept as long as the pending scan (30 minutes). |
  | The scan finds nothing, fails or is stopped | The sheet says so as today, and the flow ends. |
  | The person closes the sheet during the scan | The flow waits; step 4 shows if they open the sheet's results in the same session. |
  | The scan finds groups, but none is ticked ahead | Step 4 shows. Step 5 points at the disabled Clean button only if something is ticked by then; else step 4 is the last and its button is `Done`. |
  | A folder's Smart Clean is open, or another action holds the scan | `boardScanSmartClean()`'s rules stand, its toast included; the sheet opens only when the scan can start or wait. |
  | A notification, the menu bar popover or a shortcut opens something else | The flow ends, and what was asked for opens. |
  | The window is resized, or the list is scrolled | The opening, ring and step card follow the control; a card with no room under it goes above, and never leaves the window. |
  | Reduce Motion | Card and steps change by a fade, with no slide. |
  | Increase Contrast, Liquid Glass | The dim, the ring and the text keep the contrast [DESIGN.md](../../DESIGN.md) asks for in both looks. |

- Keyboard and VoiceOver: Return presses the blue button, Esc ends the flow, Tab moves between the step's buttons and the control it points
  at. The card and each step take VoiceOver's focus as they appear and read their title, line and place (`2 of 4`; the welcome has no place); what is dimmed is hidden from it.

## Acceptance criteria

1. Logic checks: each way in listed above opens the sheet once and starts one scan through the fake engine; a scheduled scan and opening the
   sheet start none and open none; closing the sheet does not stop a scan.
2. Logic checks: with Full Disk Access unanswered, the press shows the question in the sheet and scans nothing; each answer does what the
   popover's does today, the scan after a relaunch included.
3. The popover's view, its state (`boardScanAsking`) and its scenes are gone in the commit that cuts Part A over.
4. Logic checks: with neither key stored the welcome shows once, then the tile, scan, choose, Clean in that order; with either stored nothing shows;
   `Skip`, Esc and a quit leave nothing to show at the next launch, except the kept scan's case.
5. Logic checks: an empty, failed or stopped scan ends the flow; `Show Tour` goes from the tile to choose when results are there.
6. Logic check: no step calls preview or execute on the fake engine, and no exit does.
7. Logic checks: with both switches off, the tile, the popover and the first launch are 0.17's.
8. Scene renders of the approved mock's six pictures and the tile's step, the smallest window included. Then screenshots of the real window, once the owner allows the launch.
9. By hand on a build with a new bundle identifier: the whole flow up to the confirmation, which is cancelled; with the pointer, with the keyboard only, and with VoiceOver.
10. Every font and colour is a token: `check-token-values.py` and `check-scene-text.py` find nothing new. `scripts/build-native-app.sh`
    builds. Native checks run in CI when the owner asks.

## Constraints

- Consent does not change: only the person's own Clean, then the confirmation, removes anything.
- The flow writes only its own keys.
- No figure from the person's Mac appears in the welcome's picture.
- No new package.

## Build order

1. Part A behind its switch: the question's body, then the ways in; amend D32 and D151. Its own pull request. Verify: AC1, AC2, AC7.
2. The flow's rules as pure logic: fresh install, steps, exits, the second switch. Verify: AC4 to AC7.
3. The overlay and the four steps, with `Show Tour`; amend D23 and D27. Verify: AC6 and the scenes.
4. The welcome card and its picture; amend D33 and D65. Verify: AC8 and AC9.
5. The [desktop guide](../user/desktop.md) and [DESIGN.md](../../DESIGN.md), each in the commit that builds its part. AC3 lands with Part A's cut-over.

Part B needs Part A: its steps point at the sheet.

## Status

- Next: the owner tries the first build (2026-12-24, asked for before 0.17.0 is out). Nothing merges before 0.17.0.
- Mock: approved by the owner on 2026-12-24; kept in the project's files, not in the repository.
- Open: whether each part is on for release. Until the owner says yes it ships behind its switch.
- Built, both switches: Part A, the welcome, the steps and `Show Tour`. Not yet: scenes, hiding the dimmed controls from VoiceOver and Tab, the amended
  widget-board rows, the desktop guide and DESIGN.md.
- Blockers: 0.17.0, for the merge only.
