> Global standard: ~/.claude v2026-10-04.

# TinySift

Open-source monorepo (`mxrsv/tinysift`, GPL-3.0-only) containing the Rust engine
([`tiny-core`](crates/tiny-core/src/lib.rs)), the [`sift` CLI](crates/tiny/src/main.rs),
the [`tiny-ffi` UniFFI boundary](crates/tiny-ffi/src/lib.rs), and the native SwiftUI macOS app
([`macos/`](macos/Package.swift)). Start with [docs](docs/README.md).
The marketing website (`site/`) stays in a separate private site repository (`../tiny-cli/site`
locally) and syncs app metadata from [`docs/app-metadata.json`](docs/app-metadata.json).

## Rules that protect user data and readings

File deletion:

- Treat `uninstall --hard -y` as permanent with no prompt: it deletes the app and its leftovers on the flags alone, so run it only with `--dry-run`.
- Do not describe Move to Trash as recoverable: Finder may delete later, so skip paths off the home volume.
- A category that runs its tool ignores Trash (`pnpm`, `uv` when it is found, `docker`, `homebrew` and others); `sift clean` names them through `removed_for_good` in `providers/mod.rs`, so add a new tool-backed id to its test.
- Register a new category in every registry function and the `SECTIONS` test, because `category_family` panics on an unknown id.
- Repeat the fingerprint, home-volume and root checks right before acting and pin the deletion root to the fingerprinted device and inode, or a replaced folder or a mounted disk image at the path gets deleted.
- Permanent deletion refuses symlinked ancestors; tests canonicalize their own fixture roots, never production cleanup targets.
- Pass administrator-deletion paths after `--` through `quoted form of`, and never splice a name into the script.
- A root cache has no Trash and no unprivileged retry: a cancelled administrator deletion is final for that run.

Details and the rest: [docs/internals/traps.md#deletion](docs/internals/traps.md#deletion), [docs/internals/traps.md#administrator-deletion](docs/internals/traps.md#administrator-deletion).

Scan and readings:

- Skip `/System/Volumes/Data` from every root above it (`/`, `/System`, `/System/Volumes`), or the data volume counts twice.
- `unreadable` and `depth_limited` make `bytes` a lower bound and set `incomplete`; `omitted_*` only hides entries still in the totals.
- Take every number in Storage's summary from one measurement; mixing a fresh capacity sample with saved group sizes contradicts the bar.
- Read an APFS volume's own use from `ATTR_VOL_SPACEUSED`, never `f_blocks - f_bfree` (that is the whole container's use).
- File an `EPERM` outside the home under `Refusal::System` (System Integrity Protection), so the app never promises Full Disk Access will measure it.
- Count a full clone family and a hard-linked inode once, at the end, never by summing `private_size` over the volume.
- Convert `proc_pid_rusage` times through `mach_timebase_info`; raw they read 41 times too small on Apple silicon.
- Look up `responsibility_get_pid_responsible_for_pid` with `dlsym` and keep a fallback for `None`.

