# Smart Clean can put back what it moved to the Trash

Started: 2026-12-25 · Owner: maintainer · Repos: `mxrsv/tinysift` · Status: pictures approved 2026-12-28 (both steps, off for release)

## Goal

After a Smart Clean that moved something to the Trash, a person puts one item, or all of them, back where they were, from TinySift.
Finder cannot do it: Clean moves with `NSFileManager`, so its items have no Put Back there
([traps](../internals/traps.md#running-locally)).

- Demand evidence: the owner asked for ten overnight tasks and this is one the agent proposed (2026-12-25); no outside report is linked.
  On the same day a cleanup in Projects took more than 50 worktrees and nothing recorded where they went. This spec would not have
  saved those (another tool, and the Trash was emptied a minute later); it covers the same mistake in Smart Clean.
- Pre-build test: a code read of `main` and pull request 280, no run. How often a Smart Clean moves anything to the Trash was not measured.
- Post-ship check: in the owner's next five cleans that move something, one item put back from the app opens as before, and no file
  at an original path was ever replaced. One replaced file stops the feature.

## Today

| Tool | After a move to the Trash |
| --- | --- |
| Large Files, Duplicates | Undo for the last move, in memory, all items at once ([`undo.rs`](../../crates/tiny-core/src/clean/undo.rs)) |
| Smart Clean, before step 1 | Nothing. Core asked for the move without the place it went to ([`checked_execute.rs`](../../crates/tiny-core/src/clean/checked_execute.rs)), so the location was lost |

[`CleanRunReport`](../../macos/Sources/Tiny/CleanRunReport.swift) already keeps the last 20 runs on disk with every original path, but
neither the Trash location nor the item's identity, so it cannot drive a restore.

## What can be put back

Only an item whose outcome is `MovedToTrash`, with a known Trash location, that is still the same item there.

| Removal | Put back |
| --- | --- |
| `MoveToTrash`: Your files; Hugging Face and LM Studio models; macOS installers; an agent release's backup; a cache no app claims; every rebuilt item with **Use Trash for rebuilt items** on | Yes |
| `Delete`, a tool's prune, removal or request, deletion as administrator, `EmptyTrash` | Never. Gone for good, and the app says so |

An item that was in the Trash can still stay there, with its reason:

| Case | What happens |
| --- | --- |
| Something is at the original path (an app made its cache again) | Both stay. Nothing is replaced or merged |
| The original folder is gone | Stays in the Trash. No folder is created |
| Emptied, renamed or taken out of the Trash | The row says it is no longer in the Trash |
| Something else has its name in the Trash, or a file was edited there | Refused |
| The app that owns it is open (the apps core names for the item) | Refused until it quits; the button stays. A program only the Clean's own check looks for (`check_item`: for example sandboxed apps' containers, toolchains, agent transcripts, Gradle, headless Chrome) is not asked about in step 1; that check runs on the way back before the switch goes on for release |
| macOS refuses to read the Trash or write the folder | Says so and offers the Full Disk Access guide. Never reported as "no longer in the Trash" |

Core identifies a folder by device and inode, not by its contents: files changed inside it while in the Trash go back as they are.

## How others do it

Read in source on 2026-12-25.

| App | Keeps | Restores | Taken from it |
| --- | --- | --- | --- |
| [PureMac](https://github.com/momenbasel/PureMac) `d5b5abc` | The last receipt, in memory; its cleanup offers Put Back for one kind of item only | Per row; `renameatx_np` with `RENAME_EXCL`, identity of the item and both folders checked | One button per row, a reason per row, never replace |
| [Mac Sai](https://github.com/iliyami/MacSai) | 20 cleans, 30 days, file mode 0600 | A whole clean at once; counts emptied, taken and failed | The 30 days, the private file |
| [Pearcleaner](https://github.com/alienator88/Pearcleaner) `7724df7` | 10 records on disk | `mv` in a shell with no check of the original path | What to avoid |

## Scope

- Smart Clean's own runs, and from step 2 a scheduled Clean's (it has no Result sheet): the Result sheet, a new Moved to the Trash sheet, one line on
  the Review sheet, one sentence in the Empty Trash confirmation.

## Out of scope

- Large Files, Duplicates, Browsers, Projects, uninstall and `sift clean`.
- A folder's Clean: its result is a line on the Startup disk sheet, with no room for the button. Core remembers its runs already.
- Anything deleted for good, and anything TinySift did not move.
- Making Finder's own Put Back work: that needs a Finder move and its Automation permission, or writes to Finder's `.DS_Store`.

## Agent's choices, open to the owner

| ID | Choice | Why |
| --- | --- | --- |
| P1 | A button per item and **Put All Back**, no ticks. | Ticks live only on the Review sheet (widget-board D71), and every item is visible before it moves. |
| P2 | No confirmation. | Nothing is replaced or deleted, and the item can be cleaned again. |
| P3 | The words are Put Back, not Undo. | It works per item and days later; Undo in Large Files means the last move. |
| P4 | Runs are remembered for 30 days or until the Trash is emptied, across launches. | A missing file is often noticed days later. 30 days is also Finder's own limit when it empties automatically. |
| P5 | Empty Trash stays the blue button; Put Back is gray. | Freeing the space is what the person came for. |

## Behavior

1. **Result sheet.** The `One step left` row gains `Put Back…` before `Empty Trash…` (or `Review Trash…`). A run that moved nothing shows no button.
2. **Moved to the Trash sheet.** Opens in the Result sheet's place with Back. One row per item, largest first: name, folder, size, Put Back.
   The foot says what the run deleted for good and offers Put All Back. The Trash is checked when the sheet opens and when the app becomes active.
3. **After a press.** The row says `Put back`, or `Not put back` with its reason; the rows keep their places. One item failing never stops
   the others.
4. **Figures.** `5.2 GB moved to the Trash` stays, since it is what the run did; a line adds `1.3 GB of it put back`, and the step counts only
   what is still there. With nothing left there the step goes. Put Back never changes a freed figure. The group is listed
   again after the next scan, not before.
5. **Later (step 2).** The Review sheet shows `In the Trash from past cleans`, with the count, the size and `Put Back…`; the sheet then groups
   rows by run, newest first, and Put All Back is per run. No line when nothing is left to put back.
6. **Empty Trash.** Its confirmation adds how many items of past cleans are in the Trash and that TinySift can’t put them back after this, from any sheet.

## Rules for the code

- Core owns the restore. The run asks `move_to_trash_reporting` and keeps each item's original path, Trash location and fingerprint; Swift
  sends a run ID and item IDs, never a path.
- Reuse `undo_moves`; move it out of `large_files` rather than copy it. Two changes: an unreadable Trash gets its own outcome, where today
  any read error becomes `NotInTrash`; and the owning app's check runs first.
- Put Back is a write: it takes the session gate, the shared `ActionState` and an in-flight marker, and waits for a running scan or write.
- A failed Empty Trash, or a new scan, takes the last Clean's place, without its Put Back…; the list of past runs (step 2) brings it back, so
  step 1 alone is not released.
- A run empties the Trash before it moves items there, so a report with `trashEmptied` ends earlier runs' records, never its own.
- An item merged from several selected ones is one row, as it is one thing in the Trash.
- Step 2 stores records in core's own file, readable only by the account, never sent anywhere. Device numbers can change after a restart,
  so a stored record names the volume by UUID with the inode and creation date. A damaged file means no list, never a guess.
- Change with the code: `CleanCopy.restoreFromTrash`, [clean.md](../internals/clean.md) and [traps.md](../internals/traps.md) say a person must drag the item out.
- Switch: a new `DevFlag` case, `smartCleanPutBack`, off in a distribution build until the owner says yes ([rule](../../AGENTS.md#native-macos-rules)).

## Acceptance checks

| ID | Check | How |
| --- | --- | --- |
| AC1 | With the switch off, every sheet and dialog is as before. | Native test and scenes |
| AC2 | A file and a folder go back to the same path with the same inode. | Rust test in a temporary folder |
| AC3 | Each case in the second table leaves both places untouched and gives its own reason. | Rust test |
| AC4 | A file created at the original path between the check and the move is not replaced. | Rust test |
| AC5 | Deleted, pruned, requested and emptied items never get a button. | Rust and native tests |
| AC6 | An unreadable Trash never reads as emptied. | Rust test with a refusing reader |
| AC7 | The step's figure falls by what went back; freed never moves. | Native test |
| AC8 | A run that empties the Trash and then moves items keeps its own records and ends the older ones. | Rust test |
| AC9 | Step 2: records survive a relaunch, end after 30 days or an emptied Trash, and a damaged file shows no list. | Rust test |
| AC10 | On the real app: clean a test file to the Trash, put it back, open it. | By the owner, on an approved launch |

## Build order

1. Core records and restore, the Result sheet's button and the Moved to the Trash sheet, in memory for the latest run.
2. Records on disk, the Review sheet's line, runs grouped by date, the confirmation's sentence.

Each step is one pull request, reviewed at High ([guide](../operations/review.md#pick-the-level)): they move files and, in step 2, store data.
