# Onboarding cards, and one place to scan

Started: 2026-12-24 · Owner: maintainer · Repo: `tinysift`

## Goal

A person who opens TinySift for the first time learns how to clean from four cards: the welcome, a demo of the scan, a demo of choosing and
cleaning, and Full Disk Access. Then the board is theirs. Smart Clean's scan also moves into its sheet: today the first scan runs in the tile, the Full Disk Access
question hangs from the tile as a popover, and the next scan starts in the sheet.

- Demand evidence: the owner asked for onboarding and a product tour, then for a tour that mainly teaches how to clean, then noticed that
  Smart Clean scans from two places (all 2026-12-24). No outside user has asked.
- Pre-build test: done on 2026-12-24 with pictures. The owner compared five kinds of onboarding and three rounds of mocks, and approved the last one.
  After trying that build (a welcome, then a tour with an overlay on the board) the same day, the owner asked for everything in the
  onboarding as demo cards, and approved a mock of the four.
- Post-ship check: the owner opens a build under a new bundle identifier, as a new person would, and finds the Clean button without
  help. The app has no analytics, so no completion rate is measured.

## Scope

- Part A: every scan of Smart Clean a person starts opens its sheet, which holds the Full Disk Access question, the progress and the results.
- Part B: four onboarding cards over the dimmed board, and `Show Welcome` in the `…` menu.
- A `DevFlag` for each part.

## Out of scope

- What the Full Disk Access guide says and draws, Finder Automation, and Settings › Permissions.
- What a scan finds, what is ticked ahead, the confirmation, and every deletion route.
- The scans of Large Files, Duplicates, Projects, Docker and Browsers: they already run in their sheets (D94).
- A folder's Smart Clean, which already runs in the sheet (D103).
- A "What's New" screen, a tour drawn over the board, and any setting inside the cards but anonymous usage ([usage-sharing](2026-12-26-usage-sharing.md)).
- A third-party package, and TipKit: Apple's [TipKit page](https://developer.apple.com/documentation/tipkit) says not to use tips to guide people through an app.

## Decisions

| ID | Owner's decision (confirmed, in English) | Requirement | Acceptance check |
| --- | --- | --- | --- |
| D1 | Smart Clean scans in one place, its sheet. | Pressing `Scan this Mac` on the tile opens the sheet and starts there; the question, the progress and the results show in it. No popover hangs from the tile for a scan. | AC1, AC2 |
| D2 | Onboarding holds everything; no tour runs on the board (2026-12-24, after trying one; replaces the tour with an overlay and its steps at the tile and the sheet). | Four cards: welcome, scan, choose and clean, access. Amended 2026-12-26: a card that asks for anonymous usage stands before access, behind its own switch ([usage-sharing](2026-12-26-usage-sharing.md)). | AC4 |
| D3 | Every card has a picture (kind B of the five shown), and the demos show how to clean. | The welcome shows the board; the scan card plays Smart Clean's tile from scanning to found; the clean card plays a pointer unticking a group, then resting on Clean; the access card shows the three steps. | AC8 |
| D4 | The dots count the cards, no more (a row of dots on a single card confused the owner). | One dot a card shown. | AC4 |
| D6 | The welcome says that nothing is deleted without the person's yes. | `Nothing is deleted until you confirm.` stands on the card. | AC8 |
| D8 | Onboarding asks for Full Disk Access, with a button that opens System Settings and `Not Now`. | The last card, left out where macOS already granted access. After `Not Now` the first scan still asks. | AC2, AC4 |

