# Duplicates

The desktop app's [**Duplicates** page](../../macos/Sources/Tiny/LookDuplicatesPage.swift) finds files with identical contents in your home folder, or in one folder of it, and moves
the extra copies to the Trash. One copy of each group always stays. It is listed in development builds only for now
([desktop guide](desktop.md#duplicates-development-builds)). Nothing is scanned until you press **Find Duplicates**, and nothing
moves until you tick a group and confirm.

## What it finds

- Files of 1 MB and up whose bytes are identical: same size, same partial hash, then the same full hash. Never by name or date.
  Rules: [Duplicates contract](../internals/clean.md#duplicates).
- Hard links of one file are one copy, and moving it takes every link. An APFS clone of the copy that stays shares its space, so
  it is listed but cannot be ticked; two clones of each other free one copy's size only when both go, so they tick together.
  A group where no copy can free anything is not listed; the foot of the list counts such groups.
- Each group shows how many files it has and what moving its extra copies frees once the Trash is emptied. A figure the
  volume could not vouch for reads `up to`.

## What it never looks inside

Apps, frameworks and plug-ins; packages; the Photos, Music and TV libraries and other app libraries; `~/Library`; hidden files
and folders; any folder holding a `.git` (the whole project); build output; virtual machines and disk image bundles; other
volumes; files kept only in iCloud; symbolic links; anything `.tinyignore` names. Folders macOS would not let it read are named
in the toolbar (**Some folders couldn't be read**, with **Review Permissions**), and an empty result then says it covers only what
could be read.

## Which copy stays (rule K1)

Every group has one keeper ([rule K1](../../crates/tiny-core/src/clean/duplicates/keeper.rs)) before you tick anything, with the reason shown on its row. The first rule that tells the copies apart
decides:

1. A copy outside `Downloads`, `Desktop` and a folder named like a copy (`Copy`, `Backup`, `Old`) beats one inside.
2. The oldest creation date.
3. The shortest path.
4. Path order.

The reason reads `not in Downloads, Desktop or a backup folder`, `oldest copy`, `shortest path` or `first by path`. In a group's
window (**›** or Return on its row) you can mark another copy **Keep**; the reason then reads `your pick`, and the old keeper
stays unticked until you tick it.

## Moving and Undo

- A click on a row ticks every copy of the group but the keeper; inside the group's window each copy has its own tick.
  **Select all** ticks every group the kind chip shows. The hero, the strip and **Move … to Trash…** add up the same ticked copies.
- The confirmation counts the copies and the size and lists the copies that stay (five, then `and N more`), and how many are the
  ones TinySift suggested.
- Each copy moves only if the copy that stays is still there and unchanged; if it moved or changed, every copy of that group
  stays, and the done view marks the group and says why. **Stop** finishes the file in flight and moves nothing more.
- **Undo** in the notice ([state](../../macos/Sources/Tiny/DuplicatesState.swift)) puts back every copy the last move took, until the next scan. The space comes back once the Trash is
  emptied.
