# Onboarding cards, and one place to scan

Started: 2026-12-24 · Owner: maintainer · Repo: `tinysift`

## Goal

A person who opens TinySift for the first time learns how to clean from five cards: the welcome, a demo of the scan, a demo of choosing and
cleaning, anonymous usage, and Full Disk Access. Then the board is theirs. Smart Clean's scan also moves into its sheet: before, the first scan ran in the tile, the Full Disk Access
question hung from the tile as a popover, and the next scan started in the sheet.

- Demand evidence: the owner asked for onboarding and a product tour, then for a tour that mainly teaches how to clean, then noticed that
  Smart Clean scans from two places (all 2026-12-24). No outside user has asked.
- Pre-build test: done on 2026-12-24 with pictures. The owner compared five kinds of onboarding and three rounds of mocks, and approved the last one.
  After trying that build (a welcome, then a tour with an overlay on the board) the same day, the owner asked for everything in the
  onboarding as demo cards, and approved a mock of the four.
- Post-ship check: the owner opens a build under a new bundle identifier, as a new person would, and finds the Clean button without
  help. No completion rate is measured: the [usage signals](2026-12-26-usage-sharing.md) do not count cards.

## Scope

- Part A: every scan of Smart Clean a person starts opens its sheet, which holds the Full Disk Access question, the progress and the results.
- Part B: five onboarding cards over the dimmed board, and `Show Welcome` in the `…` menu.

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
| D2 | Onboarding holds everything; no tour runs on the board (2026-12-24, after trying one; replaces the tour with an overlay and its steps at the tile and the sheet). | Four cards: welcome, scan, choose and clean, access. Amended 2026-12-26: a card that asks for anonymous usage stands before access ([usage-sharing](2026-12-26-usage-sharing.md)), so there are five. | AC4 |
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

The question in the sheet: Full Disk Access; Without it, macOS asks about places such as Desktop, Documents and Downloads one by one, and some folders are left out. (reworded 2026-12-28, widget-board D332); Scan Without It, Allow Full Disk Access.

## Inferred, not decided

| Line | Source |
| --- | --- |
| The sheet already has a body for never scanned and one for scanning (`BoardReview.Body`, [`BoardReviewModel`](../../macos/Sources/Tiny/BoardReviewModel.swift)); Part A adds the question's body and changes who opens the sheet. | Code read |
| "A scan a person starts" is the tile, ⌘R on the board, the menu bar's and Search's scan, a failed tile's `Scan Again`, and the relaunch after `Allow Full Disk Access`. A scheduled scan opens nothing. | Agent's choice |
| Opening the sheet any other way still scans nothing (D94). | D94 |
| Closing the sheet during a scan does not stop it; the tile shows the progress, as today. | D94 |
| A fresh install is a launch whose defaults hold neither [`PermissionState.introKey`](../../macos/Sources/Tiny/PermissionState.swift) nor a stored look, read before this launch writes any key. Today's app writes the first one at every launch that finds it missing. 0.16.4 wrote it once its own permission step was answered, or access was there; only a person who quit 0.16 before answering, and has no stored look, sees the cards after an update. | Code read, 0.16.4 included |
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
   four; `Skip`, `Not Now`, Esc and a quit leave nothing to show at the next launch, except the relaunch from the last card.
5. Logic checks: a sheet opened from elsewhere ends the flow; access granted on its card ends it.
6. Logic check: no card scans, previews or executes on the fake engine, and no exit does.
7. (Dropped at the cut-over: it checked the build with both switches off.)
8. Scene renders of the approved mock's four cards and of the sheet's question and scan, the smallest window included. Then screenshots of the real window, once the owner allows the launch.
9. By hand on a build with a new bundle identifier: the five cards, `Open System Settings` and `Not Now`, then a scan; with the pointer, with the keyboard only, and with VoiceOver.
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

## Part C: the first clean in the welcome

