# A clean ends when the space is back

Started: 2026-12-24 · Owner: maintainer · Repos: `mxrsv/tinysift`

## Goal

After a clean that moved something to the Trash, a person sees that the space is not free yet, empties the Trash from the same place,
and then reads how much the disk gained. Today the control exists but is easy to miss, one tool has none, and one forgets the result.

- Demand evidence: the owner reports that people see no drop in storage after a clean and conclude the app is not useful
  (2026-12-24). No outside report is linked.
- Pre-build test: a code read at `b06b80b`, no run. Smart Clean deletes caches and build output for good by default, so only a part of
  its runs is affected; which part of real runs ends in the Trash was not measured.
- Post-ship check: in the owner's next five cleans that move something to the Trash, the Trash is emptied from TinySift in at least
  three, and none of them removed a file the owner wanted to keep. One such loss stops the feature for review.

## Today

| Place | After a move to the Trash |
| --- | --- |
| Smart Clean's Result sheet ([`BoardResultSheet`](../../macos/Sources/Tiny/BoardResultSheet.swift)) | A small gray Empty Trash beside the moved figure; nothing says the space is still taken |
| Large Files ([`LargeFilesState.dismissMove`](../../macos/Sources/Tiny/LargeFilesState.swift)) | Empty Trash on the result line; once emptied from there the line closes and no figure is shown |
| Duplicates, Browsers, Projects | Empty Trash on the result line; no figure for what emptying freed |
| Applications ([`BoardApplicationsSheet`](../../macos/Sources/Tiny/BoardApplicationsSheet.swift)) | `<size> moved to the Trash` and Show Details; no Empty Trash |

## Scope

- The Result sheet, the Empty Trash confirmation, the result lines of Large Files, Duplicates, Browsers, Projects and Applications,
  and the Disk tile's caption.

## Out of scope

- Emptying the Trash without a click, on a schedule or as part of Clean.
- Deleting only TinySift's items out of the Trash: a new permanent route over paths other apps can change.
- What goes to the Trash and what is deleted for good, and the default of **Use Trash for rebuilt items**.
- The Leftovers tab, not merged yet: it takes the same result line when it ships.
- `sift clean`.

## Decisions

