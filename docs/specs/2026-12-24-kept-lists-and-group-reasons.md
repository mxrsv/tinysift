# Last results survive a relaunch, and Review says what each group is

Started: 2026-12-24 · Owner: maintainer · Repo: `mxrsv/tinysift`

## Goal

A tile's figure always opens onto the list behind it, also after TinySift was quit. And a person knows what a Smart Clean group is, and what
follows from cleaning it, before pressing Clean.

- Demand evidence: the owner asked what still makes the app hard to use (2026-12-24). Both came out of a code read at `c4ef37c`; no outside
  report is linked.
- Pre-build test: before and after pictures, approved by the owner on 2026-12-24. Nothing was tried in the running app.
- Post-ship check: the owner quits and reopens the app after a scan in each of the four tools and finds each list. A list that is missing or
  shows another scan's rows stops the feature for review.

## Today

| What happens | Where |
| --- | --- |
| After a relaunch the tiles of Large Files, Duplicates, Projects and Browsers keep their figure for 7 days, and only that figure is stored | [`SidebarFoundStore`](../../macos/Sources/Tiny/SidebarFound.swift), [`CleanLastScan.freshFor`](../../macos/Sources/Tiny/CleanLastScan.swift) |
| Their sheets then say `scanned 1 day ago` over the body of a tool never scanned | [`BoardProjectsSheet.age`](../../macos/Sources/Tiny/BoardProjectsSheet.swift), [`BoardProjectsSheetView.message`](../../macos/Sources/Tiny/BoardProjectsSheetView.swift) |
| Smart Clean keeps its groups' figures, with no ticks | [`BoardReview.kept`](../../macos/Sources/Tiny/BoardReviewModel.swift) |
| A Review row shows a name, a pill and a size. The catalogue's sentence for the group reaches the row model and is dropped on the way to the sheet | [`SmartCleanResultRow.line`](../../macos/Sources/Tiny/SmartCleanRefreshModel.swift), [`BoardReview.live`](../../macos/Sources/Tiny/BoardReviewModel.swift) |
| Sentences on what follows a clean exist, written for an earlier Review panel | [`CleanReviewPanelCopy`](../../macos/Sources/Tiny/CleanReviewPanelCopy.swift) |

## Scope

- Part A: the last list of Large Files, Duplicates, Projects and Browsers, kept on this Mac and shown read-only after a relaunch.
- Part B: the group's sentence on Smart Clean's Review rows, and one more on what follows for the groups that need a decision.

## Out of scope

- Cleaning, moving or ticking anything from a kept list.
- Smart Clean's own items after a relaunch: it keeps its groups, as today. Docker, Disk, Applications and Leftovers.
- What a scan finds, what is ticked ahead, the confirmation and every deletion route.
- Search, links from Disk, and one scan for everything: the audit's other proposals, not chosen yet.

## Decisions

| ID | Decision | Requirement | Check |
| --- | --- | --- | --- |
| D1 | Build both approved pictures (owner, 2026-12-24). | Everything under Behavior. | AC1 to AC10 |
| D2 | A kept list is for reading; cleaning needs a new scan (approved with the picture). | No tick, no `Move to Trash…`, no row action that changes a file. | AC2 |
| D3 | The old list stays in sight while the new scan runs (approved with the picture). | Dimmed rows, then the new ones. | AC3 |
| D4 | The list stays on this Mac and is deleted after 7 days (told to the owner with the picture, which they approved). | See Storage. | AC4, AC5 |
| D5 | Each group says what it is; a group that needs a decision also says what follows (approved with the picture). | See Part B. | AC7, AC8 |

D4 changes a standing line: `SidebarFoundStore` promises "never a path, category or item". That store stays so; the lists get a store of
their own. Clean's run reports already keep paths on this Mac
([`CleanRunReport`](../../macos/Sources/Tiny/CleanRunReport.swift)). D94 stands: opening a sheet starts no scan.

## Behavior

