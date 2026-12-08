# Product

<!-- impeccable:product-schema 1 -->

<!-- Rewritten 2026-12-08 (owner): Clean leads and Monitor supports; the audience is every Mac user who likes a tidy Mac
and a beautiful, minimal app, developers included. Moved here from the private site repo (../tiny-cli/PRODUCT.md) now
that the app lives in this repository. Facts about the app follow the desktop guide (docs/user/desktop.md). -->

## Platform

macos

<!-- Impeccable reads only `web`, `ios`, `android` or `adaptive` here; it warns on `macos` and treats the project as
`web`. Keep `macos`: it is the truth, and `ios` would load iPhone guidance, which calls an affordance that depends on
hover a fault, for a Mac app that relies on the pointer. The app's own rules are in DESIGN.md. -->

## Users

Mac users who like to keep their machine clean and tidy, developers included, and who want an app with a beautiful,
minimal interface. The owner is the first. Developers also get build output, tool caches and AI coding agent sessions
covered.

## Product Purpose

A native macOS menu bar app that keeps a Mac clean, with a beautiful, minimal interface. The sidebar has two
[sections](macos/Sources/Tiny/NavigationSections.swift):

- **Clean (main):** Smart Clean, Large Files, Browsers and Storage, plus Duplicates, Projects and Login Items; Storage holds
  the installed-app table with Uninstall. They find what can go, show it, and free the disk after the user confirms.
- **Monitor (secondary):** Overview, CPU, RAM and Agents show the state of the Mac and of each AI coding agent session.
- **Menu bar:** the TinySift mark, with a warning when the startup disk is almost full, or up to two readings. Its popover
  leads with a Disk card and **Review cleanup**, then CPU, Memory and Agents, then the top processes. Closing the window keeps
  the app running there; Quit ends it.

## Positioning

- Clean leads; Monitor supports it (owner, 2026-12-08, replacing the 2026-11-08 "two equal leads"). Public copy opens on a
  problem the user meets, in our own voice: "Clear what your tools rebuild. Keep what you made."
- The app should feel good to use for every Mac user: clear, calm and minimal.
- Agents is one part of Monitor, not a lead; limits are one supporting line under it. Public copy names no competitor.
- Free: since 0.12.0 (2026-12-04) every feature is free and open source under GPL-3.0-only, with no trial, no license key
  and no paid plan.
- What the app reads stays on the Mac, with two exceptions the user can see and switch off: **Add to the total cleaned on
  tinysift.app** sends the space each Clean freed for good as one number, and Claude Code limits ask Anthropic for the
  figures `/usage` shows, with Claude Code's own sign-in ([desktop guide](docs/user/desktop.md#settings)).
- Clean: scans are read-only and nothing changes until the user confirms. Rebuilt caches and build output are deleted for
  good by default (Settings can send them to the Trash); your files always go to the Trash; emptying the Trash, tool
  pruning, system simulator cache cleanup and runtime removal are always permanent. Consent and session enforcement live
  in the [Rust core](crates/tiny-core/src/clean/execute.rs).

## Capabilities and Constraints

- Swift owns presentation; operations and consent stay in the Rust core.
- Scans never start by opening a page; **Scan automatically** runs only while nothing else scans, cleans or uninstalls.
- Only the last full Clean scan's figure, its "at least" or "up to" mark and its finish time are kept on this Mac, never a
  path, category or item.
- Agents are processes named `claude` (Claude Code), `codex` (Codex), `agy` (Antigravity CLI) or `opencode` (OpenCode),
  each with its own switch in Settings. A session is named by the folder it runs in. Gemini CLI and Cursor's agent run as
  `node`, which the app cannot tell apart.
- Live readings refresh every 2 seconds by default (1 or 5 in Settings); the app and process list every 25 seconds. Reads
  stop while the window is hidden and the popover is closed.
- No Network or Battery page: Network and Battery are menu bar readings only, and Network is the whole Mac, never per app.
- Permissions are asked on the first screen that needs them, not at launch.
- Repository artifacts and UI copy are English.

## Brand Commitments

- Name: TinySift; the sidebar and site header wordmark is "Sift". App icon keeps its own blue.
- Look: beautiful, calm and minimal. Dark only since 0.9.0; visual rules in [DESIGN.md](DESIGN.md).
- Agent colours: Claude Code `#D97757`, Codex `#7A9DFF`, Antigravity `#3186FF`. The app and the site draw each tool's logo
  beside its name (owner, 2026-11-03), in the logo's own colours (owner, 2026-11-29): Claude's coral mark, the ChatGPT logo for
  Codex, Antigravity's gradient mark. Claude's and Antigravity's come from the third-party LobeHub icon set; the trademark check
  for those logos is still open.
- Voice: plain, factual, states limits honestly ("at least" sizes, never zero for unreadable).
- Landing app pictures are free illustrations (owner, 2026-12-08): they need not match any real app screen, may combine
  many features in one busy picture, and may show features still in progress. Copy and the FAQ say the pictures are
  illustrations with sample data.

## Evidence on Hand

- Release notes on this repository's Releases (`app-v*` tags; the latest is `app-v0.15.1`).
- The site's numbers are sample data from synthetic fixtures in the private site repository.
- No testimonials, customers or benchmarks exist.

## Product Principles

- Clean first: every screen helps free space or explains where it went.
- Show, then ask: reading is free, every change is explicit.
- Honest numbers over flattering ones.
- Name the session, not the process.
- Mouse-first; one main reading per screen.
