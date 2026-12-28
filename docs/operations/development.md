# Development

> For maintainers and contributors. Using TinySift? See the [desktop guide](../user/desktop.md) or
> [CLI getting started](../user/getting-started.md).

Use Rust 1.91 or newer (the [lockfile](../../Cargo.lock) includes dependencies requiring it),
Swift 6.2 or newer (Xcode Command Line Tools), and Node.js 20+ on macOS 14+ (Apple silicon).
The [Rust workspace](../../Cargo.toml) contains engine, CLI and FFI, and [`macos/`](../../macos/Package.swift)
holds the native SwiftUI app; update their contracts together.

## Verification

### Rust engine, CLI and FFI

```bash
python3 scripts/check-deletion-calls.py
cargo fmt --all --check
cargo clippy --workspace --all-targets --locked -- -D warnings
cargo test --workspace --all-targets --locked
```

[`check-deletion-calls.py`](../../scripts/check-deletion-calls.py) fails a raw deletion call (`fs::remove_*`, `unlink`, `rmdir`)
in Rust code that ships unless its file is in [`deletion-call-sites.txt`](../../scripts/deletion-call-sites.txt); test-only code
is skipped. It also runs after each agent edit to a Rust file, through the hook in
[`.claude/settings.json`](../../.claude/settings.json).

After the scene renders, `test-native.sh` runs `Tiny --read-scene-text` once over every picture and
[`check-scene-text.py`](../../scripts/check-scene-text.py) on its output: a scene fails when its picture shows a text cut off with
"…" that is not marked [`mayCutOff()`](../../macos/Sources/Tiny/CutText.swift), is not the app's own copy (`Scanning…`) and is over
the scene's count in [`scene-cut-text.txt`](../../scripts/scene-cut-text.txt). A count is the larger of the maintainer's Mac and
the CI runner, which cut different texts in 12 scenes; lower a line when the check's `NOTE` asks for it on both. Counts only go down.

[`check-fix-tests.py`](../../scripts/check-fix-tests.py) asks a `fix` that changes shipping Rust for a test that fails without
it. It checks out the code before the fix under `target/fix-tests/`, lays only the fix's tests over it and runs the touched
crates' tests there, then runs the tests that failed on the fix itself. A failing test counts only when the fix adds or changes
it, or when the old code passes it without the fix's tests. It reads committed work (`--base`, `--head`), runs from the
[pre-push hook](../../.githooks/pre-push) and in CI's `fix-tests` job, and takes about a minute with a warm build.

### Native macOS app

