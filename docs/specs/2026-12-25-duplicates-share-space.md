# Duplicates: Share Space

Started: 2026-12-25 · Owner: maintainer · Status: built, off for release behind `DevFlag.shareSpace` (`ShareSpaceSwitch`). The
maintainer approved the mock on 2026-12-25. How it works now: [Share Space](../internals/clean.md#share-space).

## Goal

Identical files keep their places and names but use the disk space of one: each copy is replaced by an APFS clone of the file it equals. Nothing is lost and nothing goes to the Trash.

## Decided (from the approved mock)

- D1. A control in the Duplicates sheet: Move to Trash (default, unchanged) or Share Space.
- D2. The confirmation says that every file stays, that an edit to one does not change the others, that each file is compared again first, and that it cannot be undone.
- D3. Every copy is compared byte for byte right before it is replaced. The scan's hash is never trusted.
- D4. Stop works between files; the file in progress ends as it was or fully replaced.
- D5. The result line shows the measured figure and names each skipped file with its reason.
- D6. Nothing starts ticked.

## Choices made while building

- Off for release until the maintainer says yes; the Develop menu turns it off and on.
- Same files as Move to Trash: the 100 KB floor for photos and documents, 1 MB for the rest, and the home. Covering git work trees and
  hidden folders, which Move to Trash must not, is a separate decision.
- "Freed" is the measured change of free space and can be 0 while a Time Machine local snapshot holds the old blocks. The mock's note
  "space is free at once" is not always true, so the line says what came back and what can hold the rest.
- Files that iCloud Drive or a File Provider service syncs are refused, iCloud's Desktop and Documents included: replacing one can make
  the service upload it again. A client that is not a File Provider is not recognized.
- A document with saved versions is refused: they are tied to an ID that no program can give to the new file.
- A hard-linked copy is left out before the confirmation, which says so.
- The segments use the app's own control and keep the summary card and the chips; the mock shows only the rows.
- A Time Machine snapshot, a crash and a second file that could not be taken away are said in words; nothing is cleaned at launch.

## Replacing one file

Order matters: the original is never without a name at its path.

1. Repeat Large Files' per-item checks (`large_files/move_run.rs` `check`): saved rules, `/System`, symlink, fingerprint, real ancestors, home volume, open files, protected path. The keeper must still match and hold its bytes (`SF_DATALESS`).
2. Skip, with a reason: more than one hard link; already a clone of the keeper; locked or immutable flags; not owned by the user; a data-less or File Provider file; a resource fork that differs or cannot be compared; a file inside a package; another volume; no clone support on the volume.
3. Open keeper and copy with `O_NOFOLLOW`, compare both descriptors to the scanned identity.
4. Clone the keeper from its descriptor (`fclonefileat`) to a new name in the copy's own folder.
5. Read the clone and the copy in full and compare bytes. Comparing the clone, not the keeper, means that a later write to the keeper cannot change what was checked.
6. Give the clone the copy's own metadata: extended attributes (Finder tags, quarantine), ACL, mode, flags, creation and modification dates. Remove the attributes that came from the keeper. Any failure: delete the clone, keep the copy, report it.
7. Check the copy again: same inode, length, mtime and ctime as in step 3, and no process holds it open.
8. Swap the two names atomically (`renameatx_np` with `RENAME_SWAP`). If the volume cannot swap, skip the file; never fall back to delete then rename.
9. The old file now has the temporary name. Check its inode, compare its ctime-independent state once more, and swap back if it changed. Then delete it.

Step 9 deletes a user's file under a temporary name. Its route is `remove_file_at` in `fs_safe/remove_tree.rs`, which reuses the pinned deletion there, so `scripts/deletion-call-sites.txt` has no new line. A journal line is written before step 4 and another before step 8, so that a crash leaves a file the sheet can name to the user, with whether it may hold an edit. Nothing is replayed at launch.

## Known limits to say or handle

- A write through a memory map can leave the time stamps as they were. Steps 5 and 7 narrow the window but do not close it. Do not claim otherwise.
- A process that keeps the old file open goes on writing to the old inode: step 7 skips files that `open_files` sees; a mapped file with no descriptor is not listed.
- Folder modification dates change. Backup and sync tools may copy the file again.

## Tests before review (High)

Only in temporary APFS folders the test makes: contents equal after the swap; every metadata item kept; private size drops; each skip reason; a failure at every step leaves the original intact; cancel; a copy edited between compare and swap survives; `ENOSPC`; two hard links; a locked file. No test touches real user data. The first real run is the maintainer's own.

## Sources

- Hyperspace documentation: https://hypercritical.co/hyperspace (same idea; re-checks before replacing, refuses when metadata cannot be kept, snapshots delay freed space)
- `clonefile(2)`: https://keith.github.io/xcode-man-pages/clonefile.2.html
- fclones `reflink.rs` (MIT): moves the original aside, clones, restores xattrs and dates. Do not copy its order: the path is empty for a moment.