D5 and D7 (the overlay's hole and where the tour starts) went with the tour.

These change decisions of [widget-board](2026-12-13-widget-board.md), whose rows are amended in the commit that builds each part:
D32 (the question under the tile) and D151 (the failed tile's Scan Again scans on the board) by D1; D33 and D65 (no welcome step, which D33 also says of Full Disk Access; the look
picker stays gone) by D2 and D8; D27 (the board is not dimmed) by D2; D23 (the `…` menu) by `Show Welcome`. D34 stands for the bar in both places.
D265 stands: on a scanning tile only the round Stop takes a click. (2026-12-26: with `smartCleanScanList` on, widget-board's D280 replaces
this and the first scan's body: the rest of the tile opens the sheet, which lists every group.)

## Copy

Drawn in the mock the owner approved. The words on the sheet itself are today's, except the question's shorter line.

| Card | Title | Lines | Buttons |
| --- | --- | --- | --- |
| 1 | Welcome to TinySift | See what fills your Mac, and clear it safely. Nothing is deleted until you confirm. | Skip, Next |
| 2 | Scan first | Smart Clean finds what you can clear. It only reads. Nothing is removed. | Skip, Next |
| 3 | Choose, then clean | Uncheck anything you want to keep. TinySift asks once more before it starts. | Skip, Next (Done when it is the last) |
| 4 | Full Disk Access | The guide's three steps in the picture; under them: Without it, some folders are left out of the scan. | Not Now, Open System Settings; Quit & Reopen TinySift once Settings was opened |

The question in the sheet: Full Disk Access; Without it, some folders are left out. Scanning only reads.; Scan Without It, Allow Full Disk Access.

## Inferred, not decided

| Line | Source |
| --- | --- |
| The sheet already has a body for never scanned and one for scanning (`BoardReview.Body`, [`BoardReviewModel`](../../macos/Sources/Tiny/BoardReviewModel.swift)); Part A adds the question's body and changes who opens the sheet. | Code read |
| "A scan a person starts" is the tile, ⌘R on the board, the menu bar's and Search's scan, a failed tile's `Scan Again`, and the relaunch after `Allow Full Disk Access`. A scheduled scan opens nothing. | Agent's choice |
| Opening the sheet any other way still scans nothing (D94). | D94 |
| Closing the sheet during a scan does not stop it; the tile shows the progress, as today. | D94 |
| A fresh install is a launch whose defaults hold neither [`PermissionState.introKey`](../../macos/Sources/Tiny/PermissionState.swift) nor a stored look, read where [`FirstRunLook`](../../macos/Sources/Tiny/FirstRunLook.swift) reads them, before this launch writes any key. Today's app writes the first one at every launch that finds it missing. 0.16.4 wrote it once its own permission step was answered, or access was there; only a person who quit 0.16 before answering, and has no stored look, sees the cards after an update. | Code read, 0.16.4 included |
| Access that comes while its card stands ends the flow. Reopened by macOS within 30 minutes of `Open System Settings`, still without access, the flow goes on at that card; with access, on the board. | Agent's choice |
| The welcome shows once and counts as seen when it appears, so quitting halfway does not bring it back. | Agent's choice, from Apple's onboarding guidance |
| `Skip`, `Not Now` and Esc end the whole flow. A click on the dim does nothing, so a stray click does not lose the cards. | Agent's choice |
| Each demo plays once, over fixed figures that agree across the cards, and rests on its last picture. Under Reduce Motion only that picture shows. | Agent's choice |
| The pictures are drawn by the app's own views over fixed sample figures, so they never show an old design. VoiceOver skips it. | Agent's choice |
| `Show Welcome` starts at the first card. It is off while a sheet is open. | Agent's choice |
| D6's promise holds on every page: Smart Clean, Large Files, Duplicates, Projects, Docker, Browsers, Applications and Leftovers each confirm first. `Scheduled Clean`, off for release, moves caches to the Trash with no dialog once chosen in Settings: read the line again before that switch goes on. | Code read |
| Built after 0.17.0, whose scope is frozen (R6 of [release-0.17](2026-12-20-release-0.17.md)). | R6 |

## Behavior and error cases

- Entry: the first time the window appears on a fresh install. A login launch that shows no window keeps the cards for the first time it
  does. Snapshot, smoke and other noninteractive runs never show it.
- Exit: `Skip`, `Not Now`, Esc, `Done`, or access granted on its card. None of them scans, ticks or cleans.
- States:

  | State | Behavior |
  | --- | --- |
  | The question stands when `Scan this Mac` is pressed | The sheet's body becomes the question. `Scan Without It` scans in the sheet. `Allow Full Disk Access` opens today's guide over it and keeps the scan (`PendingScan`). |
  | macOS quits and reopens TinySift for the access | The kept scan opens the sheet and runs there. |
  | A folder's Smart Clean is open, or another action holds the scan | `boardScanSmartClean()`'s rules stand, its toast included; the sheet opens only when the scan can start or wait. |
  | A notification, the menu bar popover or a shortcut opens something else | The flow ends, and what was asked for opens. |
  | Something a card needs fails: Settings does not open, a new copy does not start | The card says so in the place of its line, in the guide's own words. |
  | Reduce Motion | Cards change by a fade; the demos stand still. |
  | Increase Contrast, Liquid Glass | The dim, the card and the text keep the contrast [DESIGN.md](../../DESIGN.md) asks for in both looks. |

- Keyboard and VoiceOver: Return presses the blue button, Esc ends the flow, Tab moves between the card's buttons. Each card takes
  VoiceOver's focus as it appears and reads its title, lines and place (`2 of 4`). The board behind is disabled and hidden from both.

## Acceptance criteria

1. Logic checks: each way in listed above opens the sheet once and starts one scan through the fake engine; a scheduled scan and opening the
   sheet start none and open none; closing the sheet does not stop a scan.
2. Logic checks: with Full Disk Access unanswered, the press shows the question in the sheet and scans nothing; each answer does what the
   popover's does today, the scan after a relaunch included.
3. The popover's view, its state (`boardScanAsking`) and its scenes are gone in the commit that cuts Part A over.
4. Logic checks: with neither key stored the cards show once, in order; with either stored nothing shows; with access granted there are
   three; `Skip`, `Not Now`, Esc and a quit leave nothing to show at the next launch, except the relaunch from the last card.
5. Logic checks: a sheet opened from elsewhere ends the flow; access granted on its card ends it.
6. Logic check: no card scans, previews or executes on the fake engine, and no exit does.
7. Logic checks: with both switches off, the tile, the popover and the first launch are 0.17's.
8. Scene renders of the approved mock's four cards and of the sheet's question and scan, the smallest window included. Then screenshots of the real window, once the owner allows the launch.
9. By hand on a build with a new bundle identifier: the four cards, `Open System Settings` and `Not Now`, then a scan; with the pointer, with the keyboard only, and with VoiceOver.
10. Every font and colour is a token: `check-token-values.py` and `check-scene-text.py` find nothing new. `scripts/build-native-app.sh`
    builds. Native checks run in CI when the owner asks.

## Constraints

- Consent does not change: only the person's own Clean, then the confirmation, removes anything.
- The flow writes only its own keys.
- No figure from the person's Mac appears in the cards' pictures.
- No new package.

## Build order

1. Part A behind its switch: the question's body, then the ways in; amend D32 and D151. Its own pull request. Verify: AC1, AC2, AC7.
2. The flow's rules as pure logic: fresh install, cards, exits, the second switch. Verify: AC4 to AC7.
3. The cards and their pictures, with `Show Welcome`; amend D23, D27, D33 and D65. Verify: AC8 and AC9.
4. [DESIGN.md](../../DESIGN.md) with the build; the [desktop guide](../user/desktop.md) and AC3 land with each part's cut-over.

The parts are independent: the cards point at no control.

## Status

- Next: the owner tries the build with the four cards, asked for on 2026-12-24 before 0.17.0; 0.17.0 went out on 2026-12-25.
- Mock: approved by the owner on 2026-12-24; kept in the project's files, not in the repository.
- Open: whether each part is on for release. Until the owner says yes it ships behind its switch.
- Built, both switches: Part A, the four cards, `Show Welcome`, their scenes, DESIGN.md and the amended widget-board rows. The
  [desktop guide](../user/desktop.md) describes the released app, so it changes in the commit that turns a part on for release.
- Blockers: none.