Details and the rest: [docs/internals/traps.md#storage-scan](docs/internals/traps.md#storage-scan), [#disk-breakdown](docs/internals/traps.md#disk-breakdown), [#process-readings](docs/internals/traps.md#process-readings).

## Map

- Before choosing where code goes, read this: the public monorepo holds the Rust engine, the `sift` CLI, the FFI, the native macOS SwiftUI app, app/CLI release scripts, and public Releases; the marketing website (`site/`) lives in a separate private site repository.
- Before editing code, find its home: [`tiny-core`](crates/tiny-core/src/) runs every operation; [`tiny`](crates/tiny/src/) (`sift`) parses, prints and draws the [TUI](crates/tiny/src/tui/); [`tiny-ffi`](crates/tiny-ffi/src/) owns records, consent and the session gate; [`macos/`](macos/Package.swift) holds the native SwiftUI app; [`scripts/`](scripts/) builds bindings, dev/distribution apps, and CLI archives. `sift` calls core directly; the app reaches core only through the [`Engine` actor](macos/Sources/TinyEngine/Engine.swift), which holds one [`TinySession`](crates/tiny-ffi/src/session.rs) and calls it through the generated bindings.
- Before adding a command or FFI method, read [adding a command](docs/internals/overview.md#adding-a-command), then [native macOS app](docs/operations/development.md#native-macos-app) for bindings.
- Before touching clean or uninstall (paths, categories, Trash/delete routes, consent), read the [clean contract](docs/internals/clean.md) and [deletion traps](docs/internals/traps.md#deletion).
- Before touching `scan`, Storage, disk or process readings, read [traps](docs/internals/traps.md#storage-scan) and [platform](docs/internals/overview.md#platform) (thread pools, macOS tools).
- Before changing CLI flags, output, TUI or `--json` keys, read the command's [user guide](docs/README.md#user-guides) (keys: [scan](docs/user/scan.md#json-output), [processes](docs/user/processes.md#reading-the-list)) and the README [command table](README.md#commands), and update them in the same commit.
- When you meet a term, read the one [glossary](docs/internals/glossary.md). Before a release (app DMG or CLI archive), read the [release guide](docs/operations/release.md). Before a commit or PR, read [CONTRIBUTING](CONTRIBUTING.md#commits).
- Before saying a fix to shipping Rust is done, commit it and run `python3 scripts/check-fix-tests.py`, or push where
  `git config core.hooksPath` prints `.githooks`, whose pre-push hook runs it: its tests must fail on the code before it.
- On the maintainer's Mac, run the native checks (`scripts/test-native.sh`) only to prepare a release the maintainer asked for, through
  [`release-app.sh check`](docs/operations/release.md#check-on-the-maintainers-mac) or `prepare`: no further question, one run per release commit.
  For anything else (a pull request, a build, snapshot scenes, `--packaged-only`, overnight work), run them there only when the maintainer
  asks first, and never propose it. Why: a release waited long for GitHub's Macs, and the quick checks take minutes there (owner, 2026-12-30).
- Never merge a pull request, or ask or suggest that the maintainer merge it, until its body records the review its level needs. Pick the
  level in the [review guide](docs/operations/review.md) by what the code touches; what to flag is in [REVIEW.md](REVIEW.md).
  - The `Review` part names the level and why, and the commit reviewed. Anything the pull request changed after that commit, rules and docs
    included, is unreviewed: review that diff first. A merge of `main` without conflicts does not count.
  - A record is not permission: every important finding is fixed or answered with a reason, and the
    [review guide](docs/operations/review.md#pick-the-level) says who merges.
  - Level None needs no review, but the body still says `None` and why.
  - Until then, every report on the pull request says `not reviewed`. If the maintainer asks to merge it and has not been told that, say so
    once and wait for their answer. If they still want it, write `not reviewed, merged on the maintainer's decision` in the `Review` part, then merge.
  Why: #262 was merged with no review, and its body did not say so (owner, 2026-12-24).
- Before saying a task is done, run the checks its diff against `origin/main` can break, once, on the final commit, and name in the report
  the ones left out and why:
  - `crates/**`, `Cargo.*`, a Rust, rustfmt or clippy config file, `scripts/check-deletion-calls.py` or `scripts/deletion-call-sites.txt`: `python3 scripts/check-deletion-calls.py`,
    `cargo fmt --all --check`, `cargo clippy --workspace --all-targets --locked -- -D warnings` and
    `cargo test --workspace --all-targets --locked`. While iterating, run only the tests you touch (`cargo test -p <package> <name>`).
  - `CleanCatalog.swift`, `AgentSessions.swift` or `docs/app-metadata.json`: `node scripts/export-site-metadata.mjs --check`.
  - `macos/**`: `scripts/build-native-app.sh`, which compiles the app and runs none of its checks. The native checks run before a release, or in
    [CI](#ci) when the maintainer asks; until then the PR and the report say `native checks: not run`.
  - `scripts/release*`, `scripts/package-dmg.sh`, `scripts/test-release-safety.py`, `ci.yml` or `release.yml`: `python3 scripts/test-release-safety.py` (no CI job runs it).
  - `scripts/build-ffi.sh` or `scripts/build-tiny-ffi.sh`: `python3 scripts/test-ffi-cache.py` (seconds, compiles nothing; no CI job
    runs it), then `scripts/build-tiny-ffi.sh` once for real.
  - `.githooks/**`: the changed hook by hand, on an input it must refuse and one it must pass.
  - Anything else (docs, specs): the commit hooks alone; no cargo and no CI.
  Why: two thirds of commits touch only `macos/` and a third only docs, and no Rust test reads a file outside `crates/` (2026-12-22).
- Drive `cargo run -p tinysift -- clean`/`uninstall` only with `--dry-run` ([verification](docs/operations/development.md#verification)).
- Before touching any area the traps file lists (deletion, cleanup sizes, desktop protection, running locally, scan, disk breakdown, process readings, login items, native integration), read [docs/internals/traps.md](docs/internals/traps.md).
- Before editing the desktop app (`macos/`), read [architecture](docs/internals/desktop-overview.md), [cleanup on top of the contract](docs/internals/desktop-clean.md) and [build traps](docs/internals/desktop-traps.md).
- Before changing any UI or visual rule, read [DESIGN.md](DESIGN.md) and the [desktop guide](docs/user/desktop.md).
- Before editing `../tiny-cli` (the private site and marketing repo), read `../tiny-cli/AGENTS.md`.

## Common commands

Needs macOS 14+ on Apple silicon, Rust 1.91+ and Swift 6.2+ ([build from source](README.md#build-from-source)).

| Command | Purpose |
| --- | --- |
| `cargo fmt --all --check` | Rust formatting check |
| `python3 scripts/check-deletion-calls.py` | Shipping Rust deletes files only at the sites in `scripts/deletion-call-sites.txt` |
| `python3 scripts/check-fix-tests.py` | A committed `fix` to shipping Rust has a test that fails on the code before it and passes after (about a minute) |
| `cargo test --workspace --all-targets --locked` | Rust and CLI tests |
| `cargo test -p tiny-core <name>` | Only one package's tests whose path contains `<name>`; the packages are `tiny-core`, `tinysift` (`sift`) and `tiny-ffi` |
| `cargo clippy --workspace --all-targets --locked -- -D warnings` | Rust lint |
| `cargo run -p tinysift -- clean --dry-run` | Read-only cleanup discovery |
| `scripts/build-tiny-ffi.sh` | Build static `libtiny_ffi.a` and regenerate `macos/Sources/TinyEngine/tiny_ffi.swift`; reuses a bridge another worktree built from the same Rust ([cache](docs/operations/development.md#the-local-bridge-cache)) |
| `scripts/build-native-app.sh` | Build and locally sign `macos/.build/TinySift Dev.app` |
| `open "macos/.build/TinySift Dev.app"` | Launch the dev app locally |
| `swift build --package-path macos -Xswiftc -DTINY_SNAPSHOTS` then `cp "$(swift build --package-path macos -Xswiftc -DTINY_SNAPSHOTS --show-bin-path)/Tiny" "macos/.build/TinySift Dev.app/Contents/MacOS/Tiny"` | Fast incremental debug rebuild (~30 s) replacing only the binary inside the dev app. Quit the app first; run `scripts/build-tiny-ffi.sh` first if FFI types changed |
| `scripts/test-native.sh [--quick [--no-app \| --dev-app] \| --packaged-only]` | Native Swift lint, design/rule checks, logic tests, Sparkle startup check, bundle check, and snapshot scene renders; `--quick` and `--packaged-only` are the two halves CI runs side by side; `--scenes REGEX` renders only the matching scenes |
| `node scripts/export-site-metadata.mjs [--check]` | Export or verify `docs/app-metadata.json` from `CleanCatalog.swift` and `AgentSessions.swift` |
| `scripts/build-native-app.sh --canary` | The maintainer's own `macos/.build/TinySift Canary.app`: unreleased switches on, no scenes, no update feed ([canary](docs/operations/development.md#canary-build)) |
| `scripts/build-native-app.sh --distribution` | Developer ID signed `TinySift.app` from a clean working tree |
| `scripts/release-app.sh doctor\|prepare\|ship\|publish <version>` | The app release, every step on the maintainer's Mac ([guide](docs/operations/release.md)) |
| `gh workflow run release.yml --ref main -f version=<version> -F notes=@notes.md` | The same release on GitHub's Macs, when the maintainer's Mac cannot; only on the maintainer's word; `publish` waits for their approval ([guide](docs/operations/release.md#release-on-github)) |
| `scripts/release-cli.sh <version> [--no-notarize]` | Signed CLI archive in `target/dist/`; publishes nothing ([guide](docs/operations/release.md#the-command-line-tool)) |

Generated bindings (`macos/Generated/`, `macos/Sources/TinyEngine/tiny_ffi.swift`) are gitignored.
Regenerate them with `scripts/build-tiny-ffi.sh` after any FFI change; never edit them by hand.

## Rust core & FFI rules

- Rust modules use `snake_case`; retain the feature layout under `crates/`. Rust unit tests
  stay with their modules; CLI smoke tests live in [`crates/tiny/tests/`](crates/tiny/tests/).
- All operations have one implementation in core. CLI parses/presents; FFI owns records,
  consent, preview lifetime and the session gate. See [overview](docs/internals/overview.md).
- A category over a hidden home folder also adds that folder to `SMART_CLEAN_HIDDEN_FOLDERS` in
  [`discovery.rs`](crates/tiny-core/src/clean/large_files/discovery.rs), or Large Files lists the models in it too
  (LV-L5 (3)). Doc only: nothing checks it.
- Register cleanup categories in `all_providers_with`, `known_category_ids`, `category_family`,
  `comes_back` and `category_section` in
  [`providers/mod.rs`](crates/tiny-core/src/clean/providers/mod.rs), and give each id a deliberate entry in the
  `SECTIONS` table of [`providers/tests.rs`](crates/tiny-core/src/clean/providers/tests.rs). Eligibility is deny by
  default: the desktop moves paths only when `desktop_trash_paths()` is true, and acts
  otherwise only through `desktop_empties_trash()` (the Trash row) or `desktop_tool()` (a tool
  command). `needs_admin()` categories are report-only: macOS denies the administrator route.
- In cleanup, discovered paths use `symlink_metadata`; deletion goes through
  [`fs_safe.rs`](crates/tiny-core/src/clean/fs_safe.rs), [`FinderTrash`](crates/tiny-core/src/clean/finder_trash.rs)
  (the app's Clean moves through [`NativeTrash`](crates/tiny-core/src/clean/native_trash.rs)),
  a category's tool command ([`tool_command.rs`](crates/tiny-core/src/clean/providers/tool_command.rs))
  or [`elevated_delete.rs`](crates/tiny-core/src/clean/elevated_delete.rs). Never call
  `fs::remove_*` or `is_dir()` on discovered paths ([`check-deletion-calls.py`](scripts/check-deletion-calls.py) fails a raw
  deletion call outside [`deletion-call-sites.txt`](scripts/deletion-call-sites.txt), which lists only files the code made itself), and never run a bundled binary or a shell
  built from a path as root. Honor `quit_apps()` and
  `item_apps()` both during discovery and before execution; never bypass app guards to find more data.
- Preserve menu-level `CleanAction` versus executor-level `ExecAction`, including the
  Trash provider's `EmptyTrash` mapping ([actions](crates/tiny-core/src/clean/execute.rs)).
- Scan stays read-only. Review-risk paths require explicit consent; the FFI must preserve
  preview single-use/expiry, policy checks and the busy gate ([contract](docs/internals/clean.md)).
- Tests never delete real user data. Use mocks, test-created temporary directories and CLI
  `--dry-run`; never invoke real cleanup as a smoke check. See [development](docs/operations/development.md).
- Never enable `test-hooks` in a shipped static library. Generate bindings from the same
  archive/revision the app links, using [build-tiny-ffi.sh](scripts/build-tiny-ffi.sh).

## Native macOS rules

- Swift owns presentation and macOS integration. Operations and consent/session enforcement
  stay in the Rust workspace ([overview](docs/internals/overview.md)).
- The [Engine actor](macos/Sources/TinyEngine/Engine.swift) serializes work off the main actor.
  Keep PID plus start-time identity. Whole-machine usage comes from core's sampler, never
  summed app/process values.
- App-row Quit is [Swift-owned](macos/Sources/Tiny/AppQuit.swift), gated by core refusal;
  per-PID Quit/Force Quit and cleanup use the FFI session. Every mutation claims the shared
  [ActionState](macos/Sources/Tiny/ProcessActions.swift) and writes an
  [in-flight marker](macos/Sources/Tiny/InFlightMarker.swift); nothing is replayed at launch.
- Every Clean figure is what its control takes. On Smart Clean a card reads `CleanHeadroomBasis.ownClean(in:part:)` and its
  click ticks exactly those IDs, except build output that asks for its own tick (`cardClick`); the round button sums the
  selected cards' figures
  ([`SmartCleanButton.sum`](macos/Sources/Tiny/SmartCleanModel.swift)).
  Preserve both the FFI consent contract (only listed IDs move; a path covering an unselected item is excluded) and Swift selection enforcement.
- Native checks use [FakeCleanEngine](macos/Tests/TinyTests/FakeCleanEngine.swift); never call real
  cleanup to test. Scan/preview are read-only; Move to Trash changes real files.
- [App groups](macos/Sources/Tiny/AppGroups.swift) use conservative bundle/owner ancestry;
  nested helper metadata must not replace an outer app's identity.
- [Packaging](scripts/build-native-app.sh) excludes debug/smoke hooks by default.
  `--smoke-hooks` is development-only; `--snapshot` scenes are development builds only. Distribution signs Sparkle helpers, enables hardened
  runtime and includes the [Finder Automation entitlement](macos/Resources/Tiny.entitlements).
- `scripts/snapshot-native.sh` scenes render SwiftUI views in-process: good for iterating and as secondary CI evidence on release cards, never a substitute for the running app.
  Primary visual evidence for eye review and release cards is a screenshot of the real app window (`screencapture -l <window id>`),
  taken only when the maintainer approves launching the app (after quitting old instances so the new build is shown); otherwise mark the release card "not checked — real window screenshot pending". Label a scene render as a render.
- The app draws no focus ring: keyboard focus is a tint, and controls take focus through `statsActivatable`
  ([DESIGN.md](DESIGN.md)).
- Swift files use PascalCase. Native checks are one executable, not `swift test`, and take no test filter:
  [test-native.sh](scripts/test-native.sh) compiles an explicit source list and the `@main` in
  [`ProcessStateTests.swift`](macos/Tests/TinyTests/ProcessStateTests.swift) calls each suite's `run()`. A new test file
  goes in that list and its `run()` in that `main`, or it never runs.
- Every font names a type token, never a number: `.scaled(.micro | .caption | .body | .label | .lead | .heading | .subfigure | .title | .figure | .total | .hero | .display)`
  for text, `.icon(.micro | .small | .medium | .large)` for SF Symbols, `Theme.number(...)`
  for rounded numerals, and `TypeScale.size(...)` to measure text outside SwiftUI. A size that follows a frame
  goes through `Font.fitted` and its file is listed in `test-native.sh`. [`TypeScale`](macos/Sources/Tiny/TypeScale.swift) holds the tokens and the 90% factor.
- `Theme.Look` is the app's colour set ([`Palette.swift`](macos/Sources/Tiny/Palette.swift)): new UI names its tokens and
  the Look blocks, never a typed colour, radius or opacity. [`check-token-values.py`](scripts/check-token-values.py) enforces ceilings that only fall.
- The app has one look (look v2). Any render shown for verification shows a current scene ([scene list](scripts/scenes.sh)) or the real window.
  Scenes are named by the screen they show (`storage-scanning`, `popover-calm`, `blocks-hub`), never by a redesign or version, and each
  declares what it draws in [`SceneSurfaces.swift`](macos/Sources/Tiny/SceneSurfaces.swift); the scene check fails a scene of a page,
  Settings section or view the app does not reach.
- An agent tool's logo is the tool's own: the brand's vector from the LobeHub icon set, named in `AgentTool.logoSource`
  ([`StatsGlyphs.swift`](macos/Sources/Tiny/StatsGlyphs.swift)), or the icon of the tool's own installed app. Never draw a
  mark for a tool, and never show another product's icon for it (Claude's desktop app is not Claude Code). One exception: Codex
  shows ChatGPT's logo, LobeHub's `openai.svg`, and reads no app icon (owner, 2026-12-17). Why: the drawn
  Claude Code mark read as a typed asterisk in the menu bar (owner, 2026-12-15). `StatsBlocksTests` fails a tool with no
  source or a stroked mark; whether the artwork is the real logo is the reviewer's call.
- A text that may end in "…" says so: `.mayCutOff()` ([`CutText.swift`](macos/Sources/Tiny/CutText.swift)) on a name, a path or a list
  whose length the app does not choose; any other text fits its place. The scene renders read their pictures back, and
  [`check-scene-text.py`](scripts/check-scene-text.py) fails a scene that shows an unmarked "…" outside the app's own copy. Cuts found
  on 2026-12-12 are a debt in [`scene-cut-text.txt`](scripts/scene-cut-text.txt) that only shrinks: fix or mark a text, then lower
  its scene's count once the maintainer's Mac and CI both show fewer (the same scene cuts different texts on different macOS versions);
  never add a line for a new cut. The check reads pictures, so it misses text clipped with no "…".
- The commit that cuts a feature over deletes the old view, its routing branch and its scenes, in that commit. Why: retired screens
  kept compiling with green scenes for weeks and were read as the app (spec 2026-12-05-snapshot-scenes-follow-app). The scene check
  catches a scene left behind; the dead view itself is caught only by review.
- Before building (inside each Stage 1 3-sentence pre-build card) and before opening a pull request that adds or changes a feature under `macos/`, record whether the feature is on
  for release and state the answer in the PR body with the switch's name. Without a yes it ships behind a switch: a `DevFlag` case
  ([`DevFlags.swift`](macos/Sources/Tiny/DevFlags.swift)) that the feature reads through its own `<Feature>Switch.isOn`, as `DockerPageSwitch` does.
  The Develop menu of a development or canary build then turns it off and on with no rebuild, and a distribution build compiles it off
  ([Develop menu](docs/operations/development.md#building-the-native-app-locally)). Never gate a feature on a bare `#if TINY_SNAPSHOTS || TINY_UNRELEASED`: the menu
  cannot reach it. A yes is the cut-over, one PR that deletes the case, the switch and the drawing it replaced. A fix to a
  released feature needs no question. Why: several features land at once, and nothing else tells the maintainer which of
  them a release shows; a feature behind a bare `#if` takes a rebuild to see turned off. Doc only: nothing checks this.
- When `CleanCatalog.swift` or `AgentSessions.swift` changes, run `node scripts/export-site-metadata.mjs` to update `docs/app-metadata.json`.

## Commits and docs

Commit and PR rules are in [CONTRIBUTING.md](CONTRIBUTING.md); run
`git config core.hooksPath .githooks` once per clone so the hooks under [Checks](#checks) run.
App DMG and CLI archive releases follow the [release guide](docs/operations/release.md).

## Checks

- No secret in a commit: block. [`secret-check`](.githooks/repo-checks/secret-check) runs from the
  [pre-commit hook](.githooks/pre-commit) and needs `gitleaks`; GitHub push protection covers a clone without the hook.
- Commit message form, length and language: block. [`commit-msg`](.githooks/commit-msg) locally; the `messages` job of
  [CI](.github/workflows/ci.yml), when run by hand on a branch, also reads its commits and its open pull request's title and body.
- Format, lint, tests and native checks: doc only, through the checks listed under [Map](#map) before a task is done.
  [CI](.github/workflows/ci.yml) runs them when started by hand; `main` requires no status check.
- A `fix` to shipping Rust without a test that fails before it: block. [`check-fix-tests.py`](scripts/check-fix-tests.py) runs from
  the [pre-push hook](.githooks/pre-push), and in the `fix-tests` job when CI is run by hand on a branch. Only a test the fix adds or changes counts;
  `Test: none, <reason>` in the pull request body is the way out when no test can reach the bug. Tests that do not compile
  against the old code pass with a note, so whether they catch the bug is then the reviewer's to read.
- Text cut off with "…" in a scene, beyond `mayCutOff()`, the app's copy and the recorded debt: block.
  [`check-scene-text.py`](scripts/check-scene-text.py) runs after the scene renders in the full `test-native.sh` (not `--quick`),
  locally and in a CI run not started with `quick`.
- Raw deletion calls in shipping Rust: block. [`check-deletion-calls.py`](scripts/check-deletion-calls.py) runs in the `rust` job
  of CI, and after each agent edit through the hook in [`.claude/settings.json`](.claude/settings.json).
- A recorded review before a merge: doc only. GitHub does not refuse an unreviewed pull request.
- The rest of deletion safety (which route a discovered path takes, the checks repeated before acting), the release-switch
  question and English file contents: doc only.

## CI

- Start CI only when the maintainer asks for a run, on a branch or on `main` (owner, 2026-12-22). Never propose or ask for one for a pull
  request, a build or an app release (owner, 2026-12-30: agents kept proposing it); write `native checks: not run` once and go on.
  One ask covers one PR or commit, reruns until it is green included. Nothing starts on a push or a pull
  request, and `main` requires no status check. The checks listed under [Map](#map) are the gate before a merge. Why: a full run takes
  14-25 min, and many sessions starting one per PR waited up to 69 min for a runner.
- A `macos/` change merged without a run is not a tested one: the PR and the report say `native checks: not run`, once, and an agent
  does not merge it by itself; the maintainer decides ([review guide](docs/operations/review.md#pick-the-level)).
- Start it with `gh workflow run ci.yml --ref <branch>` (full) or add `-f quick=true` to skip `macos-app`, the packaged app and
  scene renders (without a Rust input, `macos-build` then compiles the app beside the logic checks). It checks the branch against where it left `main`, and its open pull request if any.
- A branch run reuses what its change cannot affect: the native bridge, the text read in byte-identical scene pictures, a debug build
  for the scenes when only app code changed (the release build is then checked in `macos`), and no Rust jobs without a Rust input. A run on `main` reuses nothing. When `macos` fails,
  the run stops and GitHub shows it as cancelled: read the `macos` job ([details](docs/operations/development.md#what-a-branch-run-reuses)).
- When asked, run it on the final commit: a new run cancels the branch's running one. Verify both native jobs passed on the current
  inputs; a quick run alone misses packaging and scenes.
- App releases run wholly on the maintainer's Mac with `scripts/release-app.sh ship`, then `publish` on their word for that version, in under 10 minutes
  of machine time ([guide](docs/operations/release.md#release-on-the-maintainers-mac)). Never propose GitHub for one while that Mac can do it (owner, 2026-12-30).
- [release.yml](.github/workflows/release.yml) releases the app from GitHub instead. Start it only when the maintainer asks to release that version.
  Never approve or bypass its `release-publish` environment, and never change either release environment or its secrets: the approval is
  the maintainer's alone ([guide](docs/operations/release.md#release-on-github)). Why: a run holds the Developer ID certificate, and an
  agent's `gh` on the maintainer's Mac can do all of that. Doc only: GitHub cannot tell the two apart.
- A release needs the native checks passed on its exact commit ([release policy](scripts/release-policy.py)). `prepare` runs them and the Rust checks beside the
  build; before a release on GitHub, run `scripts/release-app.sh check` on the maintainer's Mac. A green full CI run on `main` also counts, but never ask for one.
  Only when the maintainer says to skip the native checks for a version, use `--skip-checks`, or `-f skip_ci=true` with `release.yml`; that word never carries
  over to the next version. Never bypass any other check.
- Before a release, try in the real app only the screens it changed, and none when no screen changed (owner, 2026-12-30)
  ([what to try](docs/operations/release.md#try-the-screens-that-changed)).
- Overnight batch and release rules (repo-specific): if any batch or integration fix touches file-deletion logic, stop immediately and notify the maintainer; preserve [release.md](docs/operations/release.md#app-release-checklist) second-Mac install/Gatekeeper checks (mark `not checked (requires another Mac)` on the release card when no second Mac is available); track real usage only through the daily Clean counter and the anonymous usage signals people turn on ([spec](docs/specs/2026-12-26-usage-sharing.md)); never add an ID, and never read the signals as a count of all users — if the daily Clean average stays below the prior 4-week average for 2 consecutive weeks, investigate and propose a roadmap review (only the maintainer changes roadmap priorities); keep owner approval on every release and revisit autonomous non-deletion patch releases only after 3–5 release cards run cleanly.

## Documentation

User guides live in `docs/user/`; contracts/traps in `docs/internals/`; maintainer runbooks in
`docs/operations/`; visual rules in [DESIGN.md](DESIGN.md); audience, positioning and principles in [PRODUCT.md](PRODUCT.md). Keep a single [glossary](docs/internals/glossary.md).
Every living behavior claim links to its implementation or canonical local guide.

## Language

Open-source standard: everything committed to the repository is English — docs, comments,
UI and CLI copy, commit messages, PR titles/bodies, issues and review comments. Commits use
[Conventional Commits](https://www.conventionalcommits.org) with a scope, e.g.
`fix(core): skip symlinked app bundles` or `fix(desktop): draw sidebar logo as vector`.
Conversation with the maintainer may stay Vietnamese; it never leaks into repository artifacts.
Existing Vietnamese history is not rewritten. Follow the shared global rules, except where this
section overrides their language.
