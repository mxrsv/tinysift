# A cache an open app holds shows its size and a way to take it

Started: 2026-12-25 · Owner: maintainer · Repos: `mxrsv/tinysift`

## Goal

A person who scans while an app is open sees, inside the group, which app holds a cache back, how much it is, and one button that gets
it. Today the group is only smaller, and nothing says so.

- Demand evidence: the owner asked for cleans that free more (2026-12-24). No outside report is linked.
- Pre-build test: a code read at `c4ef37c`, no run of the app.
- Post-ship check: over the owner's next five Smart Cleans with a browser open, each held cache is listed with its app, and a quit from
  the line ends with that cache ticked. One cache taken from an app that is open stops the feature for review.

## Today

| What happens | Where |
| --- | --- |
| These drop a running app's folder and record nothing, so the group looks complete | `offer` in [`browser_caches.rs`](../../crates/tiny-core/src/clean/providers/browser_caches.rs), [`user_caches.rs`](../../crates/tiny-core/src/clean/providers/user_caches.rs), [`chat_caches.rs`](../../crates/tiny-core/src/clean/providers/chat_caches.rs), [`streaming_caches.rs`](../../crates/tiny-core/src/clean/providers/streaming_caches.rs), [`dot_cache.rs`](../../crates/tiny-core/src/clean/providers/dot_cache.rs), [`test_browsers.rs`](../../crates/tiny-core/src/clean/providers/test_browsers.rs) |
| Two record the folder as refused, with no size and no app a caller can act on | [`electron_app_caches.rs`](../../crates/tiny-core/src/clean/providers/electron_app_caches.rs), [`dev_tool_caches.rs`](../../crates/tiny-core/src/clean/providers/dev_tool_caches.rs) |
| Only a category skipped whole (`AppRunning`) reaches the sheet, as one line above the groups with `Quit` and `Scan Again` | [`discover.rs`](../../crates/tiny-core/src/clean/discover.rs), [`BoardReviewSheet.heldLine`](../../macos/Sources/Tiny/BoardReviewSheet.swift) |
| That line offers no Quit for a command-line tool | [`SmartCleanHeldQuitRules`](../../macos/Sources/Tiny/SmartCleanHeldQuit.swift) |

## Scope

- Core reports held folders with their size and process, for the eight providers above.
- The line inside the group on the board's Smart Clean sheet, its Quit, the wait and the scan that follows.
- Stopping the sccache server, the one background tool this spec covers.

## Out of scope

- Cleaning any cache while its app runs, and force quitting.
- Browsers, Projects and the other pages, which keep their own lines.
- Other background tools. Each needs its own stop command and its own check that nothing is using it.
- Scheduled Clean: it never quits an app or stops a tool.

## Decisions

| ID | Decision | Requirement | Check |
| --- | --- | --- | --- |
| D1 | Build the approved picture, sccache included (owner, 2026-12-25), now rather than after 0.17 (owner, 2026-12-25, later the same day). | Everything under Behavior. | AC1 to AC9 |
| D2 | The held part is not in the total; Clean works without quitting (approved with the picture). | A held folder is never a candidate. | AC1, AC4 |
| D3 | Once the app is gone, its cache joins the total and is ticked (approved with the picture). | A scan of that group's categories, then the usual tick rule. | AC5 |
| D4 | No `Stop` while a build runs (approved with the picture). | The check under Stopping sccache. | AC7 |

## Behavior

1. **Line.** Under the group's row, one line per held app: `Google Chrome is open`, its size, `Quit…`. A group with nothing else to clean
   still shows, with its box disabled. A held app's lines are always visible, whether the group is open or closed.
2. **Header.** `2.8 GB more if you quit Chrome` at the right of the total; with several apps, `3.4 GB more if you quit 2 apps`. Nothing
   when nothing is held.
3. **Quit.** It asks through the app's one confirmation (`AppQuitControl`), as today. The app may show its own save dialog.
4. **Wait.** The line reads `Quitting Google Chrome…` with `Cancel`. The footer reads `Adding Browser Caches` and Clean is held, with a spinner
   before the words.
5. **Cancel.** It stops the wait and the scan, not a quit already sent. The line returns if the app is still open; if it is gone, the
   line offers `Scan` instead of `Quit…`. So does the line of an app that closed by itself or after the time limit: core says whether the
   process still runs.
6. **Gone.** Only the categories that app held part of are scanned again, in every group, so no other line about it goes stale. Other groups keep their results and ticks. The new items follow the tick
   rule of a first scan ([`CleanCatalog.tickedAhead`](../../macos/Sources/Tiny/CleanCatalog.swift)), whichever scan finds them. An item
   the person had unticked before the app held it comes back unticked.