### Part A: kept lists

1. **Opening.** A sheet not scanned in this session, with a kept list, shows the list in its usual order: names, reasons and sizes in gray,
   and no ticks. The header keeps `scanned 1 day ago`; its `Scan Again` is blue. Show in Finder and Quick Look work.
2. **Scanning again.** The kept rows stay, dimmed, until the new list replaces them. A scan that is stopped or fails says so in the header
   and on the tile, as today, and leaves the kept list and its figure stored. Today `recordFound` drops the figure then; that changes.
3. **Gone since.** On opening, a row whose path no longer exists is left out. The check reads the path's own metadata off the main thread,
   and never follows a link. It runs only while Full Disk Access is on, so it can raise no folder permission question; without it every row
   stays, as does a row macOS refuses to read. When every row is gone the sheet says so and offers the scan.
4. **One truth.** The list and the tile's figure are kept and dropped together. A figure with no readable list falls back to today's body.
   A kept list draws no total of its own, so rows left out contradict nothing; the tile keeps its figure and its age.
   A Projects row's size is what the tile counts: its build folders and the worktrees under it that can be ticked, with their number in its
   line. So it can be larger than the row the live sheet draws, which counts build folders alone, and stand higher in the list.
   Large Files keeps the rows only another app can remove, as its sheet lists them, though no figure counts them; a scan that found only
   such rows keeps no list.
5. **Nothing found** keeps no list; the tile says so, as today.

### Storage

- One file a tool under `~/Library/Application Support/<bundle id>/last-lists/`, readable by the user alone and left out of backups.
- Written when a scan of the whole home folder finishes and after a move or an Undo changes its list. A folder's scan is not kept.
- It holds only what a row draws: name, path, reason, size and its mark, group, and the scan's time. No file contents, no preview image,
  no core ID. For Browsers: the browser, profile name and sizes, never a site, a cookie or a history entry.
- At most 500 rows a tool, largest first; past that the sheet says `Showing the 500 largest`.
- Deleted 7 days after its scan (a move, an Undo or a stopped rescan gives it no more), at launch or while the app runs, and by `Reset all settings`, whose question names it.
- A file that cannot be read, or has another version number, is deleted and counts as no list. Nothing is sent anywhere.

### Part B: group sentences

6. **The row.** Under the name, the catalogue's caption in small gray text. `14 MB in use by Slack` takes its place while an app holds part
   of the group, as `SmartCleanResultRow.line` already decides. A kept scan's row shows the caption too. A long caption may cut off.
7. **After cleaning.** An open group whose pill is `Review first`, `Your files`, `Large downloads` or `Can’t undo` starts with one line,
   `After cleaning:` and what follows. A group that rebuilds itself or downloads again has none. Recent Projects
   (`In use · not counted`, [spec](2026-12-24-smart-clean-build-output.md)) has the line too, unless no build gives back any of it: its
   folders say so. Project Output has none, since its pill says `Next build restores it` or `Hard to get back`; one that holds only Python
   environments reads `Review first` and has their sentence.
8. **True to the scan.** The line is the group's own sentence, the one the earlier Review panel had for the same card. Where a group's
   items differ, it follows what the scan found: Xcode names build files, simulator systems and
   archives only where there are some. The sentences for simulator systems, for deleted simulators, for the rest of Xcode and for Python
   environments are new, for the owner to read.

## Copy

| Place | Words |
| --- | --- |
| Kept list, footer | `From your last scan. Scan again to choose what to clean.` |
| Scanning over a kept list, footer | `Checking what changed since your last scan` |
| Test browsers | `After cleaning: Tests that need them stop working until you run the tool’s install command again.` |
| Gatekeeper History | `After cleaning: macOS asks once more before it opens a download you approved.` |
| Old toolchains, Xcode, projects in use, AI models | `CleanReviewPanelCopy`'s sentences for the same card |
| Projects in use that hold a Python environment | The sentence above, then `Python environments come back only when you create them again.`; that one alone where the group holds nothing else, in Project Output too |
| Shared App Caches | `After cleaning: The apps that share them make them again when needed.` |
| Deleted simulators, on Xcode's group | `After cleaning: Data inside a deleted simulator is gone.` |
| Your files | `After cleaning: They wait in the Trash until you empty it.` |
| Trash | `After cleaning: They’re gone for good.` |

