# A feature that must wait says for what, and leads on

Started: 2026-12-24 · Owner: maintainer · Repos: `mxrsv/tinysift`

## Goal

When one feature holds up another, the person sees which job runs and how far it is, can go to it, and can leave their scan to start by
itself. A feature the job does not touch is not held up at all.

- Demand evidence: the owner met a dimmed Scan over `Wait for Homebrew to finish.` on Duplicates and Browsers and could not tell what
  ran or where (2026-12-24). No outside report is linked.
- Pre-build test: a code read at `c4ef37c`, no run.
- Post-ship check: over the owner's next five Homebrew updates, no scan is refused with a job the board does not show, and every scan
  left with `Scan When Done` starts. One queued scan that never starts stops the feature for review.

## Today

| What happens | Where |
| --- | --- |
| The Applications sheet can close while updates run, and the Applications tile keeps its app count, so nothing on the board shows the run | [`BoardApplicationsSheet.close`](../../macos/Sources/Tiny/BoardApplicationsSheet.swift), [`BoardApps`](../../macos/Sources/Tiny/BoardStrips.swift) |
| A held scan is a dimmed button over one sentence: no progress, no way to the job, nothing once it ends | [`RunningScan.waitFor`](../../macos/Sources/Tiny/RunningScans.swift) |
| Smart Clean says only `Another operation is running` | [`CleanState.scanBlockedReason`](../../macos/Sources/Tiny/CleanState.swift) |
| A Homebrew preview or run is a write, so it refuses every scan. One cask may run 30 minutes, and Stop does not interrupt one that is installing | [`session.rs`](../../crates/tiny-ffi/src/session.rs), [`run.rs`](../../crates/tiny-core/src/cask/run.rs) |
| Closing a Homebrew review while its preview is built frees the scan buttons at once, but core holds the gate until `brew` answers, so a scan pressed then can be refused as busy | [`CaskState.close`](../../macos/Sources/Tiny/CaskState.swift) |

## Scope

- One waiting body, one held footer and one queued scan, shared by every board sheet that scans.
- The Applications tile while Homebrew updates, and the tile of a queued scan.
- Core's gate: a Homebrew claim that runs beside the scans it cannot disturb.
- The early release in the last row of Today.

## Out of scope

- A `brew` the person runs in Terminal: TinySift does not see it.
- Queueing a Clean, a move to the Trash, an uninstall or an update. Only scans queue.
- Deleting beside any running scan or write.
- `sift`, which has no session gate.

## Decisions

| ID | Decision | Requirement | Check |
| --- | --- | --- | --- |
| D1 | Do all of both approved pictures, after 0.17 (owner, 2026-12-24). | Everything under Behavior. | AC1 to AC8 |
| D2 | A feature Homebrew does not touch scans while it runs (approved with the pictures). | The table under Who waits. | AC1, AC2 |
| D3 | A held scan can be left to start by itself (approved with the pictures). | `Scan When Done` queues it. | AC4, AC5 |
| D4 | The app never deletes on the person's behalf after a wait (approved with the pictures). | A held Clean or move is never queued. | AC6 |

These replace D152's sentence under a held first Scan, and DESIGN.md's `Wait for <it> to finish.` line, for the places below. D152 stands
elsewhere: a held control still says why on the sheet.

## Who waits

| Running | Scans that still start | Scans that wait |
| --- | --- | --- |
| Homebrew preview, install or update | Large Files, Duplicates, Projects, Browsers, Docker | Smart Clean, Disk and folder sizes, the app list, Leftovers, Homebrew's own lists |
| Any other write (Clean, a move, an uninstall, a Kept rule) | None | All, as today |

- Every write still waits for Homebrew and for every scan, as today. Starting Homebrew waits only for the scans in the last column.
- Smart Clean waits because it sizes Homebrew's download cache and runs `brew cleanup --dry-run`
  ([`homebrew.rs`](../../crates/tiny-core/src/clean/providers/homebrew.rs)). Disk, the app list and Leftovers read the apps being replaced.
- Large Files reads the installed apps only to recognise an installer
  ([`installers.rs`](../../crates/tiny-core/src/clean/large_files/installers.rs)). An app missing for the moment of its swap leaves its
  installer unrecognised in that scan; nothing is offered that would not be otherwise. If an install fails after the scan saw its new
  app, the row says `Slack is installed in Applications` until the next scan, as a scan just before a removal already does. Nothing there
  is ticked by itself, and a move goes to the Trash after a confirmation.
- Browsers scans while a browser is updated: its scan reads the browsers' profiles and data, which the update leaves alone
  ([`browsers`](../../crates/tiny-core/src/browsers)). Docker's scan would answer that Docker is not installed while the app that brings
  the `docker` command is being replaced, so it waits while one of those casks is in the review or the run
  ([`CaskState.touchesDocker`](../../macos/Sources/Tiny/WaitingStates.swift)). This rule is the app's; core admits the scan.
- Login Items' list reads the apps too, so core refuses it beside Homebrew, as before.

## Behavior

1. **Waiting body.** A sheet with no list whose scan is held shows the job as its title, one reason, a card with the job's step, count and
   bar, then `Show <job>` and a blue `Scan When Done`. No dimmed Scan. A bar shows only where the code knows a total.
2. **Queued.** Pressing it changes the body to `Your scan is next` with `Cancel Scan`. Closing the sheet keeps the scan queued. It starts
   once nothing it waits for runs, whether the job finished, failed or was stopped. Several features can be queued; they start together.
