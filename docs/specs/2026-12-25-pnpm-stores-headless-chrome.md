# Smart Clean finds every pnpm store and what headless Chrome left

Started: 2026-12-25 · Owner: maintainer · Repos: `mxrsv/tinysift`

## Goal

A person with more than one pnpm, or with tools that run Chrome without a window, sees those caches in Smart Clean and can clean them, or
sees why not.

- Demand evidence: the owner asked for cleans that free more (2026-12-24) and for rules read from other cleaners' code, not from one Mac
  (2026-12-25). No outside report is linked.
- Pre-build test: pnpm 10.11, 11.29 and 12.18 run on Linux; each names its own store, and 12.18's prune kept a globally installed package
  that still ran.
- Post-ship check: over the owner's next five Smart Cleans, a globally installed pnpm package still runs and each project still installs.
  One broken install stops the feature for review.

## Today

| What happens | Where |
| --- | --- |
| Only the store of the pnpm found first is listed; a store of another format grows unseen | `PnpmStore` in [`dev_caches.rs`](../../crates/tiny-core/src/clean/providers/dev_caches.rs) |
| In Trash mode a pnpm store moves to the Trash whole, although global installs link into a `v11` store | [`trash_plan.rs`](../../crates/tiny-core/src/clean/trash_plan.rs) |
| Headless Chrome's profiles are part of `Google`, so an open Chrome holds them | [`user_caches.rs`](../../crates/tiny-core/src/clean/providers/user_caches.rs) |

## Out of scope

- `sift`: it keeps the one store of the pnpm on the shell's path. Only the app sets the two options.
- Deleting a store's folder, and downloading a pnpm to prune one.
- Headless runs of Chromium, Edge or Brave, and anything in `Application Support`.

## Decisions

| ID | Decision | Check |
| --- | --- | --- |
| D1 | Build the approved picture (owner, 2026-12-25), on its own branch and off in a release. | AC1 to AC7 |
| D2 | A store is only ever pruned, by an installed pnpm that names it as its own (approved with the picture). | AC1, AC2 |
| D3 | What cannot be cleaned safely is listed with why and its size, outside every total (approved with the picture). | AC4, AC6 |

## Behavior

1. **Stores.** Package Caches lists each store: `pnpm store v11`, `pnpm removes what no project uses · with pnpm 12.18`, `up to` its size.
   It is ticked by pnpm's usual rule and pruned in either delete mode. In Trash mode it starts unticked, as every item with no Trash route does.
2. **Finding a pnpm.** The one the app already uses is asked first, then the newest of each major version in Corepack's, pnpm's own and
   mise's folders, then the usual install paths. Asking stops once every store on disk has an owner
   ([`pnpm_stores.rs`](../../crates/tiny-core/src/clean/providers/pnpm_stores.rs)).
3. **Locked stores.** `No installed pnpm can clean it`; or `Connect <drive> first: a project there uses it`, because a prune forgets a
   project whose folder it cannot see. Also locked, with `TinySift couldn’t check that it is safe to clean`: a project the store lists that
   cannot be read, a pnpm 10 store with `links` in use (its early releases record no project), and a pnpm that failed to answer.
4. **Headless Chrome.** `Headless Chrome leftovers` is an item of its own in App Caches, offered while Chrome is open. It is locked while a
   Chrome runs with `--headless`, or `chrome-headless-shell` runs, and while any file in it changed in the last 24 hours
   ([`headless_chrome.rs`](../../crates/tiny-core/src/clean/providers/headless_chrome.rs)).
5. **Around a store.** App Caches never offers a folder that holds a store, locked or not: the store is cut out of it,
   whether a pnpm names it or only its shape (`v11/files/0a`) shows it.
6. **Before acting**, core repeats the checks: pnpm is not running, no drive is missing, a pnpm still names the store; no headless Chrome,
   nothing recent.
7. **A locked line** is always visible under its group, has nothing to press, and is dropped when a Kept rule covers it. A group that holds
   only locked caches is still listed, with its box off.

## Agent's choices, open to the owner

| ID | Choice | Why |
| --- | --- | --- |
| A1 | One `DevFlag`, `toolLeftovers`, for both. | They were approved in one picture. Deleted 2026-12-28, on for release. |
| A2 | Locked lines are always visible, not only when the group is open. | A reason hidden behind a closed group is not told. |
| A3 | A headless item's line also says where Clean sends it and when it changed. | App Caches' other rows do ([`CleanReviewPanesModel`](../../macos/Sources/Tiny/CleanReviewPanesModel.swift)). |

## Known limits

- `pnpm store prune` also clears pnpm's metadata cache and, from pnpm 12, pinned releases, Python environments and Cargo crates it no longer
  uses. The row's words name only the packages.
- pnpm runs once more per store for its version, so a scan with two stores starts about four short pnpm runs. Each takes 0.01 to 0.2 s
  (one Mac, 2026-12-28).
- A store found now is measured now. On that Mac the scan went from 1.1 to 4.2 s (`sift`'s dry run, median of five), because the store it had
  missed, 810 MB, holds 127,000 files. Measuring it beside the other categories would hide most of that; it is not done here.
- A store in the caches that no pnpm names is searched for in `~/Library/Caches`, in each folder there, and in a folder below one named
  `store` or `*pnpm*`. One deeper than that stays part of its App Caches folder.

## Acceptance criteria

1. Core test: two stores and two pnpms give two items, each pruned by its own; a pnpm that names another store prunes nothing.
2. Core test: with the option on, no delete mode has a Trash route for a store.
3. Core test: with Chrome open, the headless folder is offered and Chrome's own cache stays held.
4. Core and FFI tests: each lock reason is reported with a size, and a locked cache is no candidate and in no total.
5. App logic test: the options are set only by Smart Clean's own scan.
6. App logic test: a locked cache shows in its group with its words and changes no figure, also when it is all the scan found.
7. Scene `board-review-locked`; then the owner's eye on the running app.

## Status

- 2026-12-25: picture approved. Core, FFI and the app written behind `toolLeftovers`, off for release. Nothing has run on macOS yet.
- 2026-12-28: on for release (the owner's choice, after 0.17.3): the switch is deleted. Remaining: one real `pnpm store prune` through the
  app on a Mac, and the owner's eye on the running app.
