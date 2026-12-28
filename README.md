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
[![macOS 14+ on Apple silicon and Intel](https://img.shields.io/badge/macOS_14+-Apple_silicon_%7C_Intel-black?logo=apple)](https://tinysift.app)

[Website](https://tinysift.app) · [Download](https://github.com/mxrsv/tinysift/releases/latest) · [Desktop guide](docs/user/desktop.md) · [Discussions](https://github.com/mxrsv/tinysift/discussions) · [Privacy](https://tinysift.app/privacy)

<a href="https://macbase.app/apps/tinysift?ref=badge"><picture><source media="(prefers-color-scheme: dark)" srcset="https://macbase.app/badge/featured-on-macbase-dark.svg"><img src="https://macbase.app/badge/featured-on-macbase.svg" height="54" alt="TinySift is featured on MacBase"></picture></a>
<a href="https://www.trymacapps.com"><picture><source media="(prefers-color-scheme: dark)" srcset="https://www.trymacapps.com/badge-dark.png"><img src="https://www.trymacapps.com/badge.png" width="180" alt="Featured on TryMacApps"></picture></a>

<img src=".github/readme/app-overview.webp" width="900" alt="Illustration of the TinySift board on sample data: free disk space, Projects and Smart Clean on top, then large files, duplicates, browsers, applications and login items, then CPU, memory, agent limits and agent sessions">

</div>

## Quick start

| | Mac app | Command line |
| --- | --- | --- |
| **Install** | `brew install --cask mxrsv/tap/tinysift` | `brew install --cask mxrsv/tap/tinysift-cli` |
| **First run** | Open TinySift, then grant Full Disk Access ([desktop guide](docs/user/desktop.md#permissions)) | `sift clean --dry-run` lists what it would clean and changes nothing |
| **License** | Free & open source ([GPL-3.0-only](LICENSE)) | Free & open source ([GPL-3.0-only](LICENSE)) |

Both need macOS 14 or later. The app runs on Apple silicon and Intel Macs, the command line on
Apple silicon only. Every download is Developer ID signed and notarized by Apple ([release guide](docs/operations/release.md)). You can also download the app
DMG from [tinysift.app](https://tinysift.app) or the
[Releases page](https://github.com/mxrsv/tinysift/releases).

> **Status:** early 0.x, built by one maintainer, with new versions most weeks. Watch this
> repository's releases to hear about them.

## What the app does

| Screen | What you get |
| --- | --- |
| **The board** | One window of live tiles: CPU, memory and the startup disk, what Smart Clean can free, your tools, apps and agent sessions ([desktop guide](docs/user/desktop.md#the-board)). |
| **CPU and Memory** | A popover under each tile: the last hour and the top apps and agents, with Quit. |
| **Agents** | Every Claude Code, Codex, Antigravity and OpenCode session, with CPU, memory and limits. |
| **Menu bar** | The same readings in a popover; right-click for Smart Clean, Settings and updates. |
| **Smart Clean** | Developer caches, logs and leftovers: Xcode DerivedData, simulators, `node_modules`, npm, pnpm, cargo and [more](docs/user/clean.md#categories). |
| **Disk** | What fills the disk, by group, one level down into each group's largest items, and any folder's own level. |

Large Files, Duplicates, Projects, Browsers, Applications (Uninstall), Login Items and the full process list open as sheets over the
board ([desktop guide](docs/user/desktop.md#sheets)).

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
- **Privacy & network.** No account, and nothing about how you use the app unless you share it. Release builds make two optional
  requests on their own:
  Sparkle update checks (with `SUSendProfileInfo=false`, no system profile sent) and an optional
  anonymous cleaned-bytes counter ([`CleanStatsReporter.swift`](macos/Sources/Tiny/CleanStatsReporter.swift))
  that sends a single number (bytes freed for good in a Clean run, with no identifiers, paths, or
  device info) to `tinysift.app`. You can turn it off in **Settings → General → Add to the total cleaned
  on tinysift.app**. **Share anonymous usage**, off until you turn it on in the onboarding or in **Settings → General**, sends ten named
  signals, such as a first scan or a first Clean, with no ID ([`UsageSharing.swift`](macos/Sources/Tiny/UsageSharing.swift)).
  Development builds never send either ([privacy](https://tinysift.app/privacy)). Opening **Applications**, or **Check for Updates** there,
  looks for newer versions of your apps ([`AppReleases.swift`](macos/Sources/Tiny/AppReleases.swift)): it reads each app's own update feed
  from its developer or its public GitHub releases, asks Apple about your App Store apps by bundle identifier and your Mac's region, and downloads Homebrew's public list
  from `formulae.brew.sh`. No cookies and no system profile go with these. **Star**, in
  **Settings → About & Support** or under a finished Smart Clean, acts only when clicked: it stars this repository through your own
  signed-in GitHub CLI (`gh`), or opens the repository page ([`GitHubStar.swift`](macos/Sources/Tiny/GitHubStar.swift)).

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
# Agents need explicit permission for each local run (AGENTS.md).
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
