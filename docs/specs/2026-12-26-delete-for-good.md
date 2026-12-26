# Delete your files for good at Clean

Started: 2026-12-26 · Owner: maintainer · Repos: `mxrsv/tinysift`

## Goal

A person who wants the space back now gets it from the one Clean they already pressed, without a second step at the Trash.

- Demand evidence: the owner reports that people see no drop in storage after a clean (2026-12-24), and finds a separate
  Empty Trash step after it "not right either" (2026-12-26). No outside report is linked.
- Pre-build test: a code read. How many real cleans hold a file that goes to the Trash was not measured.
- Post-ship check: in the owner's next five ticked cleans, no file is missed afterwards. One such loss turns the switch off.

## Out of scope

- Emptying the Trash, or deleting anything that was already in it.
- Large Files, Duplicates, Browsers, Projects, Applications, the scheduled Clean and `sift clean`.
- The Trash tile on the board: its own change.

## Decisions

| ID | Decision | Check |
| --- | --- | --- |
| D1 | The confirmation has a box that deletes this clean's own files for good, and a Settings switch for it (owner approved the picture, 2026-12-26). | AC1, AC2 |
| D2 | An item no app is known to own always goes to the Trash (owner's project chat, 2026-12-26). | AC3 |
| D3 | Off in a release until the owner turns it on: `DevFlag.deleteForGood`. | AC5 |

### Agent's choices, open to the owner

| ID | Choice | Why |
| --- | --- | --- |
| A1 | Files are deleted where they are; none is moved to the Trash first. | Emptying after a move would also take what was there before. |
| A2 | The box covers single files in old downloads, screenshots and Mail attachments. | A person can judge them by name, and a changed file is noticed. Everything else stays out: Xcode archives and saved offline data are folders the dialog could not name and whose new contents the scan's check would miss; models, transcripts and installers were kept in the Trash by earlier decisions. |
| A5 | A file whose name looks private, or one that frees nothing (a clone, a file kept in iCloud), goes to the Trash. | The first is hard to replace; the second gains nothing (two clones of each other, both ticked, would; they still go to the Trash). An installer or model saved in Downloads is a download like any other, listed by name. |
| A3 | The switch only starts the box ticked; a tick holds for one clean. | The person still sees every name and answers each time. |
| A4 | No box when the clean also empties the Trash. | That dialog already says all of it goes for good. |

## Behavior

1. Smart Clean's confirmation shows `Also delete 3.2 GB for good`, off by default, when the preview holds an item that may skip the Trash.
2. Ticked, the dialog turns red, says what can't be put back and what still goes to the Trash, and lists every such file with its folder
   and size. Return and Escape still cancel.
3. The run deletes exactly the listed files, after the same checks as any deletion. A file that changed or is in use is skipped.
4. The result counts them as freed, so no Empty Trash step shows for them.

Before a release turns this on: [PRODUCT.md](../../PRODUCT.md) still says that your own files always go to the Trash. Check on a real Mac
whether Mail lists single attachments at all; a folder of them stays bound for the Trash.

## Acceptance

| ID | Check |
| --- | --- |
| AC1 | A ticked clean asks core to delete exactly the named items; an unticked or cancelled one asks for none (`DeleteForGoodTests`). |
| AC2 | The setting starts off and Reset turns it off (`DeleteForGoodTests`). |
| AC3 | Core refuses any other item and leaves the preview unspent (`a_file_the_person_asked_for_is_deleted_for_good`, `only_known_files_of_yours_can_skip_the_trash`). |
| AC4 | Scenes `board-clean-tick` and `board-clean-ticked` match the approved picture. |
| AC5 | With the switch off, the dialog and Settings are unchanged (`DeleteForGoodTests`). |
| AC6 | On a real Mac, a test file is deleted and does not appear in the Trash. Not run yet. |
