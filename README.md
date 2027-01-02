<div align="center">

<img src=".github/readme/icon.svg" width="96" alt="">

# TinySift

**Know your Mac. Then clean it.**

See which app or AI agent session is slowing your Mac and what fills its disk,
then clean only what you pick.<br>
This repository is the complete open-source TinySift Mac app, Rust engine, and `sift` command-line tool under GPL-3.0-only.

[![Latest app release](https://img.shields.io/github/v/release/mxrsv/tinysift?label=app&filter=app-v*)](https://github.com/mxrsv/tinysift/releases/latest)
[![Latest CLI release](https://img.shields.io/github/v/release/mxrsv/tinysift?label=cli&filter=cli-v*)](https://github.com/mxrsv/tinysift/releases?q=cli-v)
[![CI](https://img.shields.io/github/actions/workflow/status/mxrsv/tinysift/ci.yml?branch=main&label=CI)](https://github.com/mxrsv/tinysift/actions/workflows/ci.yml)
[![License: GPL-3.0-only](https://img.shields.io/badge/license-GPL--3.0--only-blue)](LICENSE)
[![macOS 14+ on Apple silicon and Intel](https://img.shields.io/badge/macOS_14+-Apple_silicon_%7C_Intel-black?logo=apple)](https://tinysift.app/?ref=github)

[Website](https://tinysift.app/?ref=github) · [Download](https://github.com/mxrsv/tinysift/releases/latest) · [Roadmap](#roadmap) · [Desktop guide](docs/user/desktop.md) · [Discussions](https://github.com/mxrsv/tinysift/discussions) · [Privacy](https://tinysift.app/privacy?ref=github)

<a href="https://macbase.app/apps/tinysift?ref=badge"><picture><source media="(prefers-color-scheme: dark)" srcset="https://macbase.app/badge/featured-on-macbase-dark.svg"><img src="https://macbase.app/badge/featured-on-macbase.svg" height="54" alt="TinySift is featured on MacBase"></picture></a>
<a href="https://www.trymacapps.com"><picture><source media="(prefers-color-scheme: dark)" srcset="https://www.trymacapps.com/badge-dark.png"><img src="https://www.trymacapps.com/badge.png" width="180" alt="Featured on TryMacApps"></picture></a>

<picture><source media="(prefers-color-scheme: dark)" srcset=".github/readme/app-clean-dark.webp"><img src=".github/readme/app-clean-light.webp" width="900" alt="The TinySift window, illustration with sample data: tabs for Clean, Apps, Monitor and Settings, a search field, then Smart Clean with 39.9 GB found, Disk with 118.6 GB free, and tiles for Projects, Large Files, Trash, Duplicates and Browsers"></picture>

</div>

## Quick start

| | Mac app | Command line |
| --- | --- | --- |
| **Install** | `brew install --cask mxrsv/tap/tinysift` | `brew install --cask mxrsv/tap/tinysift-cli` |
| **First run** | Open TinySift, then grant Full Disk Access ([desktop guide](docs/user/desktop.md#permissions)) | `sift clean --dry-run` lists what it would clean and changes nothing |
| **License** | Free & open source ([GPL-3.0-only](LICENSE)) | Free & open source ([GPL-3.0-only](LICENSE)) |

Both need macOS 14 or later. The app runs on Apple silicon and Intel Macs, the command line on
Apple silicon only. Every download is Developer ID signed and notarized by Apple ([release guide](docs/operations/release.md)). You can also download the app
DMG from [tinysift.app](https://tinysift.app/?ref=github) or the
[Releases page](https://github.com/mxrsv/tinysift/releases).

> **Status:** early 0.x, built by one maintainer, with new versions most weeks. Watch this
> repository's releases to hear about them.

## What the app does

One window of live tiles, the [board](docs/user/desktop.md#the-board), in three tabs: **Clean** (above), **Apps** and
**Monitor** (below). Each tile opens its tool in a sheet or a popover
([desktop guide](docs/user/desktop.md#sheets)). The pictures are illustrations with sample data.

<div align="center">

<picture><source media="(prefers-color-scheme: dark)" srcset=".github/readme/app-monitor-dark.webp"><img src=".github/readme/app-monitor-light.webp" width="900" alt="The Monitor tab, illustration with sample data: CPU at 36 percent with its chart drawn in grains, Codex with 50 percent and Claude Code with 62 percent of their 5-hour limits left, then Memory, Network, Battery, Heat, Sessions and Ports"></picture>

</div>

<table>
<tr>
<td width="50%" valign="top">
<img src=".github/readme/features/smart-clean.webp" width="100%" alt="Smart Clean, illustration with sample data: caches, project output and browser caches ticked, old downloads and mail attachments left unticked, and a Clean 13.0 GB button"><br>
<b>Smart Clean</b><br>
One scan of developer caches, logs and leftovers: Xcode DerivedData, simulators, <code>node_modules</code>, npm, pnpm, cargo and <a href="docs/user/clean.md#categories">more</a>.
</td>
<td width="50%" valign="top">
<img src=".github/readme/features/disk.webp" width="100%" alt="Disk, illustration with sample data: 118.6 GB free of 494.4 GB and 18.6 GB more used than 7 days ago, then what changed: Xcode build files, downloaded packages, Downloads and the Trash"><br>
<b>Disk</b><br>
What fills the disk, group by group, and what grew or shrank since a day or a week ago.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src=".github/readme/features/projects.webp" width="100%" alt="Projects, illustration with sample data: three projects with their target, node_modules and .next folders, the one in use left unticked"><br>
<b>Projects</b><br>
Build output, sized project by project. A project you still work on starts unticked.
</td>
<td width="50%" valign="top">
<img src=".github/readme/features/large-files.webp" width="100%" alt="Large Files, illustration with sample data: a video copy and an installer ticked, an old backup not ticked"><br>
<b>Large Files</b><br>
What is over 100 MB in your home folder: copies, installers and files you have not used lately.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src=".github/readme/features/duplicates.webp" width="100%" alt="Duplicates, illustration with sample data: one photo marked Keep and its two copies ticked to go to the Trash"><br>
<b>Duplicates</b><br>
The same file kept in more than one place. One copy always stays.
</td>
<td width="50%" valign="top">
<img src=".github/readme/features/browsers.webp" width="100%" alt="Browsers, illustration with sample data: Safari 2.1 GB, Chrome 1.8 GB and Firefox 0.7 GB"><br>
<b>Browsers</b><br>
Caches of each browser profile. Logins, bookmarks and settings are left alone.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src=".github/readme/features/uninstall.webp" width="100%" alt="Uninstall, illustration with sample data: Discord and its caches ticked, its data not ticked"><br>
<b>Uninstall</b><br>
An app and what it left behind, moved to the Trash together. Your data stays unless you tick it.
</td>
<td width="50%" valign="top">
<img src=".github/readme/features/login-items.webp" width="100%" alt="Login Items, illustration with sample data: Raycast and Telegram on, Spotify off"><br>
<b>Login Items</b><br>
What starts by itself, the app behind it, and a switch to turn it off.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src=".github/readme/features/cpu-memory.webp" width="100%" alt="CPU and Memory, illustration with sample data: CPU at 36 percent, 14.9 GB of memory, an hour's chart and the busiest apps"><br>
<b>CPU and Memory</b><br>
The apps and agents using the most now, with Quit on each app, and which one was behind a busy moment in the last hour, day or week. Battery, Network, Heat and Ports open too.
</td>
<td width="50%" valign="top">
<img src=".github/readme/features/agent-limits.webp" width="100%" alt="Agent limits, illustration with sample data: Claude Code with 82 percent of its weekly limit left, Codex with 50 percent of its 5-hour limit left"><br>
<b>Agent limits</b><br>
How much of your Claude Code and Codex limits is left, and when they reset.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src=".github/readme/features/sessions.webp" width="100%" alt="Agent sessions, illustration with sample data: two working sessions with their branch, CPU and local port"><br>
<b>Agent sessions</b><br>
Every Claude Code, Codex, Antigravity and OpenCode session, with its folder, CPU and memory.
</td>
<td width="50%" valign="top">
<img src=".github/readme/features/menu-bar.webp" width="100%" alt="Menu bar, illustration with sample data: two readings in the menu bar and a popover with Smart Clean, CPU, Memory, Disk, Codex and Claude Code"><br>
<b>Menu bar</b><br>
The same readings one click away; right-click for Smart Clean, Settings and updates.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<img src=".github/readme/features/alerts.webp" width="100%" alt="Alerts, illustration with sample data: notifications for an almost full startup disk, a hot Mac and a low agent limit"><br>
<b>Alerts</b><br>
A notification when the disk or an agent limit runs low. CPU, memory and heat are yours to turn on, and so is a scan when free space drops below a level you set.
</td>
<td width="50%" valign="top">
<img src=".github/readme/features/search.webp" width="100%" alt="Search, illustration with sample data: the word discord, with Uninstall, Quit and Update Discord as results"><br>
<b>Search</b><br>
⌘K, then what you want to do in your own words: scan, update, uninstall or quit, “simulator” to find what Xcode leaves, or “40 GB” to see what to clean for that much space. What deletes or quits asks first.
</td>
</tr>
</table>

**Applications** also finds newer versions of your apps, with or without Homebrew ([how each one updates](docs/user/desktop.md#sheets)). The full process
list opens from CPU or Memory.

## Roadmap

<a href="https://tinysift.app/roadmap?ref=github"><img src=".github/readme/roadmap.webp" width="100%" alt="The TinySift roadmap drawn as a road. Shipped: What Changed, More behind each Monitor tile, Low space scan, Xcode in Search, App history, and Space goal. You are here, 0.17.10. Next and later are listed below."></a>

No dates: things ship when they work, and the order can change. See the [full roadmap](https://tinysift.app/roadmap?ref=github), or suggest
something in [Discussions](https://github.com/mxrsv/tinysift/discussions).

<details>
<summary>What each one does</summary>

| Next, being built now | Later, decided |
| --- | --- |
| **Put back** what a clean moved to the Trash | **Share space** between duplicates, with every copy still in its place |
| **iPhone backups**: each one with its device, date and size, moved to the Trash whole | |
| **Open ports**: which ones your network can reach | |
| **Kept awake**: the apps that keep your Mac from sleeping | |
| **Left by agents**: what ended agent sessions left running | |
| **sift mcp**: coding agents ask about this Mac, read only | |

</details>

## Safe by design

The rules that decide what may change on disk live in this repository's Rust engine (`crates/tiny-core`
and `crates/tiny-ffi`), directly under the SwiftUI app (`macos/`), so you can read and test every path.

- **Scanning only reads.** Nothing on disk changes until you open the review, see every path and
  confirm. The review is single-use and expires ([clean contract](docs/internals/clean.md#the-desktops-checked-removal)).
- **You pick.** A Smart Clean scan ticks caches, tools and downloads it can name, some marked Review
  ([which ones](docs/user/desktop.md)); you can clear any tick, and nothing else moves until you tick it. A folder that holds a
  Review item left unticked is left alone ([explicit selection](docs/internals/clean.md#the-desktops-checked-removal)).
- **You see what is permanent.** Your own files, such as old downloads, go to the Trash unless you tick the box in
  Smart Clean's confirmation that deletes the ones it names for good. Cache folders TinySift cannot tie to an app only ever go to the Trash.
  Caches and build output that tools create again are deleted for good by default; a setting sends
  most of them to the Trash instead. The confirmation says how much goes each way ([removal routes](docs/internals/clean.md#the-desktops-checked-removal)).
- **Every path is checked again just before anything happens to it**
  ([`checked_execute.rs`](crates/tiny-core/src/clean/checked_execute.rs)), and a permanent deletion
  never follows a symlink or crosses to another volume ([`fs_safe.rs`](crates/tiny-core/src/clean/fs_safe.rs)).
- **Privacy & network.** No account, and no usage signals unless you turn them on ([privacy](https://tinysift.app/privacy?ref=github)).
  The app makes these requests:
  - **TinySift's own updates.** Optional Sparkle checks, with `SUSendProfileInfo=false`, so no system profile is sent.
  - **The total cleaned.** An anonymous counter, on until you turn it off ([`CleanStatsReporter.swift`](macos/Sources/Tiny/CleanStatsReporter.swift))
    sends one number to `tinysift.app` after a Clean: the bytes freed for good, with no identifiers or paths. Like any web
    request it shows your IP address, and it names your Mac's languages. Turn it off in
    **Settings → General → Add to the total cleaned on tinysift.app**. Development builds never send it.
  - **Anonymous usage.** **Share anonymous usage**, off until you turn it on in the onboarding or in **Settings → General**, sends ten
    named signals, such as a first scan or a first Clean, with no ID ([`UsageSharing.swift`](macos/Sources/Tiny/UsageSharing.swift)).
    Development builds never send it.
  - **Claude Code limits.** With Claude Code signed in on this Mac, the app asks Anthropic for the figures Claude Code's `/usage` shows, at
    most every 3 minutes ([`ClaudeUsage.swift`](macos/Sources/Tiny/ClaudeUsage.swift)). It reads Claude Code's own sign-in token, sends it
    only to `api.anthropic.com` and never stores it. Turn it off in **Settings → Agents → Ask Anthropic for Claude Code limits**.
  - **`brew update`.** With Homebrew installed, the app runs it about once a day while it is open
    ([`AppUpdatesJob.swift`](macos/Sources/Tiny/AppUpdatesJob.swift)). It refreshes Homebrew and its lists and upgrades none of your
    apps. No setting turns it off. Updating a Homebrew app in **Applications** runs `brew`
    too, which downloads the app from its source.
  - **Updates for your other apps.** Opening **Applications**, or **Check for Updates** there, looks for newer versions
    ([`AppReleases.swift`](macos/Sources/Tiny/AppReleases.swift)): it reads each app's own update feed from its developer or its public
    GitHub releases (**Update** downloads the new version from there), asks Apple about your App Store apps by bundle identifier and your
    Mac's region, and downloads Homebrew's public list from `formulae.brew.sh`. No cookies and no system profile go with these.
  - **Star**, in **Settings → About & Support** or under a finished Smart Clean, acts only when clicked: it stars this repository through
    your own signed-in GitHub CLI (`gh`), or opens the repository page ([`GitHubStar.swift`](macos/Sources/Tiny/GitHubStar.swift)).

Found a way around one of these rules? Report it privately: see the [security policy](SECURITY.md).

## Build from source

Everything builds from a single clone on macOS 14+ (Apple silicon) with Rust 1.91+ and Swift 6.2+
(Xcode Command Line Tools):

```bash
git clone https://github.com/mxrsv/tinysift.git
cd tinysift

# Build and open the Mac app (builds the Rust FFI bridge + SwiftUI app)
scripts/build-native-app.sh
open "macos/.build/TinySift Dev.app"

# Run the CLI directly without installing
cargo run -p tinysift -- clean --dry-run
```

See the [development guide](docs/operations/development.md) for fast incremental rebuilds, verification
gates, and FFI details.

## Command line

The same engine ships as `sift`, a free tool for terminals and scripts. It does not need the app.

```bash
brew install --cask mxrsv/tap/tinysift-cli
sift clean --dry-run
```

The dry run lists each category with its size and safety level, then the plan, path by path (up
to 20 per category):

```text
Cleanup candidates

  User logs                     276.00 KB   safe          (6 items)
  Crash reports / DiagnosticR…  776.00 KB   safe          (13 items)

  Total: 1.03 MB
```

`sift` and `tinysift` are the same tool: if another `sift` is already on your Mac, Homebrew leaves
it alone and you type `tinysift` instead. Update with `brew upgrade --cask mxrsv/tap/tinysift-cli`.
The archive on the [Releases page](https://github.com/mxrsv/tinysift/releases) (tags `cli-v…`) is
the same signed, notarized build; [Getting started](docs/user/getting-started.md#install) also
covers building from source.

### Full-screen view

`sift` on its own opens a [full-screen view](docs/user/tui.md) with Clean, Uninstall, Scan,
Processes and System tabs. It fits a split pane down to 60×18; in a pipe or a script, `sift`
prints the help as before.

<img src=".github/readme/cli-tui.png" width="860" alt="The sift full-screen view on sample data: the Clean tab with Xcode DerivedData, crash reports and user logs ticked, and the highlighted category's details on the right">

### Commands

| Command | What it does | Guide |
| --- | --- | --- |
| `sift` | Full-screen view | [Full-screen view](docs/user/tui.md) |
| `sift clean` | Clean developer caches and recoverable data | [Cleaning caches](docs/user/clean.md) |
| `sift uninstall` | Remove an app and the files it left in `~/Library` | [Uninstalling apps](docs/user/uninstall.md) |
| `sift scan` | Find large or old files; it only reads | [Scanning files](docs/user/scan.md) |
| `sift analyze` | See what takes the space in a folder; it only reads | [Seeing what takes the space](docs/user/analyze.md) |
| `sift processes` | List, inspect and quit your processes | [Processes](docs/user/processes.md) |
| `sift login-items` | List what starts on its own; it only reads | [Login items](docs/user/login-items.md) |
| `sift mcp` | Let Claude Code, Codex and other AI clients ask about this Mac; it only reads | [Asking from an AI client](docs/user/mcp.md) |
| `sift sys`, `sift focus` | System information; a focus timer | [Getting started](docs/user/getting-started.md) |

## How it compares

- **[Stats](https://github.com/exelban/stats) or iStat Menus** give richer menu-bar graphs. TinySift
  adds AI agent sessions and cleaning in the same app. If you only want graphs, Stats is free and
  open source.
- **CleanMyMac** covers more than developer files. TinySift focuses on developer caches and app
  leftovers, and both the app and its removal rules are open source in this repository, so you can
  read and build what it runs.
- **[DevCleaner for Xcode](https://github.com/vashpan/xcode-dev-cleaner)** cleans Xcode only.
  TinySift also covers `node_modules`, npm, pnpm, cargo, logs and app leftovers.

The TinySift app needs macOS 14 or later, on Apple silicon or Intel. It does not remove malware or tune
system settings.

## Contributing

Found a bug, or a folder TinySift missed?
[Open an issue](https://github.com/mxrsv/tinysift/issues/new/choose). Questions and ideas go to
[Discussions](https://github.com/mxrsv/tinysift/discussions).

Pull requests are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) first (including the CLA notice
for external contributions), and run the same gates as CI:

```bash
cargo fmt --all --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo test --workspace --all-targets --locked
node scripts/export-site-metadata.mjs --check
# Agents: not on the maintainer's Mac, except for a release (AGENTS.md).
scripts/test-native.sh
```

The [documentation index](docs/README.md) leads to the desktop guide, architecture, native safety
contract, [design language](DESIGN.md) and [development guide](docs/operations/development.md).

## License

[GPL-3.0-only](LICENSE). The code is open source; the TinySift name and logo are not — see the
[trademark policy](TRADEMARK.md).

The Rust engine became public on 2026-10-14 under the earlier MIT declaration, so copies of those
commits obtained before the relicense on 2026-10-17 remain under MIT. Historical `app-v0.4.0`
through `app-v0.11.1` release tags are core-only snapshots from before the native macOS app source
merged into this repository. Every command-line archive and app DMG carries `LICENSE` and
`THIRD-PARTY-NOTICES.md`, generated at [release](docs/operations/release.md).
