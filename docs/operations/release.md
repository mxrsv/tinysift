# Releases

> For maintainers. Users download TinySift from the
> [Releases page](https://github.com/mxrsv/tinysift/releases).

This public repository (`mxrsv/tinysift`) hosts the source, build scripts, signed TinySift Mac app
DMGs, and signed archives of the [command-line tool](#the-command-line-tool). The app is released
[from the maintainer's Mac](#release-on-the-maintainers-mac); [GitHub's Macs](#release-on-github) are the way out when that Mac
cannot do it. Both run [`release-app.sh`](../../scripts/release-app.sh). The command-line tool is signed on the maintainer's Mac only.

> **Historical tags:** `app-v0.4.0` through `app-v0.11.1` are core-only snapshots from before the
> native SwiftUI macOS app source merged into this public repository. Releases after that point tag
> the full monorepo commit containing both Rust core and macOS app sources.

## App release naming

| Item | Rule | Example |
| --- | --- | --- |
| Tag | `app-v<MAJOR>.<MINOR>.<PATCH>`, on the exact monorepo commit of `main` built into the DMG | `app-v0.12.0` |
| Title | `TinySift app <version>` | `TinySift app 0.12.0` |
| Asset | exactly one `TinySift-<version>.dmg` containing `TinySift.app`, `Applications` symlink, `LICENSE`, and `THIRD-PARTY-NOTICES.md` | `TinySift-0.12.0.dmg` |
| Flag | a full release, never a pre-release, so the newest app release is GitHub's "Latest" | |

Versions follow [SemVer](https://semver.org). The app version is independent of the crate
versions in [Cargo.toml](../../Cargo.toml); never reuse or move a published tag.

## Close the list first

Before a release starts, the maintainer agrees to a list of the pull requests it holds. From then on the list only shrinks
(maintainer, 2026-12-29, for every version after 0.17.5):

- A pull request that is not merged, reviewed and tried in the app when the release starts moves to the next version. The release
  never waits for it, and a new idea goes to the next list.
- A merged change that fails its try is reverted or switched off, and moves too. Only a fix for a defect the release itself would
  ship may join a closed list.
- From the start of the release until its tag, nothing else is merged into `main`. A run on GitHub builds the commit it
  started on, so a fix found before the approval means rejecting `publish`, merging the fix and starting a new run.
- The report for approval names what moved, so nothing is lost.
- Once the list is closed, set `WhatsNewRelease.latest` in [`WhatsNew.swift`](../../macos/Sources/Tiny/WhatsNew.swift) to this version and its one to three things
  worth opening, with what is switched on for it, and merge that before `prepare`. A version with only fixes leaves the last one's as they are.
  If the version number changes, change it there too: the app says it beside its name.

Why: gathering pull requests up to the last hour, then trying them all at once, took most of the time of 0.17.4 and 0.17.5.
Nothing checks this.

## Release on the maintainer's Mac

Every step runs on the maintainer's signing Mac: checks, build, signing, notarization and publishing (maintainer, 2026-12-30).
Why: 0.17.7 waited for a GitHub Mac that never came. From a checkout of `mxrsv/tinysift` with `TINY_SITE_PATH` pointing to the
private website checkout (default `../tiny-cli/site`):

```bash
scripts/release-app.sh doctor
scripts/release-app.sh ship <version>
# Review the dry-run diff and finish notes in ~/.tinysift-release/<version>/notes.md
scripts/release-app.sh publish <version>
```

Preparing needs the maintainer's word for that version, and `publish` needs it again, once they know what the release holds.

The goal is under 10 minutes of machine time, from `ship` to the update being offered, without the time spent reading, trying screens and approving:

- `prepare` runs the Rust checks and the [native checks](#check-on-the-maintainers-mac) beside the build, in a worktree of their own.
  It leaves a DMG only when both passed. A failed or interrupted build stops them. A check that failed while the build ran may have
  lacked the machine: run [`check`](#check-on-the-maintainers-mac) alone before calling it flaky, then `prepare` again.
- The Rust bridge is compiled for both processors in one run, and the app for both side by side, on a Mac with at least 8 cores and 16 GB.
- Every version builds in `~/.tinysift-release/src` and is checked in `~/.tinysift-release/checks/src`. Both move to the new commit and
  keep what is compiled, so only one `prepare`, `check` or `publish` runs at a time; a second one stops at once. To build from nothing, delete those two folders. Each version keeps its DMG, notes, log and debug symbols in
  `~/.tinysift-release/<version>`.
- Two parts are not ours to shorten: Apple's notarization (33 to 42 s in 0.17.2 to 0.17.7, longer on a bad day) and the website going live after
  the feed is pushed (about 30 s in 0.17.7).
- 0.17.7, with every step after the other and no native checks, took 10 min 22 s for `prepare` and 1 min 4 s for `publish`. Measured on that Mac
  on 2026-12-30: build and signing 4 to 5 min, the checks beside them 5 min 20 s. The DMG and Apple add about a minute to the first of the two.

The work folder is `~/.tinysift-release`, outside `~/Library/Caches`, whose folders Smart Clean lists: one tick would take the
build. Releases up to 0.17.1 used `~/Library/Caches/tinysift-release`; nothing reads it now.

`prepare --full` adds the packaged app and every scene, and `--skip-checks` leaves the native checks out for that one version; use either only
when the maintainer asks.

## Check on the maintainer's Mac

`prepare` runs the native checks itself. To know their result before the release starts, or to release [on GitHub](#release-on-github), run
them alone once the list is merged:

```bash
scripts/release-app.sh check
```

It runs `test-native.sh --quick --dev-app` (lint, repository rules, a debug build and the logic tests) on the tip of `main`, in a clean
worktree of its own under `~/.tinysift-release/checks`, and records the result on that commit as the GitHub commit status `mac-checks`.
The debug build is a development build, scenes included: no other step of a release compiles one, and 0.17.8 shipped from a commit whose
development build did not compile. The app without the scenes is compiled only by the distribution build, in `prepare`, so code that
needs a scene-only symbol passes `check` and stops there. It never takes the mouse and needs nobody at the Mac.

- `release.yml` and `prepare` accept a `mac-checks` success on exactly the commit they build, recorded by the maintainer's own login
  ([`mac_checks`](../../scripts/release-policy.py)). A commit merged after it needs a new run. The newest record counts: a new run
  withdraws the earlier success until it ends, and an interrupted one records no result (an earlier failure still stands). `prepare` records its own run the same way.
- Without a result from the Mac, a green full CI run on `main` with the same native inputs counts too. It never outweighs a failure there. Nobody needs to start one for a release.
- It does not render the scenes, look for cut-off text in them, or run the packaged development app and its scene list check
  (`test-native.sh --packaged-only`), and nothing else in a release does. The release app itself still gets the smoke test. The [app tour](#app-tour) opens every
  screen on GitHub, and the [screens that changed](#try-the-screens-that-changed) are tried by hand.
- The Rust checks are not part of it: they run beside the build in `release.yml`'s `rust` job, where nobody waits for them. A release
  built on the maintainer's Mac runs them there, in `prepare`.
- The status is a record, not a lock: whoever can use the maintainer's login can write one. The approval of `publish` is what protects a release.

## Release on GitHub

For when the maintainer's Mac cannot release. It takes longer and may wait for a Mac: GitHub cancels a job that got none in 15 minutes.

[release.yml](../../.github/workflows/release.yml) runs by hand, on `main` only, in five jobs, once the
[native checks passed on the maintainer's Mac](#check-on-the-maintainers-mac):

| Job | What it does | What it can reach |
| --- | --- | --- |
| `check` | refuses a commit whose native checks did not pass (unless [they are skipped](#skip-the-native-checks-for-one-version)), notes that are empty or hold a `<placeholder>`, and environments that are not set up as below | nothing |
| `rust` | the same Rust checks as [CI](../../AGENTS.md#ci), the deletion tests among them, beside `build`, which takes longer; `publish` waits for it | nothing |
| `build` | `release-app.sh prepare`: builds, signs, notarizes and checks the DMG, then shows the notes, commit and SHA-256 on the run's page | the `release-signing` environment |
| `try` | opens that DMG on a clean Mac and goes through every screen ([app tour](#app-tour)); the approval is asked for once it is over | nothing |
| `publish` | waits for the maintainer's approval, then runs `release-app.sh publish --dry-run` and `publish` on that exact DMG | the `release-publish` environment |

```bash
gh workflow run release.yml -R mxrsv/tinysift --ref main -f version=<version> -F notes=@notes.md
```

Starting it is preparing a release: it needs the maintainer's word for that version. Only the maintainer approves `publish`,
on the run's page or in the GitHub mobile app (**Review deployments**). An agent never approves or bypasses it, and never changes the
environments or their secrets, even where the maintainer's login on their Mac would let it.

- The DMG is built beside the `rust` job, so it is signed and in the run's public artifact even when a Rust check then fails. `publish` does
  not run in that case.
- The DMG is in the run's `release` artifact. Artifacts of a public repository are public, so anyone signed in to GitHub can download
  it before the approval.
- Read the tour's report on the run's page and look through its `app-tour` pictures before approving. A failed tour does not stop the
  release; it is for the maintainer to weigh.
- To stop a release, reject `publish`. Nothing has been published at that point.
- If `publish` fails, use **Re-run failed jobs** and approve again: it finds what is already out and does the rest. Never start a second
  run for that version, and never use **Re-run all jobs**: both build a different DMG, which is refused once the release exists. If the run can
  no longer be re-run (30 days), finish from the signing Mac: put its `release` artifact in `~/.tinysift-release/<version>/`, then `publish`.
- The `build` job compiles the locked crates while the certificate is on the runner, as a build on the signing Mac does. A
  dependency update is therefore reviewed before a release takes it.
- Do not merge changes to `.github/workflows/` between the start and the approval: GitHub refuses to tag an older commit whose
  workflows differ, unless the token may write workflows, and `RELEASE_TOKEN` may not.
- The `symbols-and-log` artifact holds the debug symbols a crash report needs. GitHub deletes it after 90 days, so download it.
- It uses the `xcode-27` runner and the Xcode named in `DEVELOPER_DIR`. Raise that by hand, in `try-app.yml` too: the SDK decides how macOS draws the app.
- It never posts on Discord. Gatekeeper may be off on GitHub's Macs, so its `spctl` check proves nothing there; the notarization ticket is
  still checked, and so is [a real install](#app-release-checklist) on another Mac, by hand.

### Skip the native checks for one version

When the maintainer says to skip them for a version, add `-f skip_ci=true` to the command above. That word covers one version, never the
next one. The `rust` job still runs and still stops `publish`. The run's page says that the native checks were skipped, and shows
the result from the Mac and any CI run on that commit, a failed one too.

### Set up once

The maintainer does this, on the signing Mac. No secret goes through an agent, a chat or a file in the repository.

1. Create both environments. `release-publish` waits for the maintainer; both accept `main` only. The workflow refuses to run without
   these limits ([`release_environments`](../../scripts/release-policy.py)).

   ```bash
   REPO=mxrsv/tinysift
   ME="$(gh api user --jq .id)"
   LIMIT='"deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}'
   echo "{$LIMIT}" | gh api -X PUT "repos/$REPO/environments/release-signing" --input -
   echo "{$LIMIT,\"reviewers\":[{\"type\":\"User\",\"id\":$ME}]}" | gh api -X PUT "repos/$REPO/environments/release-publish" --input -
   for name in release-signing release-publish; do
     gh api -X POST "repos/$REPO/environments/$name/deployment-branch-policies" -f name=main -f type=branch
   done
   ```

2. Add the secrets below with `gh secret set <NAME> -R mxrsv/tinysift --env <environment>`, which asks for the value, or takes a file
   with `< file`. Delete the exported files afterwards.

| Secret | Environment | What it is |
| --- | --- | --- |
| `DEVELOPER_ID_P12` | `release-signing` | the Developer ID Application certificate with its private key, exported from Keychain Access as `.p12`, in base64 (`base64 -i certificate.p12`) |
| `DEVELOPER_ID_P12_PASSWORD` | `release-signing` | the password given to that export |
| `NOTARY_KEY_P8` | `release-signing` | the App Store Connect API key file, `AuthKey_<KEY_ID>.p8` |
| `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID` | `release-signing` | that key's ID and the team's issuer ID, from App Store Connect > Users and Access > Integrations |
| `SPARKLE_PRIVATE_KEY` | `release-publish` | the key that signs updates: `macos/.build/artifacts/sparkle/Sparkle/bin/generate_keys --account tinysift -x <file>` |
| `RELEASE_TOKEN` | `release-publish` | a fine-grained GitHub token of the maintainer for `mxrsv/tinysift`, `mxrsv/tinycore` and `mxrsv/homebrew-tap` only, with **Contents: read and write** and **Actions: read** |

`RELEASE_TOKEN` is the maintainer's own because only a repository admin may create an `app-v*` tag. It expires: make a new one then. If the
certificate or a key may have leaked, revoke it (Apple Developer, App Store Connect, GitHub) before anything else. The Sparkle key cannot be
revoked: every installed copy trusts it, so it stays in the environment that waits for approval.

## App tour

[`try-app.sh`](../../scripts/try-app.sh) opens a build and uses it from outside, with real clicks: the welcome cards, every board tile
and its sheet, the scans, the popovers, Search, each Settings section, the menu bar item, closing, reopening and quitting. It then
does it again as a later launch with Full Disk Access. It fails on a crash, a hang, a control that is missing or does nothing, a blank
window, a scan that fails or does not end, one that misses the large file, copies or project the script planted, and a tour that broke
off. It leaves a report and a picture of every stop; a ⚠️ in the report does not fail it, so read those too.

```bash
gh workflow run try-app.yml -R mxrsv/tinysift --ref main -f version=0.17.4   # a released version
gh workflow run try-app.yml -R mxrsv/tinysift --ref <branch>                 # a branch, with unreleased features off
gh run download <run id> -R mxrsv/tinysift -n app-tour -D <folder>
```

- Starting it by hand follows the [CI rule](../../AGENTS.md#ci): when the maintainer asks.
- It runs in a virtual machine only and refuses a real Mac, because it takes the mouse and scans the disk. Throw the machine away after.
- It presses only what `Allowed` in [`app-tour.swift`](../../scripts/app-tour.swift) names, none of which cleans, deletes, uninstalls or
  changes a setting; it answers no to automatic update checks. A new tile, sheet or Settings section needs its stop there. A renamed button fails the tour until its name is updated.
- In a release run a failed tour leaves the whole run red even after a good publish. "Re-run failed jobs" then tours again and asks for
  the approval again, so after a publish leave it red. To repeat a tour that waits for approval, reject first, then re-run.
- A branch is built with the releases' Xcode. The same source built with another one can behave differently, so judge a build by how it was made.
- On GitHub's Macs the app sees Full Disk Access from its first launch (2026-12-29), so what it shows someone without access is not tried.
- It cannot see what only looks wrong, so the pictures still need eyes. It does not check cleaning, uninstalling, updating, Gatekeeper's
  first-open question or an Intel Mac.

## App release checklist

### Try the screens that changed

Before every `publish`, try the app from the prepared DMG, copied under a bundle identifier of its own with no update feed, in the real
window. Try only what the release changed (maintainer, 2026-12-30). Nothing checks this.

- List the screens from the diff since the last release's tag: `git diff --stat app-v<last>..<commit> -- macos/Sources`. A change to a
  shared part (a row, a button, a colour, the sheet frame) counts for two or three screens that show it, not for all of them. A change in
  the core counts for the screen that shows its result.
- Open each of those screens. Where a scan or a deletion changed, scan, then stop at the confirmation: read what is ticked ahead and what
  the dialog says, and cancel. Never clean, uninstall or update the maintainer's own files and apps.
- Check each sentence of `notes.md` that names a screen in the app.
- When no screen changed, skip the try and say so in the report. The smoke test and the app tour still start the app.

A defect in what gets ticked, moved or replaced, or a crash, stops the release. The report names the changed screens and any that was not opened. If only the
maintainer's Mac can do it, ask them once to leave it alone for a few minutes; only the maintainer can skip this.
Why: 0.17.3 was held back by this look, which found Smart Clean's confirmation leaving out an app it skipped.

What the release pipeline enforces ([`release-policy.py`](../../scripts/release-policy.py)):

1. **Single-repo clean provenance.** `prepare` checks out `origin/main` into a clean detached
   worktree outside the working checkout, verifies the native and Rust checks (or runs
   them on a second clean worktree of the same commit), requires `cargo-about` for third-party
   notices, and verifies the worktree stays clean before and after the build.
2. **Signed, notarized and stapled DMG.** `build-native-app.sh --distribution` signs Sparkle
   helpers and `TinySift.app` with hardened runtime and embeds `SUFeedURL` / `SUPublicEDKey` from
   `macos/Resources/Updates.plist` (never from shell overrides). `package-dmg.sh` bundles
   `TinySift.app`, `LICENSE`, and `THIRD-PARTY-NOTICES.md` (Rust FFI crates + Sparkle license),
   signs, notarizes and staples the DMG. The app is universal (Apple silicon and Intel), so the
   signing Mac needs `rustup target add x86_64-apple-darwin`, which `doctor` checks. `prepare` starts
   the Intel half under Rosetta when the Mac has it; that does not replace a check on an Intel Mac.
   Verify manually if needed:

   ```bash
   codesign --verify --deep --strict --verbose=2 TinySift-<version>.dmg
   xcrun stapler validate TinySift-<version>.dmg
   spctl --assess --type open --context context:primary-signature -v TinySift-<version>.dmg
   ```

3. **Mounted DMG verification.** `verify_dmg` mounts the DMG read-only and confirms `LICENSE`,
   `THIRD-PARTY-NOTICES.md`, `CFBundleShortVersionString`, `SUFeedURL`, `SUPublicEDKey`, and
   `TinySift.app/Contents/Resources/core-revision` match the exact prepared commit SHA, and that the
   app holds both `arm64` and `x86_64`.
4. **Real install check.** Install the DMG on a Mac other than the build machine and confirm it
   launches without a Gatekeeper warning; for an update release, verify an installed previous
   version updates to it in-app.
5. **Full GitHub release with Corresponding Source.** `publish` creates a full release (never
   `--prerelease`) on `mxrsv/tinysift` targeting the exact built commit SHA, with a Corresponding
   Source link (`https://github.com/mxrsv/tinysift/tree/app-v<version>`) and SHA-256 in the notes.
   Never change the DMG bytes after signing or publishing the checksum.
6. **Sparkle feed & changelog.** `publish` generates the signed Sparkle `appcast.xml` with phased
   rollout (`86400` s) and no `hardwareRequirements`, which would hide the update from Intel Macs, embeds `notes.md` in it as Markdown for the app's update window
   (a feed without those exact notes stops the publish), refreshes `releases.json` via `$TINY_SITE_PATH/scripts/sync-releases.mjs`,
   and pushes both atomically to the site repository.
7. **Homebrew cask.** `publish` updates `Casks/tinysift.rb` in
   [mxrsv/homebrew-tap](https://github.com/mxrsv/homebrew-tap) with the new `version` and `sha256`,
   and drops its `depends_on arch: :arm64` line.
   `brew livecheck --cask mxrsv/tap/tinysift` reports when the tap is behind the appcast.

## The command-line tool

The `tinysift` executable (typed as `sift`) is released from this repository on its own tags, apart
from the app.

| Item | Rule | Example |
| --- | --- | --- |
| Tag | `cli-v<MAJOR>.<MINOR>.<PATCH>`, equal to the workspace version in [Cargo.toml](../../Cargo.toml), on a commit of `main` whose Rust checks passed | `cli-v0.1.0` |
| Title | `TinySift CLI <version>` | `TinySift CLI 0.1.0` |
| Asset | exactly one `tinysift-<version>-aarch64-apple-darwin.tar.gz` holding `tinysift`, `LICENSE` and `THIRD-PARTY-NOTICES.md` | |
| Flag | `--latest=false`, always: "Latest" belongs to the app, and the README badge and download links read it | |

1. Raise `version` under `[workspace.package]` and merge that. On exactly the commit you release, `python3 scripts/check-deletion-calls.py`
   and the Rust checks (fmt, clippy, test) must pass. `prepare` of an [app release](#release-on-the-maintainers-mac) from the same commit
   runs the Rust checks, not the first one, and leaves `~/.tinysift-release/core-checks/<commit>` unless CI was already green on it.
   Without an app release, run them from [AGENTS.md](../../AGENTS.md#common-commands) on a clean checkout on that Mac.
2. Build the archive from a clean checkout of that commit with [release-cli.sh](../../scripts/release-cli.sh).
   It builds for Apple silicon, writes the notices from `Cargo.lock` with `cargo-about`
   ([accepted licences](../../about.toml)), signs with the Developer ID identity, notarizes and prints
   the SHA-256. It publishes nothing.

   ```bash
   scripts/release-cli.sh <version>
   ```

   `--no-notarize` is a rehearsal only. A bare executable cannot be stapled, so check the real
   archive the way a user meets it: download it in a browser on another Mac, unpack it and run
   `./tinysift --version`. Gatekeeper must not object.
3. Create the release. Never let it become "Latest":

   ```bash
   gh release create cli-v<version> target/dist/tinysift-<version>-aarch64-apple-darwin.tar.gz \
     --repo mxrsv/tinysift --target <commit> --title "TinySift CLI <version>" \
     --latest=false --notes-file notes.md
   gh release view --repo mxrsv/tinysift --json tagName   # must still print the newest app-v tag
   ```

4. Notes follow [Release notes](#release-notes) with a Corresponding Source link and the archive's
   hash on the `SHA-256:` line, and say once that `sift` and `tinysift` are the same tool.
5. Bump `Casks/tinysift-cli.rb` in [mxrsv/homebrew-tap](https://github.com/mxrsv/homebrew-tap): set
   `version` and `sha256` to the uploaded archive, then commit and push. It is a cask, not a
   formula: Homebrew treats a formula without a bottle as a source build and demands current
   Command Line Tools from every user. The cask links `tinysift`, and links `sift` only when no
   other `sift` is on the Mac. Check with `brew install --cask mxrsv/tap/tinysift-cli`.

Users get the new version with `brew upgrade --cask mxrsv/tap/tinysift-cli` once step 5 is pushed;
the CLI does not update itself. `brew livecheck --cask mxrsv/tap/tinysift-cli` reports when the tap
is behind the newest `cli-v` tag.

## Release notes

Items 1 to 4 are `notes.md`; `publish` adds 5 and 6 on GitHub only. The app's update window shows `notes.md` as Markdown,
so keep it to paragraphs, bullets, bold and links. Do not edit it once the GitHub release exists: a rerun of `publish`
does not update the notes there, so the two would differ.

Write in English, in this order:

1. One sentence naming the release (`TinySift 0.12.0 for Mac brings the full open-source app into mxrsv/tinysift.`).
2. User-visible changes as short bullets. No internal refactors.
3. Requirements: minimum macOS version and supported CPU architectures.
4. A **What the app sends** paragraph whenever network behavior changes.
5. A Corresponding Source line (`Corresponding source (GPL-3.0-only): https://github.com/mxrsv/tinysift/tree/app-v<version>`).
6. A `SHA-256:` line with the hash of the uploaded archive (`shasum -a 256 TinySift-<version>.dmg`).

## Problems after publishing

A bad release is superseded by a new patch version, not edited. Remove a published asset only if
it is unsafe, and say why in the next release's notes.
