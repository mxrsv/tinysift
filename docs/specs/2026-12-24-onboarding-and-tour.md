# Onboarding cards and a product tour on the first launch

Started: 2026-12-24 · Owner: maintainer · Repo: `tinysift`

## Goal

A person who opens TinySift for the first time learns in under a minute what the board is, that nothing is removed before they review
it, and where to start. Three picture cards introduce the app, then a three-step tour points at the real board and ends on the first
scan. Every step can be skipped, and the tour can be shown again.

- Demand evidence: the owner asked for a product tour and for onboarding (2026-12-24). No outside user has asked.
- Pre-build test: done on 2026-12-24 with pictures. The owner compared five kinds of onboarding, picked the picture cards, then approved
  the mocks of the cards and of the tour with the dark overlay.
- Post-ship check: the owner opens a build under a new bundle identifier, as a new person would, and reaches the first scan without help.
  The app has no analytics, so no completion rate is measured.

## Scope

- Three cards over the board on the first launch of a fresh install.
- A three-step tour over the real board: Disk, the `…` menu, Smart Clean.
- `Show Tour` in the `…` menu.
- One `DevFlag` for both.

## Out of scope

- Asking for Full Disk Access or Finder Automation. The first scan and Settings › Permissions already ask, and their screens do not change.
- Choosing a look, a sign-in, an email field, or any setting inside the cards.
- A "What's New" screen after an update.
- A tour of the sheets, Settings or the menu bar popover.
- A third-party package, and TipKit: Apple's [TipKit page](https://developer.apple.com/documentation/tipkit) says not to use tips to guide people through an app.

## Decisions

| ID | Owner's decision (confirmed, in English) | Requirement | Acceptance check |
| --- | --- | --- | --- |
| D1 | Onboarding is picture cards, one after another (kind B of the five shown). | Three cards, each a picture, a title and one line, with page dots, `Skip` and `Continue`. | AC1, AC6 |
| D2 | The product tour stays, after the cards. | The last card's button is `Show Me Around` and starts the tour. | AC1 |
| D3 | The tour has a dark overlay around the thing it points at (chosen over no overlay). | Everything but the pointed control is dimmed; the control keeps its colours and wears the blue ring. | AC2, AC6 |

These change four decisions of [widget-board](2026-12-13-widget-board.md), whose rows are amended in the commit that builds each part:
D33 and D65 (no welcome step; the look picker stays gone), D27 (a popover never dims the board; the tour is the one exception) and D23
(the `…` menu gains a fourth item).

## Copy

Drawn in the mocks the owner approved.

| Place | Title | Line | Buttons |
| --- | --- | --- | --- |
| Card 1, the board | Welcome to TinySift | See what fills your Mac, all on one board. | Skip, Continue |
| Card 2, the Smart Clean tile with a result | Clean without surprises | You review everything before it’s removed. | Skip, Continue |
| Card 3, the menu bar popover | Always in your menu bar | Close the window. TinySift stays one click away. | Skip, Show Me Around |
| Tour 1, the Disk tile | Start with your disk | Click any tile to see what’s inside. | Skip, Next |
| Tour 2, the `…` button | Make it yours | Hide or move tiles with Edit Board. | Skip, Next |
| Tour 3, the Smart Clean tile | Free up space | Start with a scan. It only reads. | Done, Scan this Mac |

Card 2's line is true while the Auto schedule cannot clean. If [`ScheduledCleanSwitch`](../../macos/Sources/Tiny/ScheduledCleanSwitch.swift)
goes on for release, that cut-over checks this line again.

## Inferred, not decided

