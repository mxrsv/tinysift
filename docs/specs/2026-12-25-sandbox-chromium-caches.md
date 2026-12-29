# Smart Clean takes the caches of sandboxed and Chromium-based apps

Started: 2026-12-25 · Owner: maintainer · Repos: `mxrsv/tinysift` · Status: picture approved 2026-12-25; on for release after 0.17.3 (owner, 2026-12-28)

## Goal

A person's Smart Clean also finds what apps keep in their own containers and in the web profiles inside their data folders, with the same
rules as today: nothing from an open app, nothing that is not a cache, and no scan that is noticeably slower.

- Demand evidence: the owner asked for cleans that free more, with rules taken from other tools' code rather than from one Mac
  (2026-12-24, 2026-12-25).
- Pre-build test: step 0 under Build. It can end the sandbox part.
- Post-ship check: over the owner's next five Smart Cleans, each app cleaned opens signed in and with its documents. One lost login,
  document or draft stops the feature.

## Today

| What | Where |
| --- | --- |
| Sandboxed apps: only Netflix and Music, by name | `STREAMING_PATHS` in `providers/streaming_caches.rs` |
| Chromium-based apps: only the folders directly under `~/Library/Application Support/<App>` | `offered_caches` in `providers/electron_app_caches.rs` |
| Offline copies: browsers (`browser-offline-data`, never ticked) and Slack (`chat-caches`, ticked) | `providers/browser_offline_data.rs`, `providers/chat_caches.rs` |

## What other tools do

Read, never run. Commits: Mole `d9e6407`, PureMac `aab76cf`, ClearDisk `fb5429c`, TidyDisk `b6db4f7`.

| Part | Sources | What we take from them |
| --- | --- | --- |
| 1. App containers | Mole, PureMac, ClearDisk; [Apple](https://developer.apple.com/library/archive/documentation/FileManagement/Conceptual/FileSystemProgrammingGuide/FileSystemOverview/FileSystemOverview.html): an app must be able to re-create `Library/Caches` | Mole's skip list and per-entry removal; PureMac's refusal of a symlinked `Data` or `Library`. ClearDisk warns that some apps misuse the folder and never ticks an app it does not know |
| 2. Group containers | Mole, PureMac | Skip every Apple group |
| 3. Nested Chromium caches | Mole (Notion, Figma, Lark, Postman), ClearDisk (Codex) | Where profiles sit |
| 4. Offline copies | Mole, TidyDisk | `CacheStorage` only, never `ScriptCache` or `Database` |

## Scope

| Part | Paths | Category | Group on the sheet | Ticked |
| --- | --- | --- | --- | --- |
| 1 | entries of `~/Library/Containers/<id>/Data/Library/Caches` | `sandbox-caches` (new) | App Caches | Yes |
| 2 | entries of `~/Library/Group Containers/<id>/Library/Caches` | `group-caches` (new) | Shared App Caches (new) | No |
| 3 | the existing Chromium allow-list, inside a nested profile | `electron-app-caches` (extended) | App Caches | Yes |
| 4 | `Service Worker/CacheStorage` in an app's folder or nested profile | `app-offline-data` (new) | Offline App Data (new), Trash only | No |

Out of scope: `Data/tmp`; caches an app keeps under `Data/Documents` (WeChat, WeCom: one source); web profiles inside a container;
Edge WebView2 profiles (no source read); Safari and every other browser (their own work); containers of removed apps (Leftovers).
Slack's `CacheStorage` stays where it is.

## Rules

### Never offered

- Any container or group whose name is, or after `group.` or a team prefix starts with, `com.apple.`.
- Password managers, input methods, VPN and proxy tools. Mole's lists are the start; each entry gets a test.
- Cloud drives (Dropbox, OneDrive, Google Drive, Box, Nextcloud): a cache there may hold a file not yet uploaded.
- Docker's container, which `docker` owns, and every path another category lists.
- Inside a cache folder: `com.apple.*`, the names in `APPLE_FOLDERS` (CloudKit among them) and everything in `never_cache.rs`.
- Beside a Chromium cache: cookies, `Local Storage`, `IndexedDB`, `Session Storage`, `Preferences`, `ScriptCache`, `Database`.

### Part 1

1. The app is known: the container's name, or the longest identifier it extends (an extension's), is an installed app's bundle
   identifier. Otherwise nothing is offered; an app that is gone belongs to Leftovers.
2. Each entry of `Caches` is an item and the folder itself stays, because the app may expect it. The sheet shows one row per app
   ([`SandboxAndWebCaches`](../../macos/Sources/Tiny/SandboxAndWebCaches.swift)); an app with several parts offers no `Always keep…` there.
3. Every folder from the container down to the entry is a real folder, checked at scan and again before removal.
4. An open app's entries go to `note_held`, so its line and `Quit…` appear as in the held-caches spec. Open means a process runs from
   its bundle, an extension included, or holds a file inside its container.

