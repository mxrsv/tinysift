# Cleaning caches

`sift clean` finds caches and leftovers you can remove, shows how much space each category
takes, lets you pick, and asks what to do before touching anything. It needs macOS. The
[desktop app](https://tinysift.app/docs?ref=github) lists the same categories with its own review
and consent steps.

```bash
sift clean                              # picker → plan → action menu
sift clean --dry-run                    # show the plan and exit
sift clean --include-review             # also list categories worth a look first
sift clean --include-destructive        # also list the permanent ones
sift clean --review-paths               # untick individual paths before acting
sift clean --category node-modules      # only this category (repeatable)
sift clean --category trash --hard      # Hard delete preselected: empties the Trash
```

Run `--dry-run` first on a new machine.

## Categories

67 categories in three families. Each has a risk level that decides whether you see it by
default.

**Dev caches** — `cargo`, `npm`, `npx-packages`, `pnpm`, `yarn`, `uv`, `bun-cache`, `pip-cache`, `puppeteer`,
`playwright`, `cypress`, `huggingface`, `lmstudio-models`, `ollama-models`, `codex-runtimes`, `codex-releases`,
`agent-releases`, `agent-transcripts`, `agent-logs`, `node-modules`, `python-caches`,
`rust-targets`, `build-folders`, `gradle-maven`, `jetbrains`, `vscode`, `ios-simulators`,
`simulator-devices`, `system-simulator-caches`, `simulator-runtimes`,
`simulator-runtime-images`, `android-sdk`, `go-cache`, `dev-tool-caches`, `conda-cache`, `nvm-versions`, `rustup-toolchains`, `homebrew`, `docker`, `docker-volumes`,
`xcode-derived`, `xcode-archives`, `xcode-devicesupport`, `xcode-previews`, `xcode-caches`.

**User storage** — `downloads-old`, `screenshots-old`, `mail-attachments`, `device-updates`,
`streaming-caches`, `chat-caches`, `browser-caches`, `browser-offline-data`, `browser-profiles`.

**System leftovers** — `user-logs`, `user-caches`, `electron-app-caches`, `app-offline-data`, `sandbox-caches`, `group-caches`, `trash`, `quarantine`, `crash-reports`,
`app-orphans`, `time-machine-local`, `font-quicklook-caches`, `macos-installers`.

| Risk        | Shown                        | Categories                                                                                      |
| ----------- | ---------------------------- | ----------------------------------------------------------------------------------------------- |
| Safe        | always, already ticked       | `user-logs`, `crash-reports`, `font-quicklook-caches`, `xcode-derived`, `xcode-previews`, `puppeteer`, `playwright`, `cypress`, `agent-logs` |
| Review      | with `--include-review`      | everything else                                                                                 |
| Destructive | with `--include-destructive` | `trash`, `time-machine-local`, `docker-volumes`                                                 |

Naming a category with `--category` shows it whatever its risk; the `--include-*` flags are
then ignored. `system-simulator-caches` is Safe but needs administrator rights, which `sift`
never asks for: plain `sift clean` leaves it out, and naming it lists it and then refuses it.
The [desktop app](https://tinysift.app/docs?ref=github) only shows its size: macOS refuses
to let an app delete it, even after an administrator's password.

`app-offline-data`, `npx-packages`, `sandbox-caches` and `group-caches` are listed only when you name them. The last two read
other apps' containers, so macOS may ask whether your terminal may access data from other apps. The desktop app lists `app-offline-data`, and
the last two only while it has Full Disk Access.

## Choosing what to clean

1. **Pick categories.** Grouped by family, with Safe ones already ticked; Space toggles,
   Enter confirms.
2. **Read the plan.** The paths that would be removed, with sizes.
3. **Choose an action:**
   - **Move to Trash (recoverable)** — the default. When part of your selection has no Trash (see [Safety](#safety)), the line
     names what is deleted for good instead. When nothing in it can move to the Trash, the line is not there and the menu starts on Dry-run.
   - **Dry-run (no changes)** — stop here.
   - **Review paths (drill-down)** — untick individual paths, then come back to this menu.
   - **Hard delete (NOT recoverable)** — asks you to confirm once more.
   - **Cancel**.

At the end `sift` prints how many paths it removed and lists any it could not.

Unticking a path keeps it, its contents, and any selected parent folder that would carry it
along. Those overlapping selections are retained and explained in the final report by the
[CLI executor](../../crates/tiny-core/src/clean/execute.rs).

## What is found

- `--idle-days N` (default 30, must be above 0) — `node-modules`, `rust-targets`,
  `build-folders` and the
  virtualenvs in `python-caches` are listed only for projects with no manifest edit, commit
  or uncommitted change in `N` days. Inside git the commit and the changes are the whole
  repository's: `ios/Pods` serves the app beside it, however long `ios/` went untouched. `downloads-old` lists files directly in `~/Downloads`
  neither modified nor opened for `N` days, `screenshots-old` lists screenshots not modified
  for `N` days, and `android-sdk` uses it for emulator system images.
- Project caches are searched under `~/Documents`, `~/Projects`, `~/Code`, `~/Developer`,
  `~/Workspace` and `~/go/src`, where coding agents keep copies of a project (`~/scratch`,
  `~/conductor/workspaces`, `~/orca/workspaces`, `~/.codex/worktrees`, `~/.superset/worktrees`, `~/.t3/worktrees`,
  `~/.claude/worktrees` and `~/.cursor/worktrees`), and in any other folder of your home that holds a project at
  most three folders deep. Hidden folders, `~/Desktop`, `~/Downloads`, macOS's own folders, cloud folders such as Dropbox or
  OneDrive, and SDKs such as Flutter or Conda are not searched
  ([`dev_search_roots`](../../crates/tiny-core/src/clean/providers/project_roots.rs)). A root that is a
  symlink, or is reached through a symlinked folder in your home folder, is not searched: Clean
  could not move what it found there. Nothing inside a `node_modules` folder is listed on its own: `python-caches`
  and `rust-targets` do not look inside one, and `node-modules` lists it whole
  ([`is_node_modules`](../../crates/tiny-core/src/clean/providers/mod.rs)). No project cache is
  looked for inside a repository's `.git` folder
  ([`project_walk.rs`](../../crates/tiny-core/src/clean/providers/project_walk.rs)). The search
  needs only folders, so a folder it can list but not open counts as not fully read for each
  subfolder it lists, never for its files: one that lists files only holds no project cache to
  miss ([`read_kinds`](../../crates/tiny-core/src/clean/fs_safe.rs)).
- `build-folders` lists a folder only when its project or its tool proves it is generated
  ([`build_folders.rs`](../../crates/tiny-core/src/clean/providers/build_folders.rs)):
  - JavaScript: `.next`, `.turbo`, `.nuxt`, `.svelte-kit`, `.angular`, `.parcel-cache`, `.astro`, `.output`, `.vite`,
    `.docusaurus`, `storybook-static`, `coverage`, and `build` or `dist` when `package.json` names it in `main`, `module`,
    `types`, `typings`, `browser`, `bin`, `exports` or `files`, or `tsconfig.json`'s `outDir` is `dist`
  - Apple: `Pods`, SwiftPM's `.build` and scratch folders, `DerivedData` inside a project
  - Python: `.pytest_cache`, `.mypy_cache`, `.ruff_cache`, `.tox`, `.nox`
  - JVM, Android and Dart: Gradle's `build`, `.gradle` and `.cxx`, `target` of Maven and sbt, Flutter's `build` and `.dart_tool`
  - .NET, C and Zig: `obj`, `bin`, `cmake-build-*`, `.zig-cache`
  - Elixir, Haskell, Elm and Clojure: `_build`, `.stack-work`, `dist-newstyle`, `elm-stuff`, `.cpcache`
  - Slow to restore, so never selected for you: Unity's `Library`, Unreal's `Intermediate` and `DerivedDataCache`, Godot's
    `.godot`, PHP's `vendor`, Elixir's `deps`, Bundler's `vendor/bundle`, Zig's `zig-out`, `.terraform`

  A `build` or `dist` folder without such proof is never listed: many projects keep sources there.
- `rust-targets` also lists a target folder of another name (`CARGO_TARGET_DIR`), known by the files cargo writes into it
  ([`is_cargo_written`](../../crates/tiny-core/src/clean/providers/rust_targets.rs)).
- Project output is also kept when a background job in `~/Library/LaunchAgents`, `/Library/LaunchAgents` or
  `/Library/LaunchDaemons` runs from it, when a command in
  `~/.local/bin`, `~/bin`, `/usr/local/bin` or `/opt/homebrew/bin` links into it (for `node_modules` and a virtualenv, into its project), and when it holds a git repository of its own
  ([`build_guards.rs`](../../crates/tiny-core/src/clean/providers/build_guards.rs)).
- A `node_modules`, `target/` or build folder that holds a file git tracks is never listed or
  removed, and neither is one whose tracked files git cannot list (for example without the
  Command Line Tools). Nor is one whose `deploy/` folder holds a Solana program keypair
  (`<program>-keypair.json`, which `anchor build` makes once and keeps as the program's id), or
  cannot be read to check for one
  ([`keypair_refusal`](../../crates/tiny-core/src/clean/providers/project_activity.rs)). In a
  Rust project `rust-targets` then lists the other folders of `target/` (`debug`, `release`, …)
  one by one and keeps `deploy/`.
- Some categories are skipped while their app is open, and `sift` tells you which app to quit:
  the Xcode categories (Xcode; `xcode-derived` also `xcodebuild`), `ios-simulators`, `simulator-devices` and
  `simulator-runtimes` (Xcode, Simulator or `xcodebuild`), `cargo` (cargo or rustc), `gradle-maven` (a Gradle daemon,
  client or wrapper, checked right before the move), `mail-attachments` (Mail), `vscode` (VS Code), `android-sdk`
  (Android Studio), `docker-volumes` (Docker Desktop), `bun-cache` (bun), `uv` (uv or uvx), `pnpm` (pnpm, including
  when Node runs it), `codex-runtimes` (ChatGPT), `codex-releases` (Codex) and
  `system-simulator-caches` (Xcode, Simulator, `xcodebuild`, `xctest`, `XCTRunner`,
  `simctl`, a booted simulator's `launchd_sim`, or any booted simulator).
- `user-caches` never offers a folder that keeps a tool's state beside its caches: `pypoetry` while it holds
  Poetry's `virtualenvs`, or `deno` while it holds Deno's `location_data` (localStorage and Deno KV)
  ([`user_caches.rs`](../../crates/tiny-core/src/clean/providers/user_caches.rs)). `gradle-maven` lists only
  Gradle's caches: Maven's `~/.m2/repository` also holds what `mvn install` put there, so it is not offered.
- `user-caches` deletes a folder for good in Permanent mode only when it knows the owner: an app Spotlight
  finds, an installed app whose own files name the folder for its downloaded updates (`<app>-updater`, electron-updater's), or a tool that fills the folder with downloads and builds only (Homebrew, Yarn, SwiftPM, pip, Deno,
  …). Any other folder goes to the Trash in every mode. Go's `go-build` and Yarn's cache are left to `go-cache`
  and `yarn` when those tools are installed, so one folder is never listed twice. It never offers `ms-playwright-mcp`, where Playwright
  MCP keeps browser profiles with their cookies and logins.
- `npm` offers only npm's package cache (`_cacache`), never `_npx`, where the packages `npx` runs live. `npx-packages` lists those, one
  folder per command you ran, and leaves out a folder that a running process uses or that changed in the last day. `npx` downloads a
  package again the next time you ask for it, but not what a tool saved in its folder, so these go to the Trash with `--hard` too.
- `npm` and `uv` also list the cache a tool left at its default place when `sift` does not find the tool: `~/.npm/_cacache`
  and `~/.cache/uv`. Without uv nothing can prune its cache, so the whole folder goes, only ever to the Trash, and `sift` refuses `--hard` for it: a virtualenv
  installed with `link-mode = "symlink"` links into it. It stays when it changed in the last day, when it holds an environment uv made for a script or a project, and when
  uv's own tag file is not in it ([`dev_caches.rs`](../../crates/tiny-core/src/clean/providers/dev_caches.rs)).
- `electron-app-caches` offers only Chromium's cache folders directly inside an app's
  `~/Library/Application Support/<App>/` (`Code Cache`, `GPUCache`, the Dawn and shader caches, `Crashpad/completed`,
  and `Cache` or `CachedData` beside one of the first), never its storage, cookies or settings, and never while the
  app runs: a live `SingletonLock`, a process holding a file in the folder, or a process of the folder's name
  ([`electron_app_caches.rs`](../../crates/tiny-core/src/clean/providers/electron_app_caches.rs)).
- `app-offline-data` offers the copies an app built on Chromium keeps to work offline (`Service Worker/CacheStorage`),
  in its data folder and in the web profiles inside it. They can hold what you saved to read offline, so they always go to the Trash
  ([`app_offline_data.rs`](../../crates/tiny-core/src/clean/providers/app_offline_data.rs)).
- `sandbox-caches` offers what an installed app keeps in `~/Library/Containers/<app>/Data/Library/Caches`, and `group-caches` what one
  developer's apps share in `~/Library/Group Containers/<group>/Library/Caches`: the entries, never the folder, never while one of those
  apps runs, and never for Apple's apps, password managers, cloud drives, VPN and proxy tools, input methods or security agents
  ([`app_containers.rs`](../../crates/tiny-core/src/clean/providers/app_containers.rs)).
- `dev-tool-caches` offers only the cache folder of each tool, never the folder of settings and installs
  around it: `~/.pub-cache/hosted` and `git` (Dart and Flutter), `~/.bundle/cache` (Bundler), `~/.composer/cache`,
  and NuGet's `~/.nuget/packages` and `~/.local/share/NuGet` caches. Terraform's plugin cache and Bazel's
  repository cache are not offered: projects link into them. `conda-cache` runs `conda clean --all --yes`,
  which removes unused packages and tarballs; conda keeps what a hard-linked environment uses
  ([`dev_tool_caches.rs`](../../crates/tiny-core/src/clean/providers/dev_tool_caches.rs)).
- `nvm-versions` offers a Node version in `~/.nvm/versions/node` that neither nvm's `default` alias,
  `~/.nvm/current`, a `.nvmrc` or `.node-version` in your home or projects, an MCP config of Claude Desktop,
  Cursor or Codex or a launch agent naming its path, nor a running process uses, with the npm packages
  installed in it; a project file naming a version it cannot resolve, or a folder or file that cannot be
  read, keeps them all. Another tool's config naming a version's full path is not looked at.
  `rustup-toolchains` offers a toolchain pinned to a version (`1.91.0-…`, a dated nightly) that neither rustup's
  default or overrides, a `rust-toolchain(.toml)` or a `Cargo.toml` `rust-version` in your home or projects, nor
  a running process
  (rust-analyzer) uses or holds a file in, and removes it with `rustup toolchain uninstall`, for good in either
  mode; `stable`, `beta` and `nightly` are never offered, and nothing is while `RUSTUP_HOME` names another rustup
  ([`toolchains.rs`](../../crates/tiny-core/src/clean/providers/toolchains.rs)).
- `xcode-devicesupport` lists each OS version's folder in the iOS, watchOS, tvOS and visionOS DeviceSupport
  folders and keeps every folder of each OS's newest version; `xcode-caches` offers Xcode's `DocumentationCache`
  and the test simulators in `~/Library/Developer/XCTestDevices`, never while Xcode, `xcodebuild`, Simulator or
  `simctl` runs. Archives are only ever moved to the Trash.
- `device-updates` offers the `.ipsw` files in `~/Library/iTunes/<device> Software Updates` not changed for a
  day; `macos-installers` offers an `Install macOS <name>.app` in `/Applications` that holds `startosinstall` and
  that you own, and only ever moves it to the Trash (the desktop app in either delete mode; `sift` refuses
  `--hard`). One owned by another user (root, after `softwareupdate --fetch-full-installer`) needs an
  administrator, so it is only reported
  ([`device_updates.rs`](../../crates/tiny-core/src/clean/providers/device_updates.rs)).
- `agent-transcripts` offers a Claude Code session (`~/.claude/projects/<project>/<session>.jsonl` and its
  `<session>/` folder) or a Codex day of sessions (`~/.codex/sessions/<year>/<month>/<day>`) only once nothing
  in it changed for 14 days, never a project Claude Code runs in or a day Codex has a session open in, and never `memory/`, settings, `CLAUDE.md`,
  skills, plugins or hooks. A transcript is the only copy of a conversation, so the desktop app always moves
  it to the Trash and `sift` refuses to hard delete one
  ([`agent_transcripts.rs`](../../crates/tiny-core/src/clean/providers/agent_transcripts.rs)). `agent-logs`
  offers Claude Code's debug logs and shell snapshots after seven days, except those since the oldest running
  session started: a session reads its snapshot for every command.
- `user-logs` lists every entry of `~/Library/Logs` except the `DiagnosticReports` folder: `crash-reports`
  lists the reports inside it, and the folder itself stays for macOS to save the next one
  ([`user_logs.rs`](../../crates/tiny-core/src/clean/providers/user_logs.rs)).
- `puppeteer` leaves out just the builds of a browser that is running (Chrome for Testing or
  `chrome-headless-shell`), and a note names it.
- `playwright` lists the browser builds in `~/Library/Caches/ms-playwright` (`chromium-1200`,
  `firefox-1497`, `webkit-2227`, `ffmpeg-1011`, ...), never its `b` session records or `.links`, and leaves
  out a build whose browser is running. Playwright's Firefox runs as `firefox`, so its builds also wait
  while Firefox runs. A build still being unpacked (no `INSTALLATION_COMPLETE` file yet) is never
  listed, and nothing is listed or moved while `npx playwright install` runs. `npx playwright install`
  downloads them again.
- `cypress` lists each version folder in `~/Library/Caches/Cypress` whose `Cypress.app` is fully
  unpacked, and nothing while Cypress runs or while `ditto`, which `npx cypress install` unpacks
  with, runs. `npx cypress install` downloads the version a project uses again.
- Both read the default folders only: a custom `PLAYWRIGHT_BROWSERS_PATH` or `CYPRESS_CACHE_FOLDER`
  is not looked at.
- `browser-caches`, `browser-offline-data`, `chat-caches`, `streaming-caches` and `user-caches` instead leave out
  just the folders of apps that are running, and a note names each app. Quit the app and run again
  to see them.
- `streaming-caches` never lists Spotify's folders: they may hold songs you downloaded for offline listening.
  Clear Spotify's cache in Spotify's own settings.
- `browser-caches` lists every profile of Safari, Chrome, Arc, Brave, Edge, Vivaldi, Opera and Firefox: a
  Chromium profile's `Cache`, `Code Cache` and `Storage` under `~/Library/Caches`, and its `Cache`, `Code Cache`
  and `GPUCache`; Safari's network cache (`WebKitCache` or `NetworkCache`) in
  `~/Library/Caches/com.apple.Safari` and in its container (without Full Disk Access macOS keeps Safari's folders
  private, and the scan says so); Firefox's `cache2`. Never cookies, logins, preferences,
  history, extensions, site storage or a service worker's scripts and registrations (`Service Worker/ScriptCache`,
  `Service Worker/Database`), which no category offers. A browser counts only when its profile list (`Local State`,
  Firefox's `profiles.ini`) can be read; otherwise `browser-caches` offers none of its folders. `user-caches`
  offers the rest of `~/Library/Caches` around what `browser-caches` offers: a vendor folder (`Google`,
  `BraveSoftware`, ...) whole when no folder in it is offered, else its other parts, such as a deleted profile's
  folder, so nothing is counted twice
  ([`browser_caches.rs`](../../crates/tiny-core/src/clean/providers/browser_caches.rs)).
- `browser-offline-data` (Offline site data) lists each Chromium profile's `Service Worker/CacheStorage`: copies
  sites keep for offline use. Sites download them again, but a page or file saved for offline reading goes with
  them, so it only moves to the Trash.

## Browser privacy in the desktop app

The desktop app's Browsers page also cleans each Chrome, Arc, Brave, Edge, Vivaldi, Opera and Firefox profile's
Privacy: cookies unused for 90 days whose site is not in the profile's history (trackers) or was not visited in
90 days, and history entries older than 90 days, with their icons, top sites and shortcuts. Cookies of a site you
visited in the last 90 days stay, so you stay signed in there. It runs only while the browser is quit;
TinySift never quits it without asking. The change is on this Mac only: a browser's sync account keeps its own copy.
Safari history is never edited. Before anything changes, a backup of the browser's files goes to the Trash;
Undo puts them back until the profile is scanned again, as long as the browser has not changed them since, and
the backup stays in the Trash after that. Under Chrome's profiles the page also shows how much Chrome's on-device AI model takes, with a
button to the Chrome setting that removes it. TinySift never removes it: Chrome would download it again. The
[internals](../internals/clean.md#browsers) list what Privacy leaves in place. `sift clean` has no Privacy step.

## Scanning in the desktop app

The desktop app can scan some categories without the rest. A scan replaces the results of the
categories it covers and leaves every other category's results, and a plan already built from
them, as they were. A scan that is stopped or fails changes nothing. `sift clean` always scans
afresh. How the app presents this is in the [desktop guide](https://tinysift.app/docs?ref=github).

## Your own files

`downloads-old`, `screenshots-old`, `mail-attachments`, `browser-offline-data` and `app-offline-data` hold files nothing
recreates; once removed, only the Trash brings them back. `app-offline-data` refuses `--hard` for that reason. Selecting one of these categories selects every
file it lists, including ones that look private such as keys or recovery codes. Read the
plan, and untick what you want to keep with `--review-paths`. The desktop app flags
private-looking downloads and never ticks them for you.

## Safety

- **Move to Trash is the default.** It goes through Finder, so Put Back works.
- **Hard delete is permanent** and asks you to confirm. `--hard` only preselects it in the
  menu. With `-y` there is no prompt, so `sift` also requires `TINY_CONFIRM_HARD=1`:
  `TINY_CONFIRM_HARD=1 sift clean --category cargo --hard -y`.
- **`-y` needs `--category`**, so an unattended run always names its scope.
- **The Trash can only be emptied**, with Hard delete. With `trash` selected, the menu has
  no Move to Trash, and `-y` without `--hard` is refused; nothing is changed.
- **Some cleanup has no Trash.** `homebrew` runs `brew cleanup --prune=30` (old versions and
  downloads older than 30 days; never a formula, since `sift` turns off Homebrew's autoremove),
  and its size is what that command's dry run lists, measured on disk, leaving out
  `~/Library/Caches`, which `user-caches` already counts;
  `docker` prunes unused images and build cache, and its size is
  what Docker calls reclaimable, not the images' whole size (Docker's daemon must be running,
  so it is not skipped while Docker Desktop is open);
  `docker-volumes` prunes unused volumes, which hold container data such as databases. Both
  read and prune only an engine on this Mac: when `DOCKER_HOST` or the current Docker context
  points elsewhere (`ssh://`, `tcp://`), they report an error and prune nothing
  ([`docker.rs`](../../crates/tiny-core/src/clean/providers/docker.rs));
  `time-machine-local` deletes local snapshots; `simulator-devices` deletes, one by one with
  `xcrun simctl delete`, the simulators that Xcode reports unavailable; `simulator-runtimes` deletes runtimes no simulator uses (`simctl`
  finishes the removal in the background); `conda-cache` runs `conda clean --all --yes`; `rustup-toolchains` runs
  `rustup toolchain uninstall`; `uv` runs `uv cache prune` (when uv is found) and `pnpm` runs
  `pnpm store prune`, which remove only entries nothing references; `bun-cache` runs
  `bun pm cache rm` and `pip-cache` runs `pip3 cache purge`, which empty the whole cache
  (`pip-cache` only through a Homebrew or Command Line Tools `pip3`, and only when
  `~/Library/Caches/pip` exists; otherwise that folder is part of `user-caches`). An older `pip3`
  cannot empty what a newer pip stored, so `pip-cache` is not listed when its `pip3` has nothing to
  purge. These are permanent
  whichever action you choose, and `sift` says so in the plan and before anything is removed. These are
  Review for that reason, so plain `sift clean` leaves them unticked. `pnpm` used to move its
  store to the Trash, so a script with `--category pnpm` now prunes instead. The desktop app also finds the stores of older pnpm versions and
  what headless Chrome runs left, and shows each one it cannot clean safely now with the reason.
- **`simulator-runtime-images` is report only.** Without Xcode, `sift` lists the simulator
  runtimes it finds but refuses to remove them; use System Settings → General → Storage.
- **Local AI models are listed one per model.** `huggingface` lists each downloaded
  repository in `~/.cache/huggingface/hub` (the whole hub when its folders share stored
  files), and `lmstudio-models` each folder in `~/.lmstudio/models/<publisher>/`. Tokens,
  settings and chat history beside them are never listed. A model folder you moved
  elsewhere is not found. These two go to the Trash even with `--hard`: a model you imported
  does not download again.
- **`ollama-models` is report only.** It lists each model with the bytes only that model
  uses; layers several models share are counted in none. Remove one with `ollama rm`.
- **`app-orphans` is report only.** It lists Application Support folders that match no
  installed app's bundle id, file name or executable (letter case, spaces and punctuation
  ignored, so `Code` is Visual Studio Code's), but a folder name does not prove the app is
  gone, so `sift` never moves them. Check them in Finder.
- **Symlinks are never followed**, so nothing outside the listed paths can be removed.
- **Always keep rules from the [desktop app](https://tinysift.app/docs?ref=github)
  apply here too.** A kept path, or a folder that holds one, is reported as kept and left in
  place, for Move to Trash and Hard delete alike. If the saved rules cannot be read, nothing
  is cleaned.
- **Every item is checked again before it goes**, with the same
  [executor](../../crates/tiny-core/src/clean/checked_execute.rs) the desktop app uses. An item stays, with the reason
  in the report, when it changed since the scan (a file was edited, another folder took its place), when its
  app runs or that check fails, when a process holds a file in it, or when it is on another volume than your
  home folder. The Trash is not emptied when something entered or left it since the scan.
  Tool-backed categories are checked before their batch command.
- **Hard delete goes on past what it cannot delete.** A locked file inside a folder stays and is reported, with
  how much of the folder was deleted; the rest of the folder is gone for good.
- **A tool's cache outside your home folder is left out** (`npm`, `yarn`, `go-cache` pointed elsewhere), and the
  command says how many paths it refused. `uv`, `pnpm` and the others that run their own tool still clean one there.

> Move to Trash is still deletion if macOS empties the Trash automatically
> (System Settings → General → Storage). Turn that off or use `--dry-run` first.

A failed category scan, a failed running-app check or an unreadable candidate size is reported
on stderr and stops the CLI before cleanup. What was read is still listed (with its paths under `--dry-run`), a size read in part
is marked `≥`, and the command exits nonzero. To clean anyway, name only categories that were read in full with `--category`.
A missing optional tool is only reported as unavailable. Naming an unavailable category explicitly, or one whose app is running, also
fails. A cleanup with failed or refused items exits nonzero after printing the per-item report. See [discovery](../../crates/tiny-core/src/clean/discover.rs)
and [CLI results](../../crates/tiny/src/render/clean/mod.rs).

The [executor](../../crates/tiny-core/src/clean/execute.rs) holds the kept-path store's lease
throughout the run and checks it again before each mutation. A changed or unreadable policy
stops further mutations. Tool resource IDs are accepted only by their owning provider;
arbitrary relative filesystem paths are refused.