3. **Queue rules.** Full Disk Access is asked before queueing, never after, in Smart Clean's
   sheet ([onboarding](2026-12-24-onboarding-and-tour.md)). A queued scan opens no sheet when it starts. A queued scan waits behind an open confirmation on its own
   sheet. Starting that scan by hand uses up the queued one, and so does a Clean, a move or an Undo of the same feature, whose result a
   new scan would take away. A start the feature refuses drops it, and the sheet offers its Scan again. The queue lives in memory: quitting drops it, and nothing starts at launch.
4. **Show.** It follows to the sheet that owns the job, with the crumb back (widget-board D154). Stop is there, as today.
5. **A list on screen.** Rows and ticks stay usable. The footer's words are the job and its count, with `Show <job>` beside the held
   blue button. `Scan Again` queues in the same way, and the header's caption says `scan is next`. A list kept from before a relaunch does the same.
6. **A scan holds up a Clean.** The same footer names the scan. It offers Stop in place, since a scan only reads. Homebrew's background
   index refresh has no Stop, so its footer has none.
7. **Board.** While Homebrew updates, the Applications tile shows `3 of 11`, `Updating Slack…` and a white bar. A queued feature's tile says
   `Scan is next` over `after app updates`, or its short form on a 1x tile.
8. **Early close.** `CaskState` counts the gate as held until the engine's preview call returns, even after the review closes.

## Copy

| Place | Words |
| --- | --- |
| Body, Homebrew | `Apps are updating` · `Sizes are only right once they’re done.` · `Updating Slack`, `3 of 11` · `Show Updates` |
| Body, Homebrew preview | `Checking app updates`, no bar |
| Body, Clean | `Smart Clean is cleaning` · `Files are changing right now.` · `Show Smart Clean` |
| Queued | `Your scan is next` · `It starts by itself. You can close this.` · `Cancel Scan` |
| Footer | `Updating Slack · 3 of 11` · `Show Updates`; `Measuring Disk · 1.3M files` · `Stop Measuring` |

The other writes take the Clean row's form with their own name. A write that ends in moments and has no sheet (a Kept rule, Login Items)
shows its name and `Scan When Done`, without `Show`. Also:

- One app updating has no count and no bar. An install reads `An app is installing` · `Installing Slack` · `Show Applications`.
- A preview's button is `Show Applications`. Once its review is closed the title is `Homebrew is finishing a check`, with no `Show`.
- A scan in a Clean's way reads `Scanning Large Files · 41,203 files` with `Stop Scan`. Docker's scan and the list reads have no Stop.
- Leftovers scans when its list opens, so its body says `Your scan is next` · `It starts by itself.` with no button for the queue.

## Agent's choices, open to the owner

| ID | Choice | Why |
| --- | --- | --- |
| A1 | Large Files and Projects also scan beside Homebrew; the first proposal in the chat named only Duplicates, Browsers and Docker. | Neither reads what Homebrew writes, apart from the installer check above and the command links and launch jobs Projects follows to leave out a folder something installed needs (since 2026-12-26). Its Clean reads those again before it removes anything, and waits for Homebrew. |
| A2 | The switch is a new `DevFlag` case, `waitingStates`, for the app's part (deleted 2026-12-28, when the owner turned it on). The gate change is compiled in and unused while the switch is off. Behavior 8 has no switch: it corrects when a scan is refused in every build. Nor does Projects' `Move Worktrees`, which waits for a write elsewhere instead of asking first and being refused. | Off in a distribution build until the owner says yes ([rule](../../AGENTS.md#native-macos-rules)). |
| A3 | A queued scan that has started shows no toast; its tile and sheet show the scan. | One less thing to read. |

## Build

1. Core gate: a Homebrew bit beside `WRITE` in `session.rs`. `begin_scan` admits only the slots in the first column while it is held;
   the Homebrew claim refuses `WRITE`, itself and the other slots. Every other `begin()` still refuses on any bit. Review level High.
2. App: one `RunningJob` (name, step, count, level, sheet, whether it stops) in place of the strings of `runningWrite` and
   `runningScan`; each feature's hold asks it for its own scan. The shared action guard (`ActionState.isRunning`) no longer holds the
   scans that may run beside Homebrew.
3. The waiting body, footer and queue, then the tiles. A held Smart Clean opens its Review sheet, which shows the waiting body, so this
   does not need scanning in the sheet ([PR 279](https://github.com/mxrsv/tinysift/pull/279), Part A); whichever merges second joins them.
4. DESIGN.md, the widget-board spec's D152 line and the user guide, in the same pull requests.

## Acceptance criteria

1. Core test: with the Homebrew claim held, the six slots of the five features in the first column start (Browsers has two) and every other slot is `Busy`; the reverse order too.
2. Core test: with the Homebrew claim held, or any scan beside it, every other write is `Busy`; a second Homebrew claim is `Busy`.
3. App logic test: each hold names its job, count and sheet; Smart Clean never says `Another operation is running`.
4. App logic test: a queued scan starts once after the job finishes, fails or is stopped, and never after Cancel or a relaunch.
5. App logic test: a queued scan does not start while a confirmation on its sheet is open.
6. App logic test: no Clean, move, uninstall or update starts from the queue.
7. App logic test: a review closed while its preview is built holds the scans that wait until the engine answers.
8. Scenes for the waiting body, the queued body, both footers and the two tiles; then the owner's eye on the running app.

## Status

- 2026-12-24: pictures approved, spec written. No code. Build starts after 0.17.0 is released.
- 2026-12-25: 0.17.0 released and the code written, on `main`'s own sheets: it does not need #279. The Swift has not been compiled and no
  native check has run; both wait for a CI run. No real window has been looked at.
- 2026-12-28: the owner chose to turn it on after 0.17.3; the switch is deleted. A kept list whose files are all gone no longer says
  `Scan again` while its scan is queued or running. AC8's look at the running app is still open.
