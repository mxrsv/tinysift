# A warning drops a toast from the menu bar item that opens its own reading

Started: 2026-12-16 · Owner: maintainer · Repos: `tinysift-core` → `~/Documents/Development/Personal/tinysift/tinysift-core`

## Goal

When one of the app's alerts starts (`AlertKind` in [`Alerts.swift`](../../macos/Sources/Tiny/Alerts.swift)), a small dark toast drops
from the TinySift menu bar item once, says what happened with its figure, and a click anywhere on it opens the place that reading
lives: the disk's sheet for a full disk, CPU for a busy or hot Mac, Memory for memory pressure, the agent's limit, Smart Clean's
Review for a scan that found space. The menu bar item itself never grows to say it (spec
[menubar-board](2026-12-14-menubar-board.md) M28).

## Scope

- One toast for every `AlertKind`: its look, its words, when it shows and hides, where its click goes.
- The alerts' macOS notifications open the same place as the toast (today `diskFull` opens Smart Clean).
- One Settings › Alerts switch that turns every toast off.
- A way for the board's CPU and Memory popovers to open from outside the board (today only a click on their tile opens them): an
  `AppState` value the SYSTEM strip binds to, as `boardScanAsking` is for Full Disk Access. The menu bar popover's CPU and Memory
  tiles take it too: with the board on they bounce to the board with "isn't on the board yet" today (`AppStateBoard.swift:106`).
- A thermal state line on the board's CPU popover and on the CPU page (T11), so a hot Mac's click lands where its state shows.
- Reading limits and thermal state, and evaluating episodes, while toasts are on even when no alert notifies (T3 needs it).
- Removing the menu bar item's drive icon (`MenuBarItemState.showsDiskMark`), as [menubar-board](2026-12-14-menubar-board.md) M28
  decided: the toast replaces it, so a full disk never shows both.

## Out of scope

- When an alert starts and ends (its level, hold time and episode rules in
  [`AlertEpisodes.swift`](../../macos/Sources/Tiny/AlertEpisodes.swift)): unchanged, except that an episode is kept across a relaunch
  (T6).
- The menu bar item's drawing, except the drive icon's removal above: [menubar-board](2026-12-14-menubar-board.md) M25 to M28.
- Changing `limitRunOut`'s severity anywhere in the app (T10 keeps it).
- The notifications' own words (a limit's reset written without its weekday, `Alerts.swift:136`) and the bug that the disk's byte figures use binary units beside the window's decimal ones
  (`AlertCopy` with `ResourceFormat.bytes`): reported separately.

## Decisions