Started: 2027-01-02. The owner asked what would serve a newcomer better at the first launch, tried a clickable prototype that day, and said to
build it. One card takes the place of the five: it welcomes, scans, shows what it found, cleans and says what was freed, in place. Goal: a
newcomer cleans for the first time within a minute, with no guide and no fear.

Behind `FirstCleanSwitch` ([`FirstClean.swift`](../../macos/Sources/Tiny/FirstClean.swift), Develop menu "First Clean in the Welcome"), off in a
release until the owner says it is on. Until then the five cards above are the release's. The yes deletes them, their demos and their scenes.

| ID | Owner's decision (confirmed, in English) | Requirement |
| --- | --- | --- |
| C1 | One card is the welcome; no cards before or after it. | `See what you can clean`, `Nothing is deleted until you confirm.`, `Scan This Mac`, `Skip`. It shows by itself once, on a fresh install, and from `Show Welcome`. |
| C2 | Scan first, ask for access after. | Without Full Disk Access the first scan leaves out what macOS would ask about folder by folder (Downloads, Desktop, Documents) and what it keeps from the app. Nothing asks before it. |
| C3 | One figure and one button. | The result leads with what is ticked, lists those groups, each opening on its items, and offers `Clean 9.8 GB…`. Ticking stays in the Smart Clean sheet. |
| C4 | Full Disk Access is an offer, for those who want to find more. | A quiet line on the result, `Find More`, opens the three steps. Access given there scans everything, in the card. |
| C5 | After the clean, one invitation. | The last page shows what was freed, the disk before and after, and the low space offer. Nothing else is asked. |
| C6 | Anonymous usage leaves the welcome. | The card does not ask. Settings keeps the switch. Cost, told to the owner: first scans and first cleans are then no longer counted for most newcomers. Where to ask later is open. |

Agent's choices:

- The categories left out are named in `FirstClean.asksAboutFolders` and `needsAccess`. All that looks for projects is among them, because
  the walk reads `~/Documents`: build output, the versions projects pin (`nvm`, `rustup`) and the packages they share (`pnpm`). Chat and
  streaming caches are left out too (`readsOtherApps`): they read other apps' containers, which macOS also asks about.
- Access that comes later than the card's scan starts the whole one in the card (`firstCleanOwesScan`), but never under a Clean confirmation.
- The low space notice taken up on the last page works without access: `Ask me` then scans only what the first look did
  (`startLowSpaceScan`). `Clean for me` still waits for a whole scan.
- A first look is not Smart Clean's whole scan: it writes no Last scan, and the next Smart Clean scan asks about Full Disk Access as a first scan
  does (`CleanState.firstLook`, `boardScanAsks`). The tile and the sheet show its results meanwhile.
- Clean goes through the app's one confirmation, unchanged, which names its own facts.
- "your apps make it again" stands only when all that is ticked does, by the confirmation's own rule (`CleanState.rebuildsItself`).
- The run ends on the card, with no Result sheet and no flight over the board; `Show Details` opens that sheet when something stayed or waits in
  the Trash. The tiles light up as the card closes.
- A scan that failed, a Clean that cannot start and a clean that threw say so in the place of the line under the title.
- macOS may quit and reopen TinySift for the access: within 30 minutes the card goes on, scanning with access, on the access page without.
- Esc is Skip, Not Now, Back, or Stop while it scans. It never stops a clean.

Checks: [`FirstCleanTests`](../../macos/Tests/TinyTests/FirstCleanTests.swift); scenes `first-clean-*`. By hand before the switch goes on, on a build
with a new bundle identifier and no access: no question from macOS during the first scan, and the relaunch after access.

## Status

- On for release since 2026-12-27, on the owner's yes that day: both parts, with the anonymous usage card. The switches, the popover under
  the tile and its scene are gone.
- Mock: approved by the owner on 2026-12-24; kept in the project's files, not in the repository.
- Open: AC9 by hand on a real build.
- Part C: built on 2027-01-02, off in a release. Open: the owner sees it in the app; the checks by hand above; the yes.