## Agent's choices, open to the owner

| ID | Choice | Why |
| --- | --- | --- |
| A1 | At most 500 rows a tool | A figure to start from; measure the file and the opening time while building |
| A2 | Two switches, `keptLists` and `groupReasons`, off in a distribution build until the owner says yes (both are gone since 2026-12-28) | The parts are independent ([rule](../../AGENTS.md#native-macos-rules)) |
| A3 | Left out of backups | A list of a person's files should not outlive its 7 days in Time Machine |
| A4 | No setting to turn kept lists off | One more choice for little; Reset clears them |

## Build

Both parts in one pull request, each behind its own switch (the owner asked for the build on 2026-12-24, before 0.17.0).

1. Part B: the caption on the row, then the line in an open group.
2. Part A's store as pure logic: write, read, age, version, limit, delete.
3. Part A on Projects, then Large Files, Duplicates and Browsers.
4. With the build: the widget-board spec (D269) and DESIGN.md. With the cut-over that turns a part on for release: the
   [desktop guide](../user/desktop.md), which says what is kept and where, since it describes the released app.

[PR 276](https://github.com/mxrsv/tinysift/pull/276) added build output to Smart Clean: both its groups have a caption (6), and point 7 says
which has the line.
[PR 283](https://github.com/mxrsv/tinysift/pull/283) covers a held `Scan Again`; its waiting body is for a sheet with no list, so a kept list
takes its footer instead.

## Acceptance criteria

1. Logic test, each tool: a finished scan, then a new state over the same store, gives the same rows, order and total (Projects with worktrees: behavior 4).
2. Logic test: from a kept list no preview, move, clean or tick reaches the fake engine.
3. Logic test: the kept rows stand during a scan, the new ones after it; a stopped or failed scan follows point 2.
4. Logic test: a list 7 days old, damaged, or of another version is deleted and not shown; Reset deletes all four.
5. Logic test: the file holds only the fields under Storage, and is readable by its owner alone.
6. Logic test, in a temporary folder: a row whose path is gone is left out, a dangling link counts as existing, a refused path stays.
7. Logic test: every catalogue card gives its row a caption; an app in use replaces it.
8. Logic test: every card whose pill asks for a decision has its `After cleaning:` line and no other card does; Xcode with and without archives.
9. Until each part was on for release: with its switch off, the sheets were D30's and D94's.
10. Scenes for a kept list, a scan over it, Review's rows and an open group, the smallest window included; then the owner's eye on the
    running app.

## Status

- 2026-12-24: pictures approved, spec written.
- 2026-12-24: both parts written in a Linux container with no Swift compiler: not compiled, no native check run, no scene rendered, AC10's
  look at the running app open. Both switches are off for release.
- 2026-12-28: the owner chose to turn both parts on after 0.17.3, each in its own pull request once its open check is done. Part B's switch,
  `groupReasons`, is deleted: the sentences are in every build. AC10's look at the running app is still open.
- 2026-12-28: Part A's switch, `keptLists`, is deleted too. A kept Large Files row names the day its file changed (`changed 12/24/26`): core's
  `changed today` counts from the scan and was read as today's days later.
- 2026-12-25: compiled and its logic checks passed on GitHub at `bae8958`, before `main` with PR 276 came in. AC10 is still open. Known
  limit: a kept list drops a row only when the row's own path is gone. After a relaunch, a Projects row keeps its size though Smart Clean
  or a worktree move took part of it, and so does a Browsers row whose cache Smart Clean cleaned, until the next scan or the 7 days end.
