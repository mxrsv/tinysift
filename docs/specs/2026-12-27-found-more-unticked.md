# Smart Clean shows everything it found, and what of it is ready to clean

Started: 2026-12-27 · Owner: maintainer · Repos: `mxrsv/tinysift`

## Goal

A person who scans sees how much their Mac holds that TinySift can clean, not only the part it would clean without asking. What needs a look
is listed beside the rest and stays unticked.

- Demand evidence: the owner asked for a scan that finds more without ticking it, because the size found is what people share and compare
  (2026-12-27). No outside report is linked.
- Pre-build test: a read-only scan on one Mac against another cleaner's; the owner has the figures.
- Post-ship check: over the owner's next five Smart Cleans, nothing under `Also found` is cleaned without a tick of its own. One that is stops
  the feature.

## Today

| What happens | Where |
| --- | --- |
| A simulator system in use is not listed | `simulator-runtimes` in [`simulator_runtimes.rs`](../../crates/tiny-core/src/clean/providers/simulator_runtimes.rs) |
| Caches no app claims are listed in App Caches and in no figure | `CleanState.leavingUnclaimed` |
| What `npx` downloaded is left out, with no word of it | [`never_cache.rs`](../../crates/tiny-core/src/clean/providers/never_cache.rs) |
| What open apps hold is said only in Clean's confirmation | [spec 2026-12-25-held-app-caches](2026-12-25-held-app-caches.md), D6 |
| A pnpm store counts whole and starts ticked, though a prune may free nothing | `pnpm` in [`CleanCatalog`](../../macos/Sources/Tiny/CleanCatalog.swift) |

## Out of scope

- Anything TinySift cannot clean: system logs, `/tmp`, the administrator's simulator cache.
- Sizes other sheets count: Projects, Large Files, Duplicates.
- `ms-playwright-mcp`: it holds cookies and logins, and is never listed.
- `sift`, which lists npx packages only when the category is named.
- The website's figure.

## Decisions

| ID | Decision | Check |
| --- | --- | --- |
| D1 | Build the approved picture (owner, 2026-12-27) on its own branch, off in a release until the owner says it is on (on since 2026-12-29). | AC1 to AC8 |
| D2 | Find more, tick no more than today (owner, 2026-12-27). | AC2 |
| D3 | The total holds only what TinySift can clean, each folder once; a size its tool decides under stays outside it (approved with the picture). | AC3, AC5 |
| D4 | Open apps are one line in the list, left alone, their Quit behind `Show` (approved with the picture). Amends held-app-caches D2 and D6. | AC3 |

## Behavior

1. **Tile.** `24.9 GB found` over `2.8 GB ready to clean · just now`. The bar's solid part is what is ticked; the faded parts are the rest.
   With nothing ticked the line is `Review and clean`, as before.
2. **Sheet.** `Ready to clean` holds the groups a scan ticks something of, with their total; `Also found, not selected` holds the others, with
   theirs. A group never changes section under a click. Once something in the second is ticked its title is `Also found`. When everything
   found is ready there is one list and no heading.
3. **The added groups**, none ticked by a scan:
   - `Simulators`: every simulator system Xcode can download again, those simulators use included while none of them runs. One nothing uses that
     was installed over 90 days ago stays ticked, as before, and is kept if a simulator started using it since the scan. One used lately by
     something TinySift cannot see (another device set) is not listed.
   - `Caches of unknown apps`: what App Caches lists and no installed app claims.
   - `Packages npx downloaded`: each folder by its packages' names. A folder a process runs from is listed as locked.
   - `Unused pnpm packages`: `up to` its size, last, and in the total only once ticked.
   - `Caches of open apps`: one line with no box. `Show` lists each app with its `Quit…`.
4. **Clean** takes the ticks and nothing else. Its confirmation says that simulators which use a deleted system stop working until Xcode
   downloads it again.
5. **After a relaunch** the kept scan has the same total, open apps' caches included.

## Agent's choices, open to the owner

| ID | Choice | Why |
| --- | --- | --- |
| A1 | Unavailable simulators are no longer ticked by a scan. | Deleting a system in use makes its simulators unavailable, so the next scan would tick them, and their apps' data, for deletion. |
| A2 | `Xcode & Simulators` keeps its name beside `Simulators`. | It still holds the simulators' caches and unavailable devices. |
| A3 | Select all leaves the added groups alone, and no group's box ticks an unavailable simulator: each needs a tick of its own. | A tick here was not to be made for the person (D2); an unavailable simulator's apps' data goes with it. |
| A7 | Replaces A3 for the box of `Xcode & Simulators` (owner, 2027-01-01): pressed while the group is open with nothing ticked, it ticks every unavailable simulator and lists them all. Closed, it opens the group when they are all it holds. Select all still leaves them alone. | A box that only opened the group read as broken. |
| A6 | The `Simulators` box takes only the systems nothing uses while the group holds both kinds; with systems in use alone it takes them. | Otherwise unticking and ticking the box again would add systems in use to the one the scan ticked. |
| A5 | npx packages go to the Trash in either delete mode. | Some keep data beside their code, such as an MCP server's memory file, and no download brings it back. |
| A4 | A scan with open apps' caches and nothing else says it found nothing to clean. | Nothing there can be ticked. |

## Known limits

- An npx tool that renames its process may be offered while it runs. It waits for a tick and goes to the Trash.
- An `.npm` folder that is a link is listed but refused when cleaned.
- With only an unticked pnpm store and open apps' caches left, a relaunch says there is nothing to clean until the next scan.
- Clearing with Select all and pressing it again does not tick a simulator system the scan had ticked.
- A simulator system's size is `simctl`'s, the most deleting it frees; the total counts it as is.

## Acceptance criteria

1. Core and FFI tests: systems in use and npx packages are listed only when asked for, and only as Review; a system whose simulator runs is not
   offered, nor deleted; one listed as unused and used since is kept; an npx folder a process runs from is locked.
2. App logic test: a scan ticks what it ticked before, less the pnpm store and unavailable simulators.
3. App logic test: both sections, their totals and order, open apps once.
4. App logic test: a tick moves no row and no group.
5. App logic test: the pnpm store joins the total only once ticked; the bar's parts add up to the total.
6. App logic test: a kept scan has the same total.
7. App logic test: only Smart Clean's scans ask for systems in use and npx packages.
8. Scenes `board-review-found-more` and `board-review-found-more-open`; then the owner's eye on the running app.

## Status

- 2026-12-27: picture approved. Core, FFI and the app written behind `foundMore`, off for release. Written without a macOS toolchain, so the app
  is not compiled there. Native checks: not run.
- 2026-12-29: on for release, in 0.17.6 (owner). `DevFlag.foundMore`, its switch, the one-figure tile and the old groups are deleted.
