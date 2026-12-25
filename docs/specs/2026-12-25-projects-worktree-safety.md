# Projects never takes a worktree by surprise

Started: 2026-12-25 · Owner: maintainer · Repos: `mxrsv/tinysift`

## Goal

A person who clicks Clean in Projects loses build output and nothing else. Moving a worktree, a whole folder with code, is a decision of its
own: ticked by itself, asked by itself, written down before it happens, and named again before the Trash is emptied.

- Demand evidence: a test build moved worktrees whose owner did not know they were ticked (owner, 2026-12-25: they were shown "collapsed").
  A project's tick took every worktree that could move, and a closed project hides its worktrees. Nothing recorded what had moved, and
  emptying the Trash was the next button offered.
- Pre-build test: the owner approved a picture of every screen below before any code (2026-12-25).
- Post-ship check: the feature stays behind its switch. Before it is turned on for a release, the owner moves one worktree made for the
  purpose, finds it in Clean History, and sees it named by Empty Trash.

## Scope

The Projects sheet, core's worktree lock and move, Clean History, and every Empty Trash confirmation in the app. All of it is behind
`DevFlag.agentWorktrees` ([`DevFlags.swift`](../../macos/Sources/Tiny/DevFlags.swift)), off in a distribution build.

Out of scope: putting a worktree back from the Trash as a working worktree, the CLI, and the Agents card, which no build draws.

## Behavior

1. **A project's tick takes its build folders only.** No tick on a closed row reaches what the row hides. A closed, ticked row says so:
   `node_modules only · 0 of 15 worktrees`. An open project has two parts, `Build folders` and `Worktrees: whole folders with code, ticked
   one by one`; `Show N more` says `none selected`, and a ticked worktree is never behind it.
2. **Core locks a worktree somebody may be using.** On top of the locks it had, one is locked while a program runs from inside it
   (`TinySift RC3 is open`) or when it was used in the last 7 days (`Used today`). What core cannot read locks it too, and so do a rebase,
   merge or bisect under way and a populated submodule: git keeps those in the folder the prune deletes. The checks
   run for the list and again right before the move ([`status.rs`](../../crates/tiny-core/src/worktrees/status.rs)).
3. **Two actions, two buttons, two confirmations.** Clean takes build output and never a ticked worktree. `Move 2 Worktrees…` takes ticked
   worktrees and never build output. Neither starts the other. After a Clean a project with no folder left keeps its row while a worktree
   under it can be ticked, so a ticked one can still move.
4. **The move's confirmation names every folder**, with its branch (or commit when on none), its size and the files in it that git ignores
   and no build brings back, such as `.env` ([`ignored.rs`](../../crates/tiny-core/src/worktrees/ignored.rs)). When git cannot say, the
   dialog says it could not check.
5. **Core writes a worktree down before it moves it**: path, repository, branch, commit, size and ignored files
   ([`history.rs`](../../crates/tiny-core/src/worktrees/history.rs)). When the line cannot be written, the worktree stays. This comes before
   `git worktree prune`, after which git no longer knows the branch belonged to that folder.
6. **Clean History** lists the last 20 runs of the Projects sheet, by day. A move opens on each folder: branch, commit, ignored files, and
   whether it is still in the Trash. Core keeps an older move while one of its worktrees may still be in the Trash.
7. **After a move the line offers Clean History, never Empty Trash.**
8. **Every Empty Trash confirmation names the worktrees that would go for good**, whichever screen asked, with `Show in Trash` for each
   ([`CleanHistory.naming`](../../macos/Sources/Tiny/CleanHistory.swift)). One TinySift cannot look for is named as `May be in the Trash`. A
   history that cannot be read is said, not passed over.

## Decisions

- D1. The 7 days are a guess at how long a person may come back to a branch, chosen because no lock covered a worktree used the day before.
  The owner saw the lock in the approved picture.
- D2. Last use is the newest of git's own files for the worktree and its top-level entries. A deeper edit alone does not move it, but an
  uncommitted edit locks the worktree anyway.
- D3. Clean History is one small owner-only JSON file beside TinySift's others. While it cannot be read no worktree moves and
  nothing is written: a new file would hide which worktrees are in the Trash.
- D4. The history says where a folder went; it does not offer Put Back. The move prunes git's record, so a folder dragged out of the Trash
  is a copy of the files, not a worktree. The branch and commit are what bring the code back.

## Known limits

- A Trash emptied in Finder is outside TinySift: nothing is asked there.
- Without Full Disk Access macOS does not let TinySift look into the Trash, so a worktree emptied since can still read `May be in the
  Trash`, in the dialog too. It errs towards naming one too many.
- A folder of build output that git ignores whole (`dist/`, `out/`) is taken for rebuildable, whatever was put in it by hand.
- A tracked file hidden from git with `skip-worktree` or `assume-unchanged` is not seen as changed.
- Commits left behind on a worktree with no branch are found only in its own reflog, which the prune deletes, as `git worktree remove` does.
- Projects are found by their build output, so a new scan does not list the worktrees of a project that has none left.
- A repository made with `git init` inside a folder the worktree tracks is not found, so its history is not named. One git takes as a
  submodule, or as untracked, is.
- An editor that only has the folder open is not seen as using it; the 7 days cover most of that.
- Worktrees moved before this change are in no history.

## Checks

- Rust: the tests beside `status.rs`, `trash.rs`, `history.rs`, `ignored.rs` and the FFI's `worktrees` module.
- Swift: `ProjectsWorktreeTests`, `ProjectsCleanCopyTests`, `BoardProjectsSheetTests`, `CleanHistoryTests`.
- Scenes: `board-projects`, `board-projects-move`, `board-projects-moved`, `board-projects-empty-trash`, `board-clean-history`.
