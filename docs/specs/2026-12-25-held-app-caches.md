# A cache an open app holds shows its size and a way to take it

Started: 2026-12-25 · Owner: maintainer · Repos: `mxrsv/tinysift`

## Goal

A person who scans while an app is open sees how much open apps hold back, and is asked about them once, when they press Clean: which app,
how much, and one button that gets it. Clean itself never needs an app closed. Before this the group was only smaller, and nothing said so.

- Demand evidence: the owner asked for cleans that free more (2026-12-24). No outside report is linked.
- Pre-build test: a code read at `c4ef37c`, no run of the app.
- Post-ship check: over the owner's next five Smart Cleans with a browser open, each held cache is listed with its app, and a quit from
  the line ends with that cache ticked. One cache taken from an app that is open stops the feature for review.

## Today

| What happens | Where |
| --- | --- |
| These drop a running app's folder and record nothing, so the group looks complete | `offer` in [`browser_caches.rs`](../../crates/tiny-core/src/clean/providers/browser_caches.rs), [`user_caches.rs`](../../crates/tiny-core/src/clean/providers/user_caches.rs), [`chat_caches.rs`](../../crates/tiny-core/src/clean/providers/chat_caches.rs), [`streaming_caches.rs`](../../crates/tiny-core/src/clean/providers/streaming_caches.rs), [`dot_cache.rs`](../../crates/tiny-core/src/clean/providers/dot_cache.rs), [`test_browsers.rs`](../../crates/tiny-core/src/clean/providers/test_browsers.rs) |
| Two record the folder as refused, with no size and no app a caller can act on | [`electron_app_caches.rs`](../../crates/tiny-core/src/clean/providers/electron_app_caches.rs), [`dev_tool_caches.rs`](../../crates/tiny-core/src/clean/providers/dev_tool_caches.rs) |
| Only a category skipped whole (`AppRunning`) reaches the sheet, as one line above the groups with `Quit` and `Scan Again` | [`discover.rs`](../../crates/tiny-core/src/clean/discover.rs), `BoardReviewSheet.heldLine` (gone since D6) |
| That line offers no Quit for a command-line tool | [`SmartCleanHeldQuitRules`](../../macos/Sources/Tiny/SmartCleanHeldQuit.swift) |

## Scope

- Core reports held folders with their size and process, for the eight providers above.
- The line for open apps in Clean's confirmation, the apps behind its Show, their Quit, the wait and the scan that
  follows.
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
| D5 | Ask once, when Clean is pressed, instead of a line in every group (owner, 2026-12-26, on a second picture). The lines read as warnings that Clean needs the apps closed. | Behaviors 1 to 6. | AC1, AC5, AC10 |
| D6 | Clean without asking anyone to close an app: people are using them. The list says nothing of open apps, the confirmation has one line, and Quit is behind its Show (owner, 2026-12-26, on a third picture). Replaces D5's header figure and rows. | Behaviors 1 to 6. | AC1, AC5, AC10 |
| D4 | No `Stop` while a build runs (approved with the picture). | The check under Stopping sccache. | AC7 |

## Behavior

1. **List.** No group has a line about an open app. A group an app holds whole is not listed, and is never said to hold nothing.
2. **Header.** Nothing about open apps: the total is what Clean takes now.
3. **Confirmation.** Smart Clean's own, `Clean 6.7 GB?`, has one quiet line for what it leaves alone, `6 open apps skipped · 1.3 GB`, with
   `Show`. Clean runs at once and leaves them alone. Show lists each app with its groups, its size and, where TinySift can close it, `Quit…`; past six the list scrolls, its last row cut.
   Emptying the Trash alone says nothing of open apps. The box that deletes files for good stands above the line and keeps it; closing an
   app from Show confirms nothing, ticked or not. A box the person unticked comes back unticked, whatever Settings says; one ticked by hand
   starts from Settings again, since a tick holds for one confirmation.
   The line and the rows count only categories a scan ticks: Offline Site Data is no reason to quit a browser, since quitting would add
   nothing. Apps whose names differ only in case (`Claude` and the `claude` it runs) share one row with both sizes; its Quit asks the app
   alone, and what the other still holds after that comes back as its own row. When a scan ticks nothing of what it found that confirmation cannot
   open, so the same line and Show stand under the list. An empty list that skipped something no line gives a size for (a build tool, Mail) reads
   `Nothing to clean in what TinySift could scan`.
4. **Quit.** It drops this confirmation and its preview, then asks through the app's one confirmation (`AppQuitControl`), as today. The app
   may show its own save dialog. Meanwhile the footer reads `Adding Browser Caches` with a spinner and `Cancel`, and Clean is held.
5. **Cancel.** It stops the wait and the scan, not a quit already sent, and Clean asks nothing by itself. An app that is gone since the scan
   offers `Scan` instead of `Quit…`: core says whether the process still runs.
6. **Gone.** Only the categories that app held part of are scanned again. Other groups keep their results and ticks. The new items follow
   the tick rule of a first scan ([`CleanCatalog.tickedAhead`](../../macos/Sources/Tiny/CleanCatalog.swift)), whichever scan finds them. An
   item the person had unticked before the app held it comes back unticked. The confirmation then comes back on a fresh preview, with
   `Added 2.1 GB from Google Chrome`, the new figure and the apps still open. It comes back unchanged after a declined quit, and with the
   reason after a failed one; not when the sheet was closed, the scan was stopped or another question stands.