### Part 2

A group is shared, so no single app owns it. It is offered only when no running process holds a file inside it and no running app's
identifier shares the vendor's first two labels. A group whose vendor cannot be read is left out.

### Part 3

1. Where a nested profile may be, and nowhere else: `Partitions/*`, `Default`, `Profile *`; `DesktopProfile/v*` for Figma;
   `aha/users/*/profile_explorer` and `iron/users/*/profile_main` for Lark and Feishu. No open-ended walk.
2. The proof is today's: one of `CHROMIUM_CACHES` in that same folder. `Cache` is offered only beside it.
3. The app's three "in use" checks stay and cover every profile under it.

### Part 4

Never ticked and only to the Trash, as `browser-offline-data`: it can hold a page saved to read offline. The proof is part 3's.

## Permission

macOS protects other apps' containers, and since macOS 15 group containers too; reading one without access
[makes macOS ask the person](https://developer.apple.com/documentation/xcode/protecting-local-app-data-using-containers).

- Core opens nothing under `Containers` or `Group Containers` for parts 1 and 2 unless the caller passes `app_containers`. The app passes
  it only while Full Disk Access reads as observed, as the Leftovers scan does.
- Without it, App Caches carries one line, `Sandboxed apps were not scanned`, with `Allow Full Disk Access`. No size is guessed. Parts 3
  and 4 need no new access.
- A group that offers nothing because its apps were left out never reads `Nothing found`. An open app is held under its own name, and one
  that could not be read or checked is named in the sheet's warning row (`Could not check Lark and Notion`).
- `sift clean` reads the two categories only when `--category` names them, so a plain run never makes macOS ask for the terminal.

## Scan time

A scan of the three unmerged parts together took a median of 26 s against 6 s for `main` (2026-12-25, three runs each). Most of the
difference is build output, which speed work owns. This feature must not add to the problem.

**Budget: at most 1 s more on the median of three scans, with the switch on against off, on the same Mac and commit.** Over that, it
does not merge. This is a target; nothing has been measured yet.

To check on a Mac before the release that turns this on: this budget, and step 0 under Build.

| Cost | Rule |
| --- | --- |
| Walking containers | List one level, then `lstat` one fixed path in each. Documents and virtual machines in a container are never walked |
| Finding owners | One batched Spotlight query for parts 1 and 2 together, never one per app |
| Asking what runs | One pass over the process table and one over open files, shared by the four parts. No `pgrep` per app |
| Measuring | On the four sizing threads the other providers use. If the budget below is missed, on a thread beside the other categories, as held caches are |
| Growth | The number of external commands is the same for 10 and 600 containers (AC8) |

The feature is not turned on for release while a full Smart Clean scan is over the target set by the speed work (13 s proposed, not
yet agreed by the owner).

## Agent's choices, open to the owner

| ID | Choice | Why |
| --- | --- | --- |
| A1 | One switch, `sandboxAndWebCaches`, for all four parts, off in a release until the owner said yes on 2026-12-28; deleted then | They share two groups and one line |
| A2 | Core's nested profiles and new categories run only when the caller asks | A plain `sift clean` finds exactly what it did |
| A3 | Parts 1 and 3 join App Caches; 2 and 4 get their own groups | One group, one consequence |
| A4 | Part 2 is not ticked although two tools clean it | No single app can be asked to quit |

## Build

0. **Can we remove it?** On the Mac, a small sandboxed app made for the test fills its own `Caches`. TinySift Dev, with Full Disk Access,
   moves one entry to the Trash and deletes another; the app then opens and writes again. If macOS refuses, parts 1 and 2 stop and the
   owner hears it. No real app's data is used.
1. Core: part 3, then part 4. Neither needs step 0.
2. Core: part 1, then part 2, with `app_containers`.
3. FFI and app: the option, the groups, the line, scenes.
4. Measure the scan time. Review level High, since it decides what is deleted.

Code starts from PR 285, which has the held lines, once the picture is approved. Nothing goes into 0.17.

## Acceptance criteria

1. One core test per "never offered" rule, with user data beside a cache.
2. Part 1: an installed app's entries are offered, an unknown app's are not, and the `Caches` folder survives.
3. A symlink at any level offers nothing, and one swapped in after the scan is refused at removal.
4. An open app's folders are held with its process and are no item. A failed process read refuses the removal.
5. Without `app_containers`, a test that fails on any open under the two folders passes.
6. Part 3: a profile with no Chromium folder offers nothing, and neither does one outside the listed places.
7. No path is offered by two categories.
8. A fixture home with 10 containers and one with 600 run the same number of external commands.
9. Parts 2 and 4 are never ticked by a scan; part 4 has no permanent route.
10. Scenes for the four states of the picture, then the owner's eye on the running app.
