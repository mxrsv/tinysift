# TinySift documentation

## User guides

- [Desktop app](user/desktop.md) — screens, Smart Clean, Large Files, Storage Explorer, Apps, Settings and permissions.
- [Getting started (CLI)](user/getting-started.md) — installation, `sift sys` and `sift focus`.
- [Full-screen view](user/tui.md) — what bare `sift` opens: tabs, keys and icons.
- [Clean](user/clean.md) — preview, consent and cleanup categories.
- [Processes](user/processes.md) — inspection and process actions.
- [Login items](user/login-items.md) — what starts on its own, read-only.
- [Duplicates](user/duplicates.md) — identical files, which copy stays, moving the rest and Undo.
- [Analyze](user/analyze.md) — what takes the space in a folder, read-only.
- [Scan](user/scan.md) — read-only filesystem inspection.
- [Uninstall](user/uninstall.md) — removal plans and confirmations.

## Maintainer guides

- [Overview](internals/overview.md) — engine, CLI, FFI and native app responsibilities.
- [Clean contract](internals/clean.md) — providers, consent and persistent protection.
- [Glossary](internals/glossary.md) — canonical engine, CLI and FFI vocabulary, then the desktop app's UI terms.
- [Traps](internals/traps.md) — platform and safety constraints.
- [Desktop architecture](internals/desktop-overview.md) — how the SwiftUI app is laid out over the FFI.
- [Desktop cleanup](internals/desktop-clean.md) — what the app selects, figures and confirms on top of the clean contract.
- [Desktop build traps](internals/desktop-traps.md) — Swift, SwiftPM and bundle constraints.
- [Design language](../DESIGN.md) — colour tokens, typography, layout and motion rules for the macOS app.
- [Development](operations/development.md) — Rust and Swift build commands, FFI bindings and verification gates.
- [Releases](operations/release.md) — app DMG and CLI archive tags, assets, notes and checks.
- [Contributing](../CONTRIBUTING.md) — commit rules, verification gates and CLA.
- [App metadata](app-metadata.json) — generated catalogue of Smart Clean places and detected coding agents (`scripts/export-site-metadata.mjs`).