| ID | Owner's decision (confirmed, in English) | Requirement | Acceptance check |
| --- | --- | --- | --- |
| T1 | "nếu ổ đầy cần tự động thêm một toast thông báo nữa" (2026-12-16), then "tuỳ cái nào thì show cái đó? ví dụ CPU cao thì vào CPU, RAM cao thì vào RAM, disk cao thì vào storage chứ": every alert shows a toast, and its click opens that reading. | A toast for each `AlertKind`; the targets in T2. | AC2, AC3 |
| T2 | The agent's mapping, shown to the owner with T1 and not changed (taken by recommendation): disk → the Startup disk sheet (release: Storage); CPU maxed and Mac is hot → the board's CPU popover under its tile (release: the CPU page); memory pressure → the Memory popover (release: Memory); an agent limit low or running out → Agents at its limits (T16 sets the board-on target); a scheduled scan that found space → Smart Clean's Review sheet (release: Smart Clean). The notification of each alert opens the same place. | `AlertKind.page` and the toast's click share one target per kind. | AC3 |
| T3 | "A" (2026-12-16): toasts are on for every kind from the first launch, whatever each alert's `Notify` choice; that choice keeps ruling only the macOS notification. One switch in Settings › Alerts turns every toast off. | A new setting, on by default; a kind whose notification is off still toasts. | AC2, AC5 |
| T4 | "tại sao không bỏ luôn nút Clean, user bấm vào toast là hiển thị luôn phần cần Review" (2026-12-16): the toast has no button or action word; the whole toast is the control. | No action text; the toast's surface takes the click and shows the hand cursor. | AC3, AC4 |
| T5 | Taken by recommendation (menubar-board M29, M30; the owner did not answer them): the toast is dark on either menu bar, on `Board.popover`, its arrow in the same fill; one line of figure; it hides after 6 s, pausing while the pointer is on it; a crossing while the menu bar popover is open counts as told and shows nothing; it shares the close notice's slot, the warning winning. | As written. | AC4, AC6 |
| T6 | Taken by recommendation (menubar-board M29 D3): an alert's episode survives a relaunch or a login, so a Mac that stays full, hot or busy is told once. | Episodes are kept across launches. | AC2 |
| T7 | Taken by recommendation (the third render's review, V1 and V2; the owner did not answer them): VoiceOver reads the toast in full (its title, its figure line, then the place it opens); a crossing while the status button is not on screen (a full-screen app, a hidden menu bar) is not yet told, and the toast shows when the button is back, once. | As written. | AC2, AC4 |
| T8 | Restored by T16 (2026-12-16). "theo đề xuất" (2026-12-16) on the fourth review's D1: with the board on, an agent limit's toast (low or running out) opens the menu bar popover, whose Agents row shows the limit; with the board off it opens Agents at its limits. Its notification does the same. | No agent toast ends in D68's "isn't on the board yet". | AC3 |
| T9 | "theo đề xuất" on D2: the hot Mac's toast follows the app's own thermal severity (`ActiveWarnings.severity(of:)`: Serious is the warning tone, Critical the critical tone), and its figure line is `Thermal state Serious` (or `Critical`) with the word in the tone. | Two tones for a hot Mac; one figure line, as every toast. | AC1, AC2 |
| T10 | "theo đề xuất" (2026-12-16) on the fifth review's B1: a limit that runs out before its reset is orange in its toast, as it is on the popover's Agents mark and Overview's count (`ActiveWarnings.swift:54`; the item itself colours a limit by its percent left only); only a limit at 0% left is red. | Every toast but the disk's (T15) takes its tone from the alert's `ActiveWarning` severity, never a table of its own. | AC1, AC2 |
| T11 | "theo đề xuất" on S1: the hot Mac's toast keeps opening CPU (T2), and the board's CPU popover and the CPU page gain a thermal state line, in its severity's tone when not normal. | The place a hot Mac's click opens shows the thermal state. | AC3, AC4 |
| T12 | Superseded by T14 (2026-12-16). "theo đề xuất" on S2: with the board on, the run-out toast keeps opening the menu bar popover (T8), and the popover's Agents row shows the forecast run-out time (`~Sun 18:00`) for a window that runs out before its reset. | The place a run-out's click opens shows its time. | AC3, AC4 |
| T13 | "theo đề xuất" on S7: an alert that steps up to critical within its episode (thermal Serious to Critical, a limit from low to 0%) toasts once more, in red; it never toasts again for the same step. | At most two toasts per episode: its start, and its first critical. | AC2 |
| T14 | Superseded by T16 the same day: the board window draws no page (`ProcessesView.swift:55`), so there is no Agents to open. "theo đề xuất" (2026-12-16) on the sixth review's B1, superseding T8 and T12's board-on target: with the board on, an agent limit's toast opens Agents at its limits, an exception to D68's bounce, because the menu bar popover shows no Claude limit until widget-board D48's switch exists (`BoardStrips.swift:362`). Revisit when the board replaces the window's pages. | Agents opens at its limits with the board on, for the toast and the notification; every other non-board page still bounces. | AC3 |
| T15 | "theo đề xuất" on S2: the full-disk toast is orange, as the board's "Startup disk almost full" chip (`BoardView.swift:483`) and the owner's "orange, never red" for the popover's Disk card (2026-12-05). | The disk toast takes the warning tone whatever `Severity.disk` says; T10's rule covers the other kinds. | AC1, AC2 |
| T16 | "theo đề xuất" (2026-12-16), after the agent found T14 unbuildable: with the board on, an agent limit's toast and notification open the menu bar popover (T8). Codex's limit shows there; Claude's shows nowhere on the board until widget-board D48's switch exists, a gap of development and canary builds only, since a release keeps the sidebar window and opens Agents at its limits. The toast itself carries the percent, the reset and the run-out time. | Board on: the popover opens; board off: Agents at its limits. No page bounces. | AC3 |
| T17 | "theo đề xuất" on the release question: the toasts ship behind a switch on in development and canary builds only (`#if TINY_SNAPSHOTS \|\| TINY_UNRELEASED`), until the owner has seen real toasts in canary; the cut-over is its own PR that deletes the switch and the drive icon it keeps. With the switch off the app behaves as before: no toast, no Settings row, the item's drive icon (M27) and today's notification targets. | `MenuBarToastSwitch`, off in release and in logic checks unless set. | AC2, AC5 |

## Inferred, not decided

| Line | Source |
| --- | --- |
| Each toast's figure line is its notification's body (`AlertCopy.body`) less what the title already says, its figure in the tone, with the window's own units (decimal for the disk, as Storage; memory as the Memory page writes it); the disk keeps the tile's `16.6 GB free of 494.4 GB` (menubar-board M30). | Agent: one sentence per alert across the toast and the notification, except the parts this spec changes in the toast only (a limit's reset with its weekday; a window's name in lower case mid-sentence, `weekly`). |
| The toast's icon is the reading's own: the disk `internaldrive`, CPU `cpu`, a hot Mac `thermometer.medium`, memory `memorychip`, the agent's own logo, a scan Smart Clean's broom (`BroomGlyph`; owner, 2026-12-17: `paintbrush.pointed` only stood in for it, and the toast drew it until then). | Agent, from M27's rule that a reading wears its page's icon. |
| The tone is the alert's severity, through `Severity.lookInk` (`Theme.Look.critical`, `Theme.Look.warning`): red for maxed CPU, critical memory and a limit at 0%; orange for a full disk (T15), orange for a low limit and a limit that runs out (T10); a hot Mac per T9. The agent's logo is tinted with the tone, never its brand colour. A scan that found space is not a warning: its figure is Smart Clean's cleanable green, as the tile's total, and its icon is `Board.label`, because green marks only the total (DESIGN.md). | Agent, from `Severity`, `ActiveWarnings` and the fourth review. |
| Figure lines: CPU `97% of all cores` (the title says the five minutes); a limit's reset through `OverviewLimit.clock`, so a weekly window names its day; the scan's figure as Smart Clean's tile writes it (`CleanFigure.amount`, its `+` when the scan is a lower bound). | Agent, from the fourth review. |
| Type and icon tokens: the title `.scaled(.body)` semibold, the figure line `.scaled(.caption)` with its figure in `Theme.number`, the icon `.icon(.medium)`; the build draws about 10% smaller than the render's 13/12/14 px, by `TypeScale`'s factor. | Agent, from the fifth review. |
| A low limit fires at the user's `Alert at` level (1 to 50% left), above the 10% where an `ActiveWarning` starts: with no active warning yet it toasts in the warning tone. | Agent, from the sixth review S1. |
| On the menu bar item an agent's logo stays in the bar's ink at any severity; only its figure and corner dot take the tone (`MenuBarItemImage.swift:178`). The toast, larger, tints the logo with its tone. The item's doc comment is corrected to say so. | Agent, from the sixth review S4 and the shipped code. |
| A limit's queue subject includes its account when two accounts share a tool, so both toast. | Agent, from the sixth review N3. |
| A long tool or account name is the only part of a toast that may cut (`.mayCutOff()`); its figures and times never do. On a light menu bar the toast stays dark (T5); the item's own tones follow `Theme.MenuBarItem`. | Agent, from the sixth review N4. |
| The thermal line on CPU (T11) shows only while the Mac is Serious or Critical, the moments a hot Mac's toast leads there; a normal Mac adds nothing to the page. | Agent, while building. |
| VoiceOver reads `~` as "about", `+` as "at least" (as `CleanSizeMark.spoken`), and skips `·`. | Agent, from the fifth review. |
| DESIGN.md records the toast as an exception to "a warning is always the line triangle": a toast wears its reading's own icon, as the menu bar item's dot is recorded. | Agent, from the fifth review. |

## Behavior and error cases

- Two alerts start within a few seconds: the toasts queue in the one slot, each shown for its 6 s; the newest for the same subject
  (`AlertNotice.id`: a kind, or a kind's tool and window) replaces an earlier one still waiting, so two tools' limits both show.
- Toasts on and every alert's Notify off: the limits are still read, thermal state still watched and episodes still evaluated. The
  toast and the notification share one episode: both are told at its start, so a Notify turned on mid-episode waits for the next
  one; a step up to critical only toasts (built 2026-12-16, simpler than two told flags).
- The screen is locked or the display asleep (a scheduled scan overnight): the toast is not yet told and shows once the user is back.
- The window is closed: the click opens it at the target, as a notification click does (`openAlert`).
- T2's release column and AC3's "board off" are history: the board is the whole window in every build.
- An unmeasured figure: an alert never starts on a missing reading (`AlertEpisodes.observe`), so the toast always has its figure.
- Reduce Motion: the toast appears and goes without animation, as the close notice does.

## Acceptance criteria

1. A Stitch render of the toast for every kind, reviewed by `mock-review` and `kyant-ui-rules` from a fresh agent, and picked by
   the owner.
2. Logic tests: each kind toasts once per episode (crosses, stays, relaunch, drops under, crosses again), and once more on its first
   step up to critical (T13); a kind whose notification is off still toasts, with its readings still taken; two tools' limits both
   toast; each toast's tone is its `ActiveWarning` severity; the Alerts switch off stops every toast; a crossing while the popover is open or the button is off screen.
3. Logic tests: the toast's click and the notification's click reach the same target for every kind, with the board on and off.
4. A scene of every kind beside the render (`menu-bar-toasts`, one scene drawing the seven), and a screenshot of a real toast; one click on it with another app in front opens the target.
5. Settings › Alerts shows the toasts switch, its scene renders, and the user guide names it.
6. `python3 scripts/check-deletion-calls.py`, `cargo fmt --all --check`, `cargo test --workspace --all-targets --locked`,
   `cargo clippy --workspace --all-targets --locked -- -D warnings`, `scripts/test-native.sh` and
   `node scripts/export-site-metadata.mjs --check` pass.

## Constraints

- Fonts name `TypeScale` steps; colours name tokens; the toast never takes key focus or activates the app on its own.
- Nothing scans, cleans or quits from a toast: it only opens a place.

## Status

- Done: 2026-12-16, spec written from the owner's answers. The disk toast was designed first under menubar-board M28 to M30 (three
  Stitch rounds on "TinySift — Menu Bar — Disk Full Toast — 2", each reviewed by a fresh agent); T1 to T4 widen it to every alert.
- 2026-12-16: prompt 17 rendered six kinds; a fresh agent's review found `limitRunOut` missing, the agent toast with no board-on target and copy and tone fixes; the owner settled T8 and T9 as recommended.
- 2026-12-16: prompt 18 rendered all seven kinds; a fresh agent's review found the run-out red where the app is orange (blocking),
  the hot Mac and run-out targets not showing their figure, the queue dropping a second tool, toasts that could never fire with Notify
  off, and strips that drew a calm item; the owner settled T10 to T13 as recommended.
- 2026-12-16: prompts 19 and 20 redrew the strips with the item's real values and fixed the layout; the sixth review found the
  popover shows no Claude limit (blocking), the disk's tone split across surfaces and four spec gaps; the owner settled T14 and T15
  as recommended, which accepts the render (AC1) with the disk toast in orange and the item's agent logo left in the bar's ink.
  Render-only faults: panel 6's second line drawn smaller and past the rim; panel 7's icon reads as a pencil.
- 2026-12-17: T16's gap is closed in development and canary builds: Claude's limit tile shows in the popover with master D128's switch.
- 2026-12-16: the agent found T14 unbuildable before building; the owner took T16 (board-on agent target back to the popover) and T17 (behind a switch) as recommended.
- 2026-12-16: built on `feat/disk-full-toast`, rebased on main after #160, so `MenuBarToastSwitch` is the Develop menu's
  `Menu Bar Toasts` flag (`DevFlags`). The canary showed the disk toast on this Mac (97% full) once the item had settled: just after
  launch the item's window is 0 pt tall and AppKit refuses a popover from it, so a refused toast is tried again each second. A fresh
  code review found a run-out kept across a window's reset (fixed: run-outs stay with their own store), a click dropping the toasts
  still waiting (fixed), and smaller gaps (lock with a toast up, one retry loop, the scan episode with the toasts off, the popover
  from a limit just after launch; fixed). Left: a `boardPopoverAsked` set while the board is not drawn opens the popover when it
  next is (low).
- 2026-12-17: #170's toasts drew in the corner of a popover 26 pt too wide and too tall, with grey strips above and to the right
  (owner's screenshot): the popover took its size from content that already held the arrow's room. Fixed on
  `fix/toast-popover-size`: `MenuBarToastPopover` sizes it before it shows, and `MenuBarToastPopoverTests` shows it and compares the
  two sizes. Measured on the canary's disk toast: 251 x 105 before, 226 x 79 after, each with a screenshot of the real toast (the
  2026-12-16 reading that the agent's terminal cannot capture the screen was wrong).
- 2026-12-28: on for release (the owner's choice, after 0.17.3): `MenuBarToastSwitch` (T17), the item's drive icon (M28) and the
  sidebar window's targets are deleted.
- Remaining: one click on a toast with another app in front (AC4).
- Checkout / branch / PR: `tinysift-core`; built in #170 (merged 2026-12-16), the sizing fix on `fix/toast-popover-size`.
- Checks run: see the PR.
- Blockers: Stitch generation fails from the agent's tools on this project; the owner renders the prompts in the web app.

/goal Every alert drops one toast that opens its own reading, with the checks in AC1 to AC6 passing.