Agents must follow the [local permission rule](../../AGENTS.md#map) for every invocation of
`scripts/test-native.sh`, including wrappers. They run in [hosted CI](../../AGENTS.md#ci), when the maintainer asks for a run.

```bash
node scripts/export-site-metadata.mjs --check
scripts/build-tiny-ffi.sh
scripts/test-native.sh
```

For an approved local run, use `scripts/test-native.sh --quick` during iteration to skip the packaged app smoke check and
off-screen snapshot renders (~2 min instead of ~6 min).

[CI](../../.github/workflows/ci.yml) runs on macOS only, the one platform TinySift ships on, and only
by hand: `gh workflow run ci.yml --ref <branch>` (never `pull_request_target`, with zero signing
secrets). Nothing runs on a push or a pull request, and `main` requires no status check: the
checks under [Verification](#verification) are the gate. Rust checks run with Rust 1.99.0; the `macos`
(`test-native.sh --quick`) and `macos-app` (`test-native.sh --packaged-only`: packaged app and scene
renders) jobs run side by side whenever the workflow's `NATIVE_PATHS` differ from where the
branch left `main` (always on `main`), `-f quick=true` skips `macos-app`, and `ci-gate` sums the run up.
In a quick run without a Rust input, `macos` passes `--no-app` and links the checks against `TinyEngine` alone, while `macos-build`
compiles the whole app beside it. Every other run compiles the app in `macos`: GitHub runs at most five macOS jobs of one account at
once, and a run with a Rust input already takes three or four.
`macos-app` uploads every scene picture as the run's `scenes` artifact, kept 14 days, a failed run's included
(`TINY_SCENE_KEEP_DIR` in [`test-native.sh`](../../scripts/test-native.sh)): `gh run download <run id> -n scenes -D <folder>`.
They are renders of fixture data; label them as renders, never as the running app. Every `SnapshotScene` must be listed in
[`scenes.sh`](../../scripts/scenes.sh), or [`check-scene-list.py`](../../scripts/check-scene-list.py) (`--quick`) fails: an unlisted
scene is never rendered, checked or uploaded.

A `UserDefaults` suite opened by a check or a scene is named `tinysift-…` (`tinysift-snapshot-…` in a scene): macOS keeps an empty file
in `~/Library/Preferences` for each, and [`sweep-test-preferences.sh`](../../scripts/sweep-test-preferences.sh) removes the ones
made since its mark, by that name. The mark lasts until the Mac restarts. CI fails when a run leaves one. Older files are not touched.

#### What a branch run reuses

A run on `main` builds and reads everything from scratch, because a release relies on it. A branch run saves the work its change
cannot affect, by the paths the [`changes` job](../../.github/workflows/ci.yml) finds:

- The native bridge (`macos/Generated`) comes from a cache keyed on `tiny-core`, `tiny-ffi`, the Cargo files, the bridge scripts,
  the Rust version and the runner image. [`build-tiny-ffi.sh`](../../scripts/build-tiny-ffi.sh) never reuses it in a distribution build.
- [`read-scene-text.py`](../../scripts/read-scene-text.py) reads only the scene pictures that differ from ones already read.
  [`check-scene-text.py`](../../scripts/check-scene-text.py) still judges every scene.
- When only app code changed, `macos-app` draws the scenes from a debug build (`TINY_BUILD_CONFIG=debug`), which draws the same
  pictures, and the `macos` job makes the release build and checks the packaged app beside it. A change to Rust, the package,
  resources, the build scripts or the workflow draws from the release build, made universal (`TINY_UNIVERSAL=1`): the one place CI
  compiles the app for Intel. The scenes run its Apple silicon half.
- The `rust` and `fix-tests` jobs run only for a Rust input.
- When the `macos` job fails, `stop-early` cancels the run to free its runner. GitHub shows that run as cancelled.

The [CLI smoke tests](../../crates/tiny/tests/) use dry runs and owned disposable processes;
native tests use [`FakeCleanEngine`](../../macos/Tests/TinyTests/FakeCleanEngine.swift). Tests
must never delete real user data. A real home-directory discovery can take several minutes.

Deletion as administrator is tested without ever asking for it. The path checks run alone, and
the constant script runs through the real `/usr/bin/osascript` only with its administrator clause
removed, on temporary folders the tests create
([tests](../../crates/tiny-core/src/clean/elevated_delete/tests.rs)). `OsascriptDelete` is never
built in a test, and `clean_remove`, the only place that builds it, panics under `cfg!(test)`: run
the FFI path through `remove_clean` with fake sinks.

## Building the native app locally

```bash
scripts/build-native-app.sh
open "macos/.build/TinySift Dev.app"
```

For fast incremental Swift rebuilds (~30 s) when FFI types have not changed:

```bash
swift build --package-path macos -Xswiftc -DTINY_SNAPSHOTS
cp "$(swift build --package-path macos -Xswiftc -DTINY_SNAPSHOTS --show-bin-path)/Tiny" \
  "macos/.build/TinySift Dev.app/Contents/MacOS/Tiny"
```

Each dev build is labelled with its worktree slug (or branch) and short commit, so several open at once can be told
apart: the Dock and Cmd-Tab show `TinySift Dev · <name>`, the Dock icon carries `<name>` as a badge, and the sidebar shows `<name> · <commit>` under the logo. Set
`TINY_DEV_LABEL=<text>` to pick the label yourself. Distribution builds carry no label.

Dev and canary builds have a **Develop** menu in the menu bar ([`DevelopMenu`](../../macos/Sources/Tiny/DevelopMenu.swift)). Under
Unreleased Features it turns each feature that is not on for release off and on again ([`DevFlags`](../../macos/Sources/Tiny/DevFlags.swift)):

- Every switch starts on. The choice is stored per bundle id, so the dev app and the canary keep their own.
- The Docker page and the menu bar toasts come and go at once. The widget board builds the whole window at launch, so a change to it shows a
  `Relaunch to Apply` item, and the next launch takes it.
- A distribution build has no menu and keeps every switch off whatever is stored. Scenes, the stage tour and the native checks
  read no stored choice, so a render never follows the menu.

Run `scripts/create-dev-signing-identity.sh` once if you want macOS Full Disk Access and Automation
grants for `TinySift Dev.app` to persist across rebuilds instead of re-signing ad-hoc.

## Canary build

The canary is the maintainer's everyday copy of the current checkout, installed beside the released app:

```bash
git switch main && git pull --ff-only
scripts/build-native-app.sh --canary
ditto "macos/.build/TinySift Canary.app" "/Applications/TinySift Canary.app"
```

- It is `TinySift Canary` (`com.mxrsv.tinysift.canary`): its own settings, clean-run records and in-flight markers (keyed by
  bundle id), its own Full Disk Access and Automation grants, and the Dock badge `canary` with the commit under the sidebar
  logo. The Claude limits tap's folder (`~/Library/Application Support/TinySift`) is shared with every build.
- It compiles `TINY_UNRELEASED`, which turns on the switches of features not yet on for release (the Docker sheet, menu bar
  toasts, agent worktrees on the Projects sheet, folders found by name in the uninstall review, the Smart Clean sheet's list while it scans, the blue of a tool's tile by the size it found; the Develop menu turns them off), and leaves out the snapshot scenes, fixtures and smoke hooks.
  toasts, agent worktrees on the Projects sheet, folders found by name in the uninstall review, the Smart Clean sheet's summary, build output in Smart Clean, the Smart Clean sheet's list while it scans, the blue of a tool's tile by the size it found, Put Back after a Smart Clean; the Develop menu turns them off), and leaves out the snapshot scenes, fixtures and smoke hooks.
- It has no update feed, so the released app never replaces it: rebuild it to move it forward. Its version is the last
  `app-v*` tag and its build number the commit count; set `TINY_VERSION` or `TINY_BUILD_NUMBER` to override them.
- It is signed with the local development identity like a dev build, not notarized, and never published.
- Quit it before copying a new build over it.

## FFI bridge

Run [build-tiny-ffi.sh](../../scripts/build-tiny-ffi.sh) (which wraps
[build-ffi.sh](../../scripts/build-ffi.sh)) whenever `crates/tiny-ffi` changes:

```bash
scripts/build-tiny-ffi.sh
```

The builder uses the native Rust host target and this repository's `target/`, ignoring
`CARGO_TARGET_DIR`/`CARGO_BUILD_TARGET` overrides. It first builds the static archive without
`bindgen` or `test-hooks`, then generates bindings from that archive into `macos/Generated/`
(`libtiny_ffi.a`, `tiny_ffi.swift`, `tiny_ffiFFI.h`, `module.modulemap`, `core-revision`) and
copies `tiny_ffi.swift` into `macos/Sources/TinyEngine/tiny_ffi.swift`. Distribution builds
(`TINY_DISTRIBUTION=1`) require a clean working tree before and after compilation.

### The local bridge cache

On a Mac, [`build-tiny-ffi.sh`](../../scripts/build-tiny-ffi.sh) keeps finished bridges in `~/Library/Caches/tinysift-build`, about
60 MB each, so a worktree whose Rust matches one already built compiles nothing and gets no `target/` from it.

- The key covers `tiny-core`, `tiny-ffi`, the Cargo files and the bridge scripts as they are on disk (uncommitted edits
  included), the Rust, C and SDK versions, and the Cargo settings and variables read from outside the checkout.
- The binding generator is cached as one binary, so a miss leaves only the release build in the worktree's `target/`.
- The 12 bridges and 3 generators used last are kept. The folder is safe to delete when no build is running.
- A universal bridge (`TINY_UNIVERSAL=1`) has its own entry, so it never replaces the one for this Mac alone.
- A distribution build and CI never use it. `TINY_FFI_CACHE=` (empty) turns it off for one build; an absolute path moves it.
- [`test-ffi-cache.py`](../../scripts/test-ffi-cache.py) checks all of this over a stand-in `cargo`.

New record fields and options come with defaults, but a new enum case breaks an exhaustive Swift
`switch`. Regenerate the bindings and handle every case when extending the interface.

Rust tests cover the [session](../../crates/tiny-ffi/src/session.rs) and
[cleanup boundary](../../crates/tiny-ffi/src/clean.rs). Read the
[native safety contract](../internals/clean.md) and [architecture](../internals/overview.md)
before extending the interface.

## Site metadata

[`scripts/export-site-metadata.mjs`](../../scripts/export-site-metadata.mjs) reads
[`CleanCatalog.swift`](../../macos/Sources/Tiny/CleanCatalog.swift) and
[`AgentSessions.swift`](../../macos/Sources/Tiny/AgentSessions.swift) and writes
[`docs/app-metadata.json`](../app-metadata.json). Run it whenever Clean categories or detected
agent tools change; CI verifies it with `--check`.

## Repository names

This public monorepo is `mxrsv/tinysift` and holds the Rust engine, `sift` CLI, `tiny-ffi` bridge,
native macOS app, and GitHub Releases for both the app DMG and CLI archives.
The marketing website (`tinysift.app`, including the Sparkle `appcast.xml` feed and `releases.json`)
lives in a separate private site repository (`../tiny-cli/site` locally, configurable
via `TINY_SITE_PATH` in [`release-app.sh`](../../scripts/release-app.sh)).
