# Product

<!-- impeccable:product-schema 1 -->

<!-- Rewritten 2026-12-08 (owner): Clean leads and Monitor supports; the audience is every Mac user who likes a tidy Mac
and a beautiful, minimal app, developers included. This file holds principles only: pages, settings and figures live in
the user guides (docs/user/), and visual values in DESIGN.md. -->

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

A native macOS menu bar app that keeps a Mac clean, with a beautiful, minimal interface.

- **Clean (main):** finds what can go, shows it, and frees the disk after the user confirms.
- **Monitor (secondary):** shows the state of the Mac and of each AI coding agent session.
- The app lives in the menu bar; closing the window keeps it running there.

What each part of the app does: [desktop guide](docs/user/desktop.md).

## Positioning

- Clean leads; Monitor supports it (owner, 2026-12-08).
- The app should feel good to use for every Mac user: clear, calm and minimal.
- Public copy opens on a problem the user meets, in our own voice, and names no competitor.
- Free and open source under GPL-3.0-only: no trial, no license key, no paid plan.
- Data stays on the Mac. Anything that leaves it is a switch the user can see and turn off.
- Clean changes nothing until the user confirms. The user's own files go to the Trash unless the user ticks, for that one
  clean, to delete the files it names for good; otherwise only what a tool makes again by itself is deleted for good
  ([desktop guide](docs/user/desktop.md)).

## Capabilities and Constraints

- Swift owns presentation; operations and consent stay in the Rust core.
- Agents are recognised by their process name. A tool that runs as a generic process such as `node` cannot be told apart.
- Permissions are asked on the first screen that needs them, not at launch.
- Repository artifacts and UI copy are English.

## Brand Commitments

- Name: TinySift; the board's top bar wordmark is "TinySift" (widget board D3), the site header's is "Sift". App icon keeps its own blue.
- Look: beautiful, calm and minimal, dark only. Visual rules and values in [DESIGN.md](DESIGN.md).
- Agent logos: every AI agent appears with its own logo in its own brand colours, never recoloured.
- Voice: plain, factual, states limits honestly ("at least" sizes, never zero for unreadable).
- Landing app pictures are free illustrations (owner, 2026-12-08): they need not match any real app screen, may combine
  many features in one busy picture, and may show features still in progress. Copy and the FAQ say the pictures are
  illustrations with sample data.

## Evidence on Hand

- Release notes on this repository's Releases (`app-v*` tags).
- The site's numbers are sample data from synthetic fixtures in the private site repository.
- No testimonials, customers or benchmarks exist.

## Product Principles

- Clean first: every screen helps free space or explains where it went.
- Show, then ask: reading is free, every change is explicit.
- Honest numbers over flattering ones.
- Name the session, not the process.
- Mouse-first; one main reading per screen.
