# Native cleanup boundary

> For maintainers. Using the app? See [Desktop](../user/desktop.md).

The canonical [Rust/FFI cleanup contract](clean.md)
owns provider eligibility, explicit review consent, preview expiry/single-use, persistent
protection and per-path revalidation. Keep those guarantees in Rust when adding native UI.

The app's [CleanState](../../macos/Sources/Tiny/CleanState.swift) owns selection and presentation.
It must claim the shared [ActionState](../../macos/Sources/Tiny/ProcessActions.swift) and write
an in-flight marker before requesting a mutation. The FFI session gate supplements that guard;
it does not replace the Swift guard across app Quit and cleanup.

**A full disk.** A full APFS volume refuses a 100-byte file and a rename (a move to the Trash), and still lets files be deleted. It
can report free space all the while: about 3 MB on a filled 120 MB image (macOS 27.4), and 105 MB on a virtual Mac's startup volume
(27.3.1), which took a write again only after about 48 MB came back (both 2026-12-29). The marker would then refuse the very Clean
that makes room. So [`InFlightMarker`](../../macos/Sources/Tiny/InFlightMarker.swift) keeps a 64 MB `.reserve` beside its markers,
set aside at launch and after each run while at least 320 MB is free, and gives it back before a run over files when less than
256 MB is free, or once a write fails with a full disk, whatever the volume reports. A run that only moves to the Trash frees nothing,
so on a disk that stays nearly full the reserve is spent once. With no reserve left the action is refused and the notice says that the
disk is full. Not covered: a disk that was full before TinySift first ran, and a local Time Machine snapshot, which can hold on to the
reserve's blocks after it is deleted.

**A run cut short.** Every run over files (Clean, Large Files, Duplicates, uninstall, leftovers, worktrees) passes its confirmed
items to `ActionState.beginTracked`, which saves them beside the marker before the first one is touched. Saving that list is best
effort and never stops a run. At the next launch the notice offers `Show Items`: the
[Interrupted sheet](../../macos/Sources/Tiny/BoardInterruptedSheetView.swift) looks for each path again and says which are gone and
which are still there. For Homebrew, Docker, simulator runtimes, the Trash and a cache its tool prunes the path does not say, so their row
reads "Can’t check". It looks only when opened, since reading inside Documents or Desktop at launch would make macOS ask for them.
Closing the notice deletes the list; nothing is repeated or put back.

The [protection presentation](../../macos/Sources/Tiny/CleanProtectionState.swift) must reject
stale responses, preserve unreadable/uncertain states and never interpret a failed rule read
as an empty list. After rule changes, selection may lose held rows but must not gain consent.

Rust decides each item's route (`permanent`, `needsAdmin`) and freezes the delete mode in the
preview. Swift's estimate from the switch only labels the hero until a preview applies; the
confirmation, the run and the result follow the preview. Flipping the switch must drop the preview and any open
confirmation without touching the selection, and the switch-on preselection must hold nothing
that is removed for good by nature
([`CleanState.setTrashesRebuilt`](../../macos/Sources/Tiny/CleanState.swift)).
Core's consent contract is the selected ID list, so ticking Review items needs no core flag: only
[`CleanState.preselected`](../../macos/Sources/Tiny/CleanState.swift) ticks them, and only in Rebuilt
automatically (idle build output is the other thing it ticks; Your files and the Trash row never).
Smart Clean narrows that to [`CleanCatalog.startsSelected`](../../macos/Sources/Tiny/SmartCleanCards.swift). A category added there that
comes back only when the person installs it again needs a row in `CleanCatalog.installedByHand`, and one nothing makes again an entry in
`CleanCatalog.notMadeAgain`, or the confirmation says apps make it again by themselves.
A cache no app claims (`OwningAppUnknown`) is never ticked by a scan: a script's work folder in `~/Library/Caches` may hold the only
copy of something. A click on its category or card leaves it out as well, figure included, unless nothing else there has a size, and
Select all skips a card of only such folders ([`leavingUnclaimed`](../../macos/Sources/Tiny/CleanCategoryRules.swift)); it stays listed for a tick on its own row.
`preselected` must also leave unticked any path above an item that stays unticked, or equal to a Review or private-looking one, because core would exclude that path from the preview anyway and the hero total would
disagree with what runs. A changed selection drops the preview, so the Clean button waits for the next one.
Native checks use [FakeCleanEngine](../../macos/Tests/TinyTests/FakeCleanEngine.swift), never real Trash.