| ID | Decision | Requirement | Check |
| --- | --- | --- | --- |
| D1 | Do all of both approved pictures, after 0.17 (owner, 2026-12-24). | Everything under Behavior ships behind one switch. | AC1 to AC8 |
| D2 | The app never empties the Trash by itself (approved with the pictures). | Every Empty Trash asks first; Cancel is the default. | AC2 |
| D3 | The confirmation says that things from before this clean go too (approved with the pictures). | The dialog names what goes and how much of it was there before the clean. | AC3 |
| D4 | The step must not feel like one more step after every clean (owner's concern, 2026-12-25). | A run that moved nothing to the Trash shows no step. | AC8 |
| D5 | What was in the Trash before the clean is told apart, with its size and names, on the Result sheet and in the confirmation, with a way to open the Trash first (owner, 2026-12-26, approved picture). | The older items have a box of their own; the title asks about them. Ships before the step is on for release. | AC3 |

### Agent's choices, open to the owner

| ID | Choice | Why |
| --- | --- | --- |
| A1 | The older part is told by the date APFS recorded for each item, never by the run's own moved bytes, and is never said to be more than emptying frees: with clones or hard links in the Trash each part reads `up to`. The second box is `Since this clean`, not the picture's `From this clean`. | The Trash may have been emptied and filled again since, and something else may have gone there after the clean. One sentence with a count stood here until 2026-12-26: the owner then emptied 3.1 GB after a clean that had moved 0.3 GB. |
| A2 | The Disk tile shows the whole Trash (`7.4 GB in Trash`), not only what TinySift moved. | It is what emptying takes, and it stays true when the person restores or adds a file. |
| A3 | On in every build since the owner's yes (2026-12-27); the `DevFlag` case that kept it out of releases is gone. | The [cut-over rule](../../AGENTS.md#native-macos-rules). |

## Behavior

1. **Result sheet.** When the run moved something to the Trash, a row under the figures says `One step left` over
   `5.2 GB still takes up space until the Trash is emptied`, with a blue `Empty Trash…`. It replaces the gray button. A run that moved nothing
   shows no row. When the run also freed something, the freed figure still leads (widget-board D72). When the Trash already held things
   before the run began, the row says `The Trash also holds older items` over `0.3 GB from this clean, 2.7 GB from before`, the older part
   in orange, with a quiet `Review Trash…` for the same confirmation; `The Trash may hold older items` when only undated ones could be, or the Trash could not be read. It is read again when the app comes back to the front.
2. **Confirmation.** The same dialog, scan and preview as today
   ([`CleanCardsOperations.emptyTrash`](../../macos/Sources/Tiny/CleanCardsOperations.swift)). It counts every item at the top of the Trash,
   says they are deleted for good and that iCloud Drive's and other disks' Trash and anything added meanwhile go too, and lists the five largest by name,
   each with its size and since when it is there. From the Result sheet, with older items: the title is
   `Also delete 2.7 GB from before this clean?`, a box `There before this clean` lists the four largest, a box `Since this clean` counts
   the rest, and the red button says `Delete All 3.0 GB`. With an item core did not name or date the older figure reads `at least`, and the
   second box is `Everything else` and says how many may be older; `Some of it may have been there before this clean` when none it can date
   is older. `Open Trash in Finder` cancels and opens the Trash, so an item can be put back first. When worktrees
   moved from Projects have rows of their own, the one box is `Everything else` and leaves them out of its count and size. With the
   Trash ticked beside other groups, the confirmation gains one sentence with the count.
3. **After emptying.** The place it was pressed on says `<size> freed` and `Free now <x> · was <y>` (a tool's sheet: `<x> free now, was <y>`, D341). Freed is core's measured figure; both
   disk readings come from the run's record, and the line follows its second reading. On the Result sheet the title is `Trash emptied`.
   If the free space rose by less than half, the existing line about snapshots and purgeable space shows.
   On a tool's sheet that line takes the move's place, with a ×; a line that says what stayed stands under it.
4. **Applications.** Its result line gets the same `Empty Trash…` beside Show Details.
5. **Disk tile.** Replaced on 2026-12-26 by the board's Trash tile ([widget-board](2026-12-13-widget-board.md) D273 to D276), so
   none of this is built; A2 and AC6 go with it. It was: `of 494.4 GB · 7.4 GB in Trash`. The Trash is read when a TinySift move or an Empty Trash ends, never on a timer, and
   again when the window becomes active while the caption is shown. No caption under 1 GB, without permission to read the Trash,
   or when the read failed. A 2x tile drops the caption rather than cut it.

## Failure cases

- The Trash's contents could not be read: the dialog keeps today's words and lists nothing.
- Finder Automation refused: nothing is said to be freed; the place offers Open Automation Settings, as today.
- Finder timed out or stopped part way: the title is `Trash not emptied`, and the row stays with what is still there and the reason.
- The Trash was emptied in Finder meanwhile: the press says the Trash on this Mac's own disk is already empty (Finder may still hold other disks'), the row and the caption go.
- Undo (Large Files, Duplicates, Browsers) still stands until the Trash is emptied; the confirmation says when emptying ends one.
- Another scan or a write runs: the button is off with its reason.

## Acceptance checks

| ID | Check | How |
| --- | --- | --- |
| AC1 | Retired with the switch on 2026-12-27. | |
| AC2 | No path empties the Trash without a confirmed dialog; Return and Escape cancel. | Native test on `FakeCleanEngine` |
| AC3 | The count covers every item; what was there before has its own box, is never overstated, and is a floor when an item is unnamed or undated. | Native test |
| AC4 | After a fake empty, each of the six places shows core's freed figure and both disk readings. | Native test |
| AC5 | Refused, timed out and already empty never read as freed. | Native test |
| AC6 | The tile's caption follows a move, an empty and a refused read, and is never cut. | Native test and scene |
| AC7 | On the real app: move a test file, empty, and compare the figure with Finder's. | By the owner, on an approved launch; the Trash must hold nothing they want |
| AC8 | A run that freed everything shows no step; a Trash found empty since ends it. | Native test |

No check empties a real Trash except AC7.

## Build order

1. The switch, the Result sheet's row, the confirmation's split and the emptied result.
2. Applications' button and the freed line in the other tools.
3. The Disk tile's caption: replaced by the Trash tile (2026-12-26).

Each step is one pull request, reviewed at High ([guide](../operations/review.md#pick-the-level)): they reach a permanent deletion.