| Line | Source |
| --- | --- |
| A fresh install is a launch whose defaults hold neither [`PermissionState.introKey`](../../macos/Sources/Tiny/PermissionState.swift) nor a stored look, read where [`FirstRunLook`](../../macos/Sources/Tiny/FirstRunLook.swift) reads them, before this launch writes any key. Today's app writes the first one at every launch that finds it missing. Step 1 checks that the released 0.16 does too; if not, it adds a key 0.16 always writes. A reinstall that kept its settings does not show the cards. | Code read; 0.16 not checked |
| The cards show once. They count as seen when they first appear, not when they are finished, so quitting halfway does not bring them back (Apple's onboarding guidance: do not present a skipped tutorial again). | Agent's choice |
| `Skip` on a card or a step ends everything, the tour included. Esc does the same. A click on the dim does nothing, so a stray click does not lose the tour. | Agent's choice |
| The pointed control does not act during the tour, and neither does the rest of the board; only the step's own buttons do. | Agent's choice |
| Cards and tour draw inside the window, not as system popovers: a system popover closes by itself on an outside click and sits outside the dim. The tour finds its controls by anchor, as scenes place a popover (`BoardPopoverAnchor`, [`BoardView`](../../macos/Sources/Tiny/BoardView.swift)). | Agent's choice |
| The pictures are drawn by the app's own views over fixed sample figures, not image files, so they never show an old design. Hidden from VoiceOver, which reads the title and the line. | Agent's choice |
| `Show Tour` starts the tour alone, without the cards. It is off while a sheet or Edit Board is open. | Agent's choice |
| When Smart Clean already has a result, is scanning or is cleaning, tour step 3 has one button, `Done`. | Agent's choice |
| Built after 0.17.0, whose scope is frozen (R6 of [release-0.17](2026-12-20-release-0.17.md)). | R6 |

## Behavior and error cases

- Entry: the first time the window appears on a fresh install. A login launch that shows no window keeps the cards for the first time it
  does. Snapshot, smoke and other noninteractive runs never show them.
- Exit: `Skip`, Esc, `Done`, or `Scan this Mac`, which closes the tour and starts the board's own scan (`boardScanSmartClean()`). That scan
  asks its Full Disk Access question under the tile as it does today.
- States:

  | State | Behavior |
  | --- | --- |
  | The Disk tile is hidden in Edit Board (`Show Tour` later) | Step 1 is left out and the dots count two. Smart Clean cannot be hidden (widget-board D58), and the `…` button is always there. |
  | The board is scrolled, or the window is resized | The step scrolls its control into view; the opening, ring and step card follow the control. |
  | The step card does not fit under its control | It goes above; it never leaves the window. |
  | A notification, the menu bar popover or a shortcut opens a sheet or another page | The cards or the tour end, and what was asked for opens. |
  | macOS quits TinySift during the cards or the tour | They do not return; `Show Tour` is there. |
  | Reduce Motion | Cards and steps change by a fade, with no slide and no moving opening. |
  | Increase Contrast, Liquid Glass | The dim, the ring and the text keep the contrast [DESIGN.md](../../DESIGN.md) asks for in both looks. |

- Keyboard and VoiceOver: Return presses the blue button, Esc skips, Tab moves between the two buttons only. Each card and step takes
  VoiceOver's focus as it appears and reads its title, line and `1 of 3`; the board behind is hidden from it.

## Acceptance criteria

1. Logic checks: with neither key stored the cards show once, then the tour; with either stored nothing shows; `Skip`, Esc and a quit at
   any card or step leave nothing to show at the next launch; a launch with no window keeps them for the first window.
2. Logic checks: the steps are Disk, `…`, Smart Clean; without Disk they are two; step 3 offers `Scan this Mac` only when a scan can start
   from an unscanned state; opening a sheet ends the tour.
3. Logic check: `Scan this Mac` calls the board's scan once through the fake engine, and with Full Disk Access unanswered the question shows instead of a scan.
4. Logic checks: with the switch off, no cards, no `Show Tour`, and the board opens as in 0.17.
5. Every font and colour is a token; `check-token-values.py` and the snapshot text check find nothing new.
6. Scene renders: each card, each step, step 3 with a result, and the smallest window. Then screenshots of the real window, once the owner allows the launch.
7. By hand on a build with a new bundle identifier: the whole path with the pointer, again with the keyboard only, and again with VoiceOver.
8. `scripts/build-native-app.sh` builds. Native checks run in CI when the owner asks.

## Constraints

- The cards and the tour write only their own "seen" key; they start nothing but the scan the person presses.
- No tour text or picture holds a figure from the person's Mac, except the real board behind the tour.
- No new package.

## Build order

1. The rules as pure logic: fresh install, steps, exits, the `DevFlag`. Verify: AC1, AC2 and AC4's logic checks.
2. The tour's overlay and step card on the board, with `Show Tour`; amend D23 and D27. Verify: AC2, AC3 and the scenes.
3. The three cards and their pictures, then the hand-over to the tour; amend D33 and D65. Verify: AC1, AC6 and AC7.
4. The [desktop guide](../user/desktop.md) and [DESIGN.md](../../DESIGN.md), each in the commit that builds its part.

## Status

- Next: Build order step 1, after 0.17.0 is out.
- Mocks: approved by the owner on 2026-12-24; kept in the project's files, not in the repository.
- Open: whether it is on for release. Until the owner says yes it ships behind the switch.
- Checks run: none, no code yet.
- Blockers: 0.17.0.