## Smart Clean and the Clean screens

Every build lists Smart Clean since the 2026-11-08 cut-over; the old Clean screen and the three per-screen Clean screens were
deleted on 2026-12-05 (`CleanCatalog.Screen` stays: Smart Clean groups its categories by it)
Terms: [glossary](glossary.md#desktop-app).

**Results accumulate per category.** A scan with category IDs replaces exactly those categories and only when it
completes; a stopped or failed scan changes nothing, and an empty list still replaces everything, which is what the deleted
whole-disk Clean screen asked for. Core owns this ([contract](clean.md#a-scan-replaces-only-the-categories-it-covers)):
session-unique candidate IDs, options kept per category, derived values recomputed over the merged set. Swift replaces its
copy with the full set core returns and carries the Review ticks of untouched categories
([`carriedTicks`](../../macos/Sources/Tiny/CleanScopeScan.swift)). The app's core pin must contain that core change:
a pinned core from before it still discards the other categories on every scan, which the screens would show as lost results.
`FakeCleanEngine` models the merge, so native checks pass either way.

**A scan pressed while something runs queues.** Inside Clean one operation at a time stays (`CleanState.isBusy`): the
IDs wait in `CleanState.queuedScanIDs`, rows read Waiting, and everything queued runs as one scan when the operation ends. Stop
empties the queue. The Projects and Browsers pages each scan on a `CleanState` of their own
([`CleanPageEngine`](../../macos/Sources/Tiny/CleanPageEngine.swift), `AppState.pageClean`; core's
[page scan](clean.md#a-pages-own-scan)): their scans run beside Smart Clean's, never queue behind it, and keep their own results and
ticks; each shows on its own sidebar row only. Writes still reach every state at once (`AppState.shareWrites`): a run's removed
paths leave the others' ticks and figures (`CleanState.removedElsewhere`; Projects' rows drop them too), and a Kept rule written on one
state makes every other state with results read the shared rules again. A scheduled scan waits for ticks, a preview or a confirmation
on any of them (`CleanState.holdsUser`). Only a scan of every offered category (the old empty list, or Smart Clean's full ID list) writes
[`CleanLastScan`](../../macos/Sources/Tiny/CleanLastScan.swift); a scan of some categories does not.

**Groups and folders the person leaves out** ([`CleanChoices`](../../macos/Sources/Tiny/CleanChoices.swift)). Groups are Swift's: `CleanState.hiddenCards` takes them out of `smartCards`, and every full Smart Clean scan asks for
`CleanState.smartScanIDs`, never `SmartCleanPlaces.scanIDs`. A category of a hidden group is still read, at every scan, when a listed one overlaps it, so that
core can keep the folder around it; it is then not listed, ticked, summed or cleaned, and a scheduled Clean names it in `skipping`. Folders are
core's ([contract](clean.md#folders-to-leave-alone)): `AppState.changeLeftOutFolders` gives core the list first and stores it only when core took
it, and every state forgets its results, so each page is as before its first scan. The app holds the change while a page scans, cleans or still
offers a Browsers Undo, whose button is on that page's list. At launch core gets the list before the first scan.

**Between features, scans run together and a write runs alone.** Core's
[gate](glossary.md) has a slot per scan (Clean, Storage, Large Files, the app list, the
cask lists) and gives a write (a Clean, a Kept rule, Move to Trash, an uninstall, a Homebrew run) the gate to itself. Swift
mirrors that with two questions each state asks [`AppState`](../../macos/Sources/Tiny/AppState.swift): `writeElsewhere`
turns a scan button off, and `scanElsewhere` holds up every control that starts a write and gives its tooltip the scan's name
([`RunningScan.holdsUp`](../../macos/Sources/Tiny/RunningScans.swift)). A write is never queued behind a scan. A new
gate-taking call needs both sides: a slot or `begin()` in core, and a line in `AppState.runningScans` or `runningWrite`; without
the Swift line the control stays live and the press ends in core's `Busy` notice. The app's core pin must contain the slot
change: an older core refuses a second scan as `Busy`, which Storage and Large Files show as their busy message.

**Homebrew is the one write some scans run beside**
([spec](../specs/2026-12-24-waiting-states.md)). Core's `ScanSlot::runs_beside_homebrew` and Swift's `RunningScan.runsBesideHomebrew` list
the same features and change together. A page then asks two things: `writeElsewhere` still holds everything that deletes, and
`runsBesideWrite` frees its scan alone. `CaskState.holdsGate` covers a preview whose review was closed, since core keeps the gate until
`brew` answers. A scan left with `Scan When Done` waits in `AppState.queuedScans`
([`WaitingStates.swift`](../../macos/Sources/Tiny/WaitingStates.swift)), in memory only; nothing but a scan is ever queued.

**On the per-screen Clean screens each Clean control computes its own scope; no tick elsewhere counts.** The round button's, a row's and the Review
sheet's Clean are three scopes, defined in [AGENTS.md](../../AGENTS.md). The first two come from one query,
[`CleanHeadroomBasis`](../../macos/Sources/Tiny/CleanHeadroom.swift) (`roundButton(screens:)`, `ownClean(in:)`), which never reads
`CleanState.selection`; the Review sheet owns its ticks and its footer comes from
[`CleanReviewPanesModel`](../../macos/Sources/Tiny/CleanReviewPanesModel.swift). Because a figure and a control read the same query,
the number on a button is the number in its confirmation. The one exception is a preview that takes something else (a Kept rule saved
outside the app, a folder core leaves out for what it holds, blocks the items share with each other): the headline then states the
preview's own count and amount, as the sentences under it do
([`CleanControlScope.taking`](../../macos/Sources/Tiny/CleanCardsConfirmation.swift)). Pressing a control stages exactly its IDs as the selection, takes a
fresh preview, confirms, runs, and restores the earlier selection if the person cancels
([`CleanCardsOperations.requestClean`](../../macos/Sources/Tiny/CleanCardsOperations.swift)), so the FFI consent contract and Swift's
selection enforcement above both still apply. Ticks that write the selection lock while that preview loads, as they do while a scan or a
run goes ([`CleanReviewPanelModel.lockReason`](../../macos/Sources/Tiny/CleanReviewPanelModel.swift),
[`ProjectsState.ticksLocked`](../../macos/Sources/Tiny/ProjectsState.swift)): a tick
then would drop the preview, no confirmation would appear, and the restore would tick again what the person had just unticked (release
0.17 B11). Something else can still drop the preview during the load (the Settings switch for rebuilt items, the idle days, a Kept
rule), which opens the ticks early, so the restore puts back only the ticks still as the press staged them; a tick that changed since
stays as it is. On the board a Clean belongs to the sheet it was pressed on until its confirmation is up: when that sheet stops being the
open one first (Close, Back, a link, an alert), [`CleanAsk`](../../macos/Sources/Tiny/CleanCardsOperations.swift) drops the preview, no
confirmation and no toast appear, and the ticks go back (`AppState.boardCleanAsk`, which a new Smart Clean control on a sheet must pass).
The basis re-runs the consent guard on what is left of a scope: a path above
an item the scope leaves out is dropped from every figure, because core would exclude it from the preview.

**A card's figure is what its click takes** (FG4). A Smart Clean card reads
`CleanHeadroomBasis.ownClean(in:part:)` and its click ticks exactly those IDs ([`toggle(card:)`](../../macos/Sources/Tiny/SmartCleanCards.swift));
a card that showed everything a tick could take promised 34.86 GB on the owner's Mac while a click took 3.5 MB.
One exception: the figure counts build output that asks for a tick of its own, which the click leaves out (`cardClick`), since a closed row
would tick it unseen: what is outside git, and what no build gives back as it was (`CleanState.asksForItsOwnTick`).
Unavailable simulators (`simulator-devices`) are left out of a closed card's click the same way, and of Select all. With the group open over
them and nothing ticked, its box ticks them all (`cardClick(listed:)`) and lists the items past the ten largest; when they are all it holds,
the first press opens the group (owner, 2027-01-01). A double click or a held key never does both.
A card may hold part of a category: Project Output and Recent Projects split the build output categories by item risk
(`CleanBuildOutputPart`), so per-card work goes by item IDs (`members(of:part:)`, `setTicks(of:to:)`), never by category IDs.
[`SmartCleanFigureRuleTests`](../../macos/Tests/TinyTests/SmartCleanFigureRuleTests.swift) clicks every card from an empty
selection and reads its part back from the whole-selection pass; a figure computed by a third query would drift from both.
The round button is the selected cards' figures added up, Trash-bound bytes included and a prune-only card's "up to" marking it
`up to` ([`SmartCleanButton.sum`](../../macos/Sources/Tiny/SmartCleanModel.swift)); Last scan, the menu bar and the Dock follow it for
the current ticks ([`roundButtonFigure(by:)`](../../macos/Sources/Tiny/CleanLastScan.swift)). Free after Clean, the disk bar's
Clean part and the Clean button's label
([`CleanHeroCopy.buttonLabel(count:split:)`](../../macos/Sources/Tiny/CleanHeroCopy.swift)) stay what is deleted for good now
(`CleanRemoval.deletedBytes`): a move to the Trash frees nothing until the Trash is emptied. `removeWithTool` (Homebrew's cleanup, unavailable simulator devices) has no Trash route in either mode
([`isPermanentByNature`](../../macos/Sources/Tiny/CleanCategoryRules.swift)); its size counts as sure unless the category
`prunes`, which core sets for every "up to" removal (uv, pnpm, Bun, pip). Core already leaves those out of the preview's
`bytesToFree`, so [`CleanSplit`](../../macos/Sources/Tiny/HeroFigures.swift) reads `toPrune` beside it and never subtracts it
again. The Homebrew placeholder (`<homebrew:cleanup>`) shows a name and their tool instead of a path
([`CleanCopy.toolPlaceholders`](../../macos/Sources/Tiny/CleanCopy.swift)). Overlapping paths counted once carry no mark
(FG5): the unique-path total is exact.

**Freed is measured, and failures have causes** (FG2, RM1, RM2). Core reports each item's measured `bytesFreed`, its extent
(Removed, Partly removed, Not removed, Moved, Requested), the leftover `bytesLeft` and one `FailureCause`. The done view and the
release report read only those, never a scan size ([`CleanDoneModel`](../../macos/Sources/Tiny/CleanDoneModel.swift)); a covered item
with no measure of its own keeps its scan size in its row. Failures group by cause
([`CleanFailureGroup`](../../macos/Sources/Tiny/CleanRunFailures.swift)), one sentence and one action each; an Empty Trash that
Automation refused is told apart from Full Disk Access by the Trash row's `automationDenied` failure, because both carry
`NoPermission`. `NeedsAdministrator` is two groups: only a refused permanent delete (`deleteFailed`) gets the `sudo rm -rf` Copy
command, and every other result with that cause, a refused move to the Trash above all, gets Reveal in Finder, because the
command deletes for good what the person agreed to move. Core's `rawError` goes to the run report only; nothing on screen interpolates it. A result without a cause (not
attempted after Stop, kept by a rule) is in no group, so what the person stopped stays unnamed (RD8).

**Empty Trash re-scans the Trash row first** ([`CleanCardsOperations.emptyTrash`](../../macos/Sources/Tiny/CleanCardsOperations.swift)):
what a run just moved is not in the old discovery, so the row's Clean on the old scan would miss it. It then takes the row's own
preview and red confirmation; there is no separate core call. That scan is a step of the action, not a rescan: it keeps the run's
report (`keepingFeedback`), so a Cancel or an empty Trash leaves Smart Clean's Done as it was. A scan started
directly drops the report, and Done with it; one that waited behind a running clean keeps it (SN6); one that waited behind this step
scan is a rescan like any other and drops it (`queuedBehindStep`). The press says the Trash is already empty only when the scan read
it and found nothing; a Trash that could not be read, or whose items nothing here may take (kept, private-looking, in use), is
answered with "could not empty the Trash from here", never claimed empty. Both read that scan's own outcome (`lastScanRead`), not
`error`, which a scan waiting behind it may already have cleared.

The confirmation names what goes ([`EmptyTrashConfirmation`](../../macos/Sources/Tiny/EmptyTrashStep.swift)):
the count of everything at the top of the Trash, and the largest names with their sizes and arrival. Pressed on a clean's result, what was
there before that clean has a box of its own and the title asks about it. Older is told by the date APFS recorded for each named entry,
never from the run's own moved bytes: the Trash may have been emptied and filled again since. Core names 1,000 entries; with more in the
Trash, or one without a date, the older figure reads `at least`, or `Some of it may have been there`. Core measures an entry's blocks one by one
but counts clones and hard links once in the row's freed bytes: when the two differ, each part reads `up to`, capped at the whole. After an
Empty Trash that failed, the next press still compares with the clean before it. The Result sheet's row asks core for the same split
(`trash_older_than`, read-only and ungated) before any press, and again when the app becomes active.
Core lists the Trash folder even when it is empty, so `TrashHoldings.readEmpty`, not a missing row, says there is nothing to take.

**The box that skips the Trash** ([`DeleteForGood`](../../macos/Sources/Tiny/DeleteForGood.swift),
[spec](../specs/2026-12-26-delete-for-good.md)) is on Smart Clean's confirmation only, never with the Trash row in the preview.
Core marks which items may (`FfiPreviewItem.canSkipTrash`); the dialog names every one. A tick answers `ConfirmResponse.confirmTicked`,
which hands those IDs to `CleanState.deleteForGood` for that preview; `finishConfirmation` clears them whatever the answer was, so no tick
outlives its dialog. The run calls `cleanRemove(_:forGood:)`, and its figures read `FfiPreview.deletingForGood`. An engine
without that call refuses. The Settings switch only decides whether the box starts ticked; the scheduled Clean never reads it.

**On a tool's sheet** (Large Files, Duplicates, Projects, Browsers, and Applications, which had no Empty Trash before) the press goes
through [`AppState.emptyTrashAfterLargeFilesMove(on:)`](../../macos/Sources/Tiny/AppStateEmptyTrash.swift). Once the Trash is emptied, the
sheet shows what that freed (`TrashFreed`) in the move's place: core's figure, and the disk readings of that run only. The line goes with
its ×, the sheet, a scan started there (not on Browsers, which rescans by itself), or any later write. A
tool's own line stays beside it when it says what stayed. A run that did not empty the Trash leaves the tool's line as it was, and a
toast says why. A Trash found empty ends Empty Trash on Projects and Applications but no Undo: the scan reads the home's Trash only.

**A run that emptied the Trash ends every Undo that puts back from it.** `CleanState.reportArrived` reaches
[`AppState.trashEmptied(by:)`](../../macos/Sources/Tiny/AppState.swift) from the whole home's state and a folder's, with no view needed;
Browsers, Large Files and Duplicates (home and folder) each drop Undo and Empty Trash there and keep the rest of their line. A page that
adds an Undo from the Trash adds itself to that method. Smart Clean's Put Back ([contract](clean.md#put-back)) needs no such call: it looks
in the Trash each time its sheet opens or the app becomes active.

**Run report** ([`CleanRunReport`](../../macos/Sources/Tiny/CleanRunReport.swift), RM4). `CleanState` begins one at execute with
the preview's figures and a free-space reading, fills it from the report, reads free space again right after and once more after
`settleDelay` (30 s, one task, no timer), and rewrites the same file each time. Only the app sets `runRecorder.store`
(`TinyAppDelegate`); checks set a temporary folder and scenes none, so neither ever writes into Application Support. Pruning removes
only files named `clean-run-*.json`.

**The round button's run follows core's events by path, never by position.** Removal reports one `trash` progress event just
before it acts on an item, naming it by path, in core's own order (administrator items, other deletions, tools, emptying the
Trash, moves), not the preview's; the last event, `Done`, is sent only when the run was not stopped. So
[`CleanRunMeter`](../../macos/Sources/Tiny/CleanRunMeter.swift) treats an item as processed once a later event names another one,
and counts administrator items only from the first event past them: core names them while it only checks them, before the
password dialog. `CleanState` folds every event as it arrives (a view observing `progress` would lose paths on a fast run) and the
report settles the meter, after which the level stops at what was removed and what a Stop left behind stays out of the "couldn't
be removed" figure. The level and count are bytes from the confirmed preview; the freed figure always comes from the report's
measured bytes ([`CleanDoneModel`](../../macos/Sources/Tiny/CleanDoneModel.swift)), never from that live count. The 1.2 s minimum fill is
the view's pace (the run view waits for it before the check), so a fast run is
not slowed in the engine. Core reads a cancel only between items, so `CleanState.runStopping` holds from the Stop until the run ends, tied
to that run's operation: the board's tile says `Stopping…` and has no Stop meanwhile; a click opens the sheet with the run's groups.

## Projects page

`ProjectsPageSwitch` lists the page in every build (on since 2026-12-06). `ProjectsState` runs on the page's own `CleanState` (its scan,
ticks, preview, confirmation and run; Kept rules are shared through core): it scans the five project categories, asks core to group them (`cleanProjects`), then sets the ticks itself
(`ProjectsModel.initialTicks`). A row tick is the set of its folders' candidate IDs; a kept folder has no candidate. Smart Clean leaves
`xcode-derived` out of its Xcode card, since the page alone offers it (`ProjectsPageSwitch.ownedIDs`, `CleanCatalog.smartCards`,
`smartCleanIDs`). Only the whole home's state leaves it out: a folder's state (`recordsLastScan` false) keeps it, since the page
lists the whole home only (`CleanState.smartCards`, `smartScanSet`).

Smart Clean lists the same build output for whoever never opens the page
([`SmartCleanBuildOutput`](../../macos/Sources/Tiny/SmartCleanBuildOutput.swift)):

- A scan ticks exactly the Safe items of the four categories (`CleanState.preselected`), which core judges by its
  [work-stopped rule](clean.md#project-build-output). A rescan ticks them as a first scan would, since time alone makes a
  folder Safe, but a tick the person cleared stays cleared, also after the project was in use for a while (`clearedBuildOutput`), until a
  scan that starts all over: a folder's Scan Again, a changed idle time. A tick a run or a rule took is not the person's answer. The
  page's own scan never asks for that rule (`CleanState.isPage`).
- Recent Projects comes last whatever its size and is in the found figure only for what is ticked of it (`SmartCleanCard.foundBytes`), on
  the sheet, the tile and in Last scan alike. Select all clears it but never ticks it.
- Project Output holds what a scan leaves to the person though nobody works on it: its open row lists `Merged or idle`, `Not in git` and
  `Hard to get back`, each with its own tick (`BoardReviewItems.parts`). Core says a marked folder's project is idle with
  `Evidence::IdleProject`; one in use stays in Recent Projects, whose click leaves it out as well. Only a line's tick, or a
  folder's own, takes the last two: the group's box and Select all never do, Select all is on without them, and in a group that holds nothing
  else the box opens and closes the row until something in it is ticked (`BoardReview.Row.opensToTick`), then clears it.
  A group with nothing but such folders says `Hard to get back` in place of `Next build restores it`, and one with nothing but
  virtualenvs besides says `Review first` (`NoBuildRestores`); the last scan keeps that for its row after a relaunch. The confirmation
  names no project that loses one, or a virtualenv, as one that rebuilds (`rebuildNote`), and gives the commands for a virtualenv with a
  package list, which the person installs again (`CleanCopy.installedAgain`). Its orange line says how much of the Clean is hard to get
  back and in which projects, whatever line ticked it; a virtualenv with no package list is named itself, with the folder it is in
  (`SmartCleanBuildOutputCopy.hardToGetBackLine`).
- Both screens list the same folders, so what one removes must leave the other: a Clean, a worktree move and a move of Large Files or
  Duplicates all go through [`AppState.filesMoved`](../../macos/Sources/Tiny/FilesMoved.swift), which tells every other state
  (`removedElsewhere`); the Undo of Large Files and Duplicates goes through `filesReturned`, which ticks nothing. A tool that gains a move or
  an Undo calls them too, or its files stay in the other lists and in Scan Everything's total. Only the lists follow: core still checks each
  file, and the copy that stays, right before it moves anything.

Projects has two actions, and neither starts the other ([`ProjectsState`](../../macos/Sources/Tiny/ProjectsState.swift),
[spec](../specs/2026-12-25-projects-worktree-safety.md)). `requestClean` takes the ticked build output through Clean's own preview and run;
`requestMove` takes the ticked worktrees through the Agents card's move. It reads that card's worktree list, and
[`ProjectsModel.attach`](../../macos/Sources/Tiny/ProjectsModel.swift) files each worktree under its project row.

- A worktree is ticked only by its own box: a project's tick takes its build folders, a scan ticks no worktree, and a locked one
  (`AgentWorktreesCopy.reason`) is never ticked. Never let a tick on a closed row take what the row hides: a test build moved whole
  worktrees that way (2026-12-25).
- Worktrees show only inside their open project, five before `Show N more`, and a ticked one is never behind it; the closed row says how
  many it has and how many are ticked ([`BoardProjectsSheet`](../../macos/Sources/Tiny/BoardProjectsSheet.swift), D270).
- Both dialogs come from [`ProjectsCleanCopy`](../../macos/Sources/Tiny/ProjectsCleanCopy.swift). Clean's is `Move <size> to Trash?`, or
  `Clean <size>?` and red when the preview deletes for good (Settings keeps rebuilt items out of the Trash). The move's names every folder
  and what git ignores in it.
- Core writes each worktree into [`clean-history.json`](../../crates/tiny-core/src/worktrees/history.rs) before it moves it, and leaves the
  worktree when it cannot. [`CleanHistory`](../../macos/Sources/Tiny/CleanHistory.swift) reads it back for the Clean History sheet and for
  every Empty Trash confirmation, which names the worktrees still in the Trash (`CleanState.trashedWorktrees`, read in
  `CleanCardsOperations.requestClean`). A new way to empty the Trash goes through there too.

Core no longer groups a linked worktree as a project ([`projects.rs`](../../crates/tiny-core/src/clean/projects.rs)), so its size is not
counted twice.