7. **Still open** after the quit's time limit: the shared notice says so and the confirmation comes back saying it too.
8. **Reopened** before Clean: core checks the app again right before each item and leaves it, as today
   ([`checked_execute.rs`](../../crates/tiny-core/src/clean/checked_execute.rs)). The result says why it stayed.
9. **Nothing is cleaned by this flow.** The person still presses Clean and answers its confirmation.

## Stopping sccache

sccache keeps a server with no window. Its cache is skipped while any process of that name runs, which is during a build and until the
server has been idle for its limit, [10 minutes by default](https://github.com/mozilla/sccache).

- Its row reads `Runs in the background` with `Stop…`. The confirmation is `Stop sccache?` ·
  `The next Rust build starts it again.`
- TinySift runs `sccache --stop-server` through the bounded runner. It never sends a signal and never runs through a shell.
- A build that loses its server [fails by default](https://github.com/mozilla/sccache), so `Stop…` shows only when no compiler or build
  tool runs (`BUILDERS` in [`background_tool.rs`](../../crates/tiny-core/src/clean/background_tool.rs)). Core repeats that check right before the command and refuses when a probe fails. In use, its
  row reads `In use by a build` with no button.
- Each compile that goes through the server is a second process named `sccache`, so more than one counts as in use too, whatever the
  compiler is called.
- The command counts only if no sccache process is left afterwards. A server on another port or socket does not answer it: the row then
  stays, with `sccache is still running`.

## Agent's choices, open to the owner

| ID | Choice | Why |
| --- | --- | --- |
| A1 | The confirmation replaces the line above the groups. | The same app would be named twice. |
| A7 | VS Code's category, skipped whole while it runs, names its folders so a scan that measures can size them (`folders_while_open`). Other categories skipped whole have a row without a size. | The owner's picture shows its size. The rest are Xcode's and build tools', where a size means a long read beside a running build. |
| A8 | A group whose only find is something an app holds and no scan ticks is not mentioned. | Its place is the list, once the app is closed. |
| A2 | Core names the held folders in every scan and measures them only when a scan asks (`measure_held`), as the app's Smart Clean does. The `DevFlag` case `heldCaches` that covered the app's part is gone since 2026-12-27. | The owner turned it on for release. |
| A3 | A held size is a figure of that moment. The scan after the quit replaces it. | The app is still writing to the folder. |
| A5 | A folder a Kept rule covers, or that holds a kept path, is not counted. | Closing the app would free nothing. |
| A9 | TinySift's own cache is not mentioned or counted, and `Show` never offers to quit TinySift. | It runs in every scan. |
| A10 | An app counts as open when macOS's own list of running apps or the last process sample has it. Its Quit reads it again at the press, and scans at once when it has closed since. | The sample can be older than the app: a browser that was open was missing from the line, with everything it held. |
| A4 | A helper or tool TinySift cannot close is counted, sized and listed like the others, with no button (until 2026-12-28 it was left out). | The line's figure must not read as less than Clean skips; with an app of no size in it, it says `at least`. |

## Build

1. Core: `ScanContext::note_held(path, process)` beside `note_refused`, and `held` on `CategoryOutcome::Found`, sized in one place, on a
   thread beside the providers, so a large held cache does not hold up the categories after it. The eight providers call it where they skip. Refused stays for paths that must never be cleaned, so the two that use it for a running app move
   over. Held folders are sized like offered ones, so the scan's added time is measured before and after; `sift` does not size them.
2. FFI: `held` on `FfiCleanCategory`, with no candidate ID, so no consent can name it.
3. FFI: the sccache stop, under the session's write claim. Review level High, as is step 4's Quit.
4. App: the line, wait and scan, then scenes.
5. `sift clean` names held apps in its notes, and [clean.md](../user/clean.md) says so. The [desktop guide](../user/desktop.md) says
   what the confirmation does.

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
9. Scenes for the list, the confirmation before and after a quit and with many apps, before and after Show, the wait, and the list when nothing else was found; then the owner's eye on the
   running app.
10. App logic test: the confirmation names each app once with its groups, behind Show until it was pressed, and joins one name; it comes back after a quit and its scan, and not after a Cancel or
    a closed sheet; nothing is cleaned by either.

## Status

- 2026-12-25: picture approved, spec written. Core, FFI and the app built behind `heldCaches`, off for release; not in 0.17.
- 2026-12-26: the owner found the line in every group noise and chose, on a picture, to be asked once at Clean (D5). Built on that; still
  behind `heldCaches`, off for release. The same day the owner chose the quieter form, one line with Show (D6).
- 2026-12-27: while `foundMore` is on, the list has one line for open apps and their caches are in the found total
  ([spec](2026-12-27-found-more-unticked.md), D4). D2 and D6 stand as written with it off.
- 2026-12-27: on for release (owner). `DevFlag.heldCaches`, its switch, the line over the list with its Quit, and the held group's line in the
  warning row are deleted. Not yet looked at in the running app.