7. **Still open** after the quit's time limit: the shared notice says so and the line returns.
8. **Reopened** before Clean: core checks the app again right before each item and leaves it, as today
   ([`checked_execute.rs`](../../crates/tiny-core/src/clean/checked_execute.rs)). The result says why it stayed.
9. **Nothing is cleaned by this flow.** The person still presses Clean and answers its confirmation.

## Stopping sccache

sccache keeps a server with no window. Its cache is skipped while any process of that name runs, which is during a build and until the
server has been idle for its limit, [10 minutes by default](https://github.com/mozilla/sccache).

- The line reads `sccache runs in the background` with `Stop…`. The confirmation is `Stop sccache?` ·
  `The next Rust build starts it again.`
- TinySift runs `sccache --stop-server` through the bounded runner. It never sends a signal and never runs through a shell.
- A build that loses its server [fails by default](https://github.com/mozilla/sccache), so `Stop…` shows only when no compiler or build
  tool runs (`BUILDERS` in [`background_tool.rs`](../../crates/tiny-core/src/clean/background_tool.rs)). Core repeats that check right before the command and refuses when a probe fails. In use, the line reads
  `sccache is in use by a build`, with no button.
- Each compile that goes through the server is a second process named `sccache`, so more than one counts as in use too, whatever the
  compiler is called.
- The command counts only if no sccache process is left afterwards. A server on another port or socket does not answer it: the line then
  stays, with `sccache is still running`.

## Agent's choices, open to the owner

| ID | Choice | Why |
| --- | --- | --- |
| A1 | The line replaces the one above the groups while the switch is on. | The same app would be named twice. |
| A2 | A new `DevFlag` case, `heldCaches`, covers the app's part. Core names the held folders in either case and measures them only when a scan asks (`measure_held`), as the app does while the switch is on. | Off in a distribution build until the owner says yes ([rule](../../AGENTS.md#native-macos-rules)). |
| A3 | A held size is a figure of that moment. The scan after the quit replaces it. | The app is still writing to the folder. |
| A5 | A folder a Kept rule covers, or that holds a kept path, gets no line. | Closing the app would free nothing. |
| A6 | With the switch off, the two providers that said `Linear is running` still do. | A release says no less than before. |
| A4 | A helper or tool with no app to quit and no stop command shows its line and size, with no button. | Saying nothing is today's problem. |

## Build

1. Core: `ScanContext::note_held(path, process)` beside `note_refused`, and `held` on `CategoryOutcome::Found`, sized in one place, on a
   thread beside the providers, so a large held cache does not hold up the categories after it. The eight providers call it where they skip. Refused stays for paths that must never be cleaned, so the two that use it for a running app move
   over. Held folders are sized like offered ones, so the scan's added time is measured before and after; `sift` and a build with the
   switch off do not size them.
2. FFI: `held` on `FfiCleanCategory`, with no candidate ID, so no consent can name it.
3. FFI: the sccache stop, under the session's write claim. Review level High, as is step 4's Quit.
4. App: the line, header, wait and scan, then scenes. The header's words need the summary (`smartCleanSummary`) on.
5. `sift clean` names held apps in its notes, and [clean.md](../user/clean.md) says so. The [desktop guide](../user/desktop.md) changes
   when `heldCaches` is turned on for release.

## Acceptance criteria

1. Core tests, one per provider: with its app running, the folder is in `held` with its process and size, and in no item.
2. Core test: a failed probe holds nothing back at discovery and still refuses at execution, as today.
3. Core test: a category with one app open and one closed offers the closed one's folders and holds the other's.
4. FFI test: a preview cannot include a held path, and the category's total leaves it out.
5. App logic test: after the app is gone, only that group's categories are scanned, its items are ticked by the usual rule and every other
   tick is unchanged.
6. App logic test: a declined, refused or timed-out quit, and Cancel, start no scan and leave the total as it was.
7. Core test: the stop command does not run while a compiler or `cargo` runs, or when a probe fails; a server still running is a failure.
8. Scheduled Clean calls neither Quit nor Stop: only the sheet's line starts `SmartCleanHeldFlow` (read in review, no test).
9. Scenes for the four states of the picture, a group with two held apps and `sccache is in use by a build`; then the owner's eye on the
   running app.

## Status

- 2026-12-25: picture approved, spec written. Core, FFI and the app built behind `heldCaches`, off for release; not in 0.17.
