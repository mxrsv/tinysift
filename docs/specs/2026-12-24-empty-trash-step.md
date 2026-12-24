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
| D1 | Do all of both approved pictures, after 0.17 (owner, 2026-12-24). | Everything under Behavior ships behind one switch. | AC1 to AC7 |
| D2 | The app never empties the Trash by itself (approved with the pictures). | Every Empty Trash asks first; Cancel is the default. | AC2 |
| D3 | The confirmation separates this clean's bytes from the rest (approved with the pictures). | Two figures that add up to the Trash row's own size. | AC3 |

### Agent's choices, open to the owner

| ID | Choice | Why |
| --- | --- | --- |
| A1 | The second figure reads `Other items in the Trash`, not the picture's `Already in the Trash`. | A file can arrive after the clean, and the picture's words would then be false. |
| A2 | The Disk tile shows the whole Trash (`7.4 GB in Trash`), not only what TinySift moved. | It is what emptying takes, and it stays true when the person restores or adds a file. |
| A3 | The switch is a new `DevFlag` case, `emptyTrashStep`. | Off in a distribution build until the owner says yes ([rule](../../AGENTS.md#native-macos-rules)). |

## Behavior

1. **Result sheet.** When the run moved something to the Trash, a row under the figures says `One step left` over
   `Still takes up space until the Trash is emptied`, with a blue `Empty Trash…`. It replaces the gray button. A run that moved nothing
   shows no row. When the run also freed something, the freed figure still leads (widget-board D72).
2. **Confirmation.** The same dialog, scan and preview as today
   ([`CleanCardsOperations.emptyTrash`](../../macos/Sources/Tiny/CleanCardsOperations.swift)). It lists `From this clean` and
   `Other items in the Trash`, and keeps the sentences that this cannot be undone and that other disks' Trash and anything added
   meanwhile go too. When the Trash row is smaller than what the run moved, or its size is a lower bound, it shows the one total and no split.
3. **After emptying.** The place it was pressed on says `<size> freed` and `Free now <x> · was <y>`. Freed is core's measured figure; both
   disk readings come from the run's record, and the line follows its second reading. On the Result sheet the title is `Trash emptied`.
   If the free space rose by less than half, the existing line about snapshots and purgeable space shows.
4. **Applications.** Its result line gets the same `Empty Trash…` beside Show Details.
5. **Disk tile.** `of 494.4 GB · 7.4 GB in Trash`. The Trash is read when a TinySift move or an Empty Trash ends, never on a timer, and
   again when the window becomes active while the caption is shown. No caption under 1 GB, without permission to read the Trash,
   or when the read failed. A 2x tile drops the caption rather than cut it.

## Failure cases

- Finder Automation refused: nothing is said to be freed; the place offers Open Automation Settings, as today.
- Finder timed out or stopped part way: the row stays, with core's reason; it never says `Trash emptied`.
- The Trash was emptied in Finder meanwhile: the press says it is already empty, the row and the caption go.
- Undo (Large Files, Duplicates, Browsers) still stands until the Trash is emptied; the confirmation says when emptying ends one.
- Another scan or a write runs: the button is off with its reason.

## Acceptance checks

| ID | Check | How |
| --- | --- | --- |
| AC1 | With the switch off, every sheet and the tile are as before. | Native test and scenes |
| AC2 | No path empties the Trash without a confirmed dialog; Return and Escape cancel. | Native test on `FakeCleanEngine` |
| AC3 | The two figures add up to the Trash row's size; a smaller or lower-bound row shows one total. | Native test |
| AC4 | After a fake empty, each of the six places shows core's freed figure and both disk readings. | Native test |
| AC5 | Refused, timed out and already empty never read as freed. | Native test |
| AC6 | The tile's caption follows a move, an empty and a refused read, and is never cut. | Native test and scene |
| AC7 | On the real app: move a test file, empty, and compare the figure with Finder's. | By the owner, on an approved launch; the Trash must hold nothing they want |

No check empties a real Trash except AC7.

## Build order

1. The switch, the Result sheet's row, the confirmation's split and the emptied result.
2. Applications' button and the freed line in the other tools.
3. The Disk tile's caption.

Each step is one pull request, reviewed at High ([guide](../operations/review.md#pick-the-level)): they reach a permanent deletion.
