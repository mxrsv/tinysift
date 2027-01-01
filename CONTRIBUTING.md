# Contributing

Thanks for helping with TinySift. The repository contains the Rust engine (`crates/tiny-core`),
the `sift` CLI (`crates/tiny`), the UniFFI bridge (`crates/tiny-ffi`), and the native SwiftUI
macOS app (`macos/`). The code is [GPL-3.0-only](LICENSE); the TinySift name and logo are covered
by the [trademark policy](TRADEMARK.md).

## Prerequisites

- macOS 14 or newer on Apple silicon
- Rust 1.91+ (`rustfmt` and `clippy` components)
- Swift 6.2+ (Xcode Command Line Tools or Xcode)
- Node.js 20+ (for `scripts/export-site-metadata.mjs`)
- [gitleaks](https://github.com/gitleaks/gitleaks) (`brew install gitleaks`), for the pre-commit secret check

## Building and verifying locally

Run the gates of [CI](.github/workflows/ci.yml) that your change can break (the Rust block for a change under `crates/`, for example):

```bash
# Rust engine, CLI, and FFI
cargo fmt --all --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo test --workspace --all-targets --locked

# Native macOS app and FFI bindings
node scripts/export-site-metadata.mjs --check
scripts/build-tiny-ffi.sh
# Agents: not on the maintainer's Mac, except for a release (AGENTS.md).
scripts/test-native.sh
```

To build and launch the local development app bundle:

```bash
scripts/build-native-app.sh
open "macos/.build/TinySift Dev.app"
```

If you change `CleanCatalog.swift` or `AgentSessions.swift`, regenerate `docs/app-metadata.json`
with `node scripts/export-site-metadata.mjs` and commit the updated file.

Tests must never delete real user data: use mocks, temporary directories and `--dry-run`.
Read the [development guide](docs/operations/development.md), the
[native safety contract](docs/internals/clean.md), and the [design language](DESIGN.md) before
touching cleanup, uninstall, FFI, or SwiftUI code.

## Contributor License Agreement (CLA)

External pull requests require accepting the project's Contributor License Agreement (CLA) before
merge. By submitting a pull request to `mxrsv/tinysift`, you confirm that you have the right to
contribute your changes and grant the project maintainer a perpetual, worldwide, non-exclusive
license to use, redistribute, and relicense your contribution alongside the project while the
public repository remains available under GPL-3.0-only.

## Commits

Use [Conventional Commits](https://www.conventionalcommits.org) with a scope. Enable the
repository's hooks once per clone:

```bash
git config core.hooksPath .githooks
```

The [pre-commit hook](.githooks/pre-commit) runs [`secret-check`](.githooks/repo-checks/secret-check),
which refuses a commit whose staged changes hold an API key, token or private key. It needs
`gitleaks` and refuses the commit when `gitleaks` is missing, so a scan that did not run is never
read as clean. Mark a false positive with a `gitleaks:allow` comment on that line.

The [pre-push hook](.githooks/pre-push) runs [`check-fix-tests.py`](scripts/check-fix-tests.py): a `fix` that
changes Rust code that ships must carry a test that fails on the code before the fix and passes after it. The
check lays the fix's tests over the old code and runs them there (about a minute); any other push passes at once.
The `fix-tests` job in [CI](.github/workflows/ci.yml) runs the same check when CI is run by hand on the branch. When no test can
reach the bug, say why on a line of its own in the pull request body: `Test: none, <reason>`.

The [commit-msg check](.githooks/commit-msg) covers the message.
It checks the header form, its length, the blank line before the body and the language; the
rest of the list is for reviewers. The `messages` job of [CI](.github/workflows/ci.yml), run by hand
on a branch, runs the same check on the branch's commits and on its open PR's title and body.

- **Header:** `type(scope): description`, at most 72 characters. Write the description in the
  imperative mood (`add`, not `added` or `adds`), start it with a lower-case word and end it
  without a period.
- **Types:** `feat` (new behavior), `fix` (bug fix), `perf` (faster or lighter, same results),
  `refactor` (no behavior change), `test`, `docs`, `build` (Cargo, SwiftPM, build scripts), `ci`
  (workflows), `chore` (repository upkeep).
- **Scopes** are kebab-case and name the area changed: `clean`, `uninstall`, `processes`,
  `storage`, `space-lens`, `ffi`, `core`, `desktop`, `macos` for code; `docs`, `readme`,
  `release`, `scripts`, `agents`, `github`, `license` for repository files.
- **Body:** optional, after one blank line, wrapped at 72 characters. Explain what changed and
  why; the diff already shows how.
- **Breaking changes** to the CLI, the FFI records or the consent contract add `!` after the
  scope (`feat(ffi)!: …`) and a `BREAKING CHANGE:` footer.
- One commit is one complete, buildable piece of work. Do not mix unrelated changes.
- Everything committed is English: code, comments, docs, UI and CLI copy, commit messages, PR text
  and review comments. The check rejects Vietnamese letters, so it also rejects accented words
  such as `café`.
- Messages git writes itself (`Merge …`, `Revert "…"`, `fixup!`, `squash!`, `amend!`) are exempt.

```text
fix(clean): stop moving into the Trash after a failed emptying

Finder may still be emptying after a timed-out or failed Empty Trash, and
would take what the run moves in. The empty script now runs under
'with timeout of 540 seconds' (below the runner's 600) so a large Trash is
not reported failed after AppleScript's two-minute default.
```

Early commits predate these rules and stay as they are: release tags point at their hashes, so
history is never rewritten.

## Pull requests

- One concern per PR, title in the same `type(scope): description` form.
- Fill in the [template](.github/pull_request_template.md): what changed and why, and how you
  tested it.
- Run the [verification checks](docs/operations/development.md#verification) before merge. CI runs
  only by hand (`gh workflow run ci.yml --ref <branch>`); `main` requires no status check.

## Releases

Maintainers publish the macOS app DMGs and CLI archives as GitHub Releases of this repository.
The rules are in the [release guide](docs/operations/release.md); the latest build is on the
[Releases page](https://github.com/mxrsv/tinysift/releases).
