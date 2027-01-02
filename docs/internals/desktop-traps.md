# Desktop app build traps

> For maintainers. Using TinySift? See [Desktop](../user/desktop.md).

Rust deletion, protection and platform traps live in the [core guide](traps.md). Read it before changing the native boundary.

- **A dirty tree is usable for development, never distribution.** A distribution build runs from a clean detached worktree
  at the release commit and checks its Git status before and after ([release guide](../operations/release.md)).

## Native build

- **A fresh worktree cannot `swift build`**: bindings are [gitignored](../../.gitignore) output
  of [`build-tiny-ffi.sh`](../../scripts/build-tiny-ffi.sh); rerun it after any `tiny-ffi` change.
- **The app links `macos/Generated/libtiny_ffi.a`**, a copy of the core checkout's `target/<host>/release/libtiny_ffi.a` or of the
  same build in the [bridge cache](../operations/development.md#the-local-bridge-cache). The script passes `--target-dir` and
  `--target` so `CARGO_TARGET_DIR` or `CARGO_BUILD_TARGET` cannot redirect it; a plain
  `cargo build --release` output is never linked.
- **SwiftPM links Rust through a system-library target**, not an XCFramework, because Command
  Line Tools have no XCFramework packager.
  The linker lists in [`Package.swift`](../../macos/Package.swift) and
  [`test-native.sh`](../../scripts/test-native.sh) come from
  `cargo rustc -p tiny-ffi --release -- --print native-static-libs`; update both together.
- **Building needs `rustc` 1.91 or newer**, though no toolchain file or `rust-version` says so:
  the locked `cargo-platform` 0.3.3, pulled in by UniFFI, requires it, and every gate runs
  `--locked` ([`Cargo.lock`](../../Cargo.lock)).
- **`swift test` runs nothing**: no test target, and Command Line Tools lack XCTest;
  `test-native.sh` compiles a hard-coded file list, so add new Swift files there.
- **`UInt64?.map(Double.init)` reads the bits, not the number.** It resolves to
  `Double(bitPattern:)` and yields garbage such as `2.47e-321`; write `{ Double($0) }`, as
  [`ResourceHistory`](../../macos/Sources/Tiny/ResourceHistory.swift) does.
- **Colour tokens resolve per appearance at draw time.** `Theme.adaptive` is an
  `NSColor(name:)` dynamic colour, so a view hosted in a window follows that window's
  `appearance`, and a colour read outside a view follows the app's. `--snapshot -light` therefore
  sets `appearance` on its offscreen window ([`Snapshot.swift`](../../macos/Sources/Tiny/Snapshot.swift))
  and the app never forces a colour scheme; render a new view through `render`, not a bare host.
- **Development and distribution signing differ.** The ad-hoc `com.mxrsv.tiny.dev` bundle
  has hardened runtime off. `--distribution` enables it and includes the
  [Finder Automation entitlement](../../macos/Resources/Tiny.entitlements), with Sparkle's
  nested helpers signed first ([build script](../../scripts/build-native-app.sh)).
- **"Development build only" means `TINY_SNAPSHOTS`.** A switch such as
  [`DuplicatesSwitch`](../../macos/Sources/Tiny/DuplicatesModel.swift) can be gated under `#if TINY_SNAPSHOTS`, which the dev app and
  its scenes compile and `--distribution` and the native checks do not. A page listed only in development is
  named in [`NavigationSections.developmentOnly`](../../macos/Sources/Tiny/NavigationSections.swift), so its scenes still count as
  reached ([`SceneSurface`](../../macos/Sources/Tiny/SceneSurfaces.swift)).
- **A Duplicates figure can change after the tick.** A tick shows the sum of each copy's own figure at once; for a group with a clone
  family, a link outside the group or a locked copy, [`DuplicatesState`](../../macos/Sources/Tiny/DuplicatesState.swift) asks
  `duplicates_evaluate` for that group alone and core's figure replaces the sum when it answers. The move's `Moving N of M` is an
  estimate: core's `trash` progress counts links, scaled to the copies.
- **Login Items' Refresh waits for a running switch.** A turn off or on takes core's write gate and the read takes a scan slot, so
  core answers a read beside a write with `Busy`; [`LoginItemsState`](../../macos/Sources/Tiny/LoginItemsState.swift) holds the
  Refresh and reads once the change ends.

- **Text recognition is started by one process at a time.** A scene render does not read its own picture: eight renders that
  each started Vision's text recognition at once hung while setting up its model cache (`~/Library/Caches/<name>/com.apple.e5rt.e5bundlecache`
  held only `.tmp` bundles), and every later run failed with `CRImageReaderError` until those processes were stopped and the cache
  removed (2026-12-12). [`CutTextCensus.read`](../../macos/Sources/Tiny/CutText.swift) reads every picture in one process after the
  renders. SwiftUI's own view debug tree (`_viewDebugData`) is not a substitute: it crashed on 194 of 512 scenes.

## Live resource rendering

- **Animation duration is not the sampling interval.** The [line chart](../../macos/Sources/Tiny/LookLineChart.swift) that Overview,
  CPU and Memory draw their lanes with moves to a new line with the shared base transition, leaving time to rest before the next
  [resource sample](../../macos/Sources/Tiny/ResourceHistory.swift). Matching those durations
  keeps the renderer working continuously, even when the user is not interacting.
- **`.accessibilityElement(children: .ignore)` after a control's click drops its VoiceOver press.** The new element has the label and no
  action, so VO+Space and Voice Control do nothing. Write `.accessibilityPress { ... }`
  ([`StatsControls.swift`](../../macos/Sources/Tiny/StatsControls.swift)), which makes the element and gives it the press;
  [`check-voiceover-press.py`](../../scripts/check-voiceover-press.py) fails the other spelling in `test-native.sh --quick`.
- **A new `ScrollView`, a `scrolls: false` or a table with no scene fails [`check-scroll-views.py`](../../scripts/check-scroll-views.py)**
  unless [`scroll-view-sites.txt`](../../scripts/scroll-view-sites.txt) lists the file (with a reason, for `no-scroll`) and
  [`table-scenes.txt`](../../scripts/table-scenes.txt) names the table's scene: a list of rows uses LookTable's shared scroll
  ([rule](../../DESIGN.md)). `test-native.sh --quick` runs it; the scene render then fails a listed scene whose list has too few rows or
  fits its card, so a new table needs a scene with 60 rows or more. A scene of a few rows passes everything and proves nothing about scrolling.
- **Live row numbers crossfade instead of rolling individual glyphs.** A table's
  [row](../../macos/Sources/Tiny/LookTable.swift) uses the shared quick transition (NL-U32); look v2's table brought the
  rolling effect back once, until 2026-11-28.
  Before changing either animation, compare CPU with a visible, updating window;
  a static snapshot or a state-only benchmark does not exercise animation cost.
- **A double click is read from the click's count, never from a second tap gesture.** A `TapGesture(count: 2)` beside a single
  tap, even as a `simultaneousGesture`, holds every single click about 350 ms waiting for a second one (measured 2026-11-28).
  Pass `onDoubleClick` to [`statsActivatable`](../../macos/Sources/Tiny/StatsControls.swift) or `LookActivation` instead.

- **The responsible process may answer nothing.** Core reads it through private API; when it is `None` the grouping falls
  back to the parent chain, so a logo-less helper shows as its own tile again. Never treat `None` as "no app".

## Settings and the menu bar item

- **The menu bar readings share the recorder's engine.** [`MenuBarReadingsSource`](../../macos/Sources/Tiny/MenuBarReadingsSource.swift)
  reads Free disk, Battery and the limit from what the app already keeps current and samples only CPU, RAM and Network, through
  `MachineRecorder.readUsageNow` (core's `machine_usage`, no per-process walk) while one of them is shown in a number style. Never
  add a second sampler or a per-process read for the bar: the app's own CPU with two readings at 1 s is gated by
  [`measure-menu-bar-cpu.sh`](../../scripts/measure-menu-bar-cpu.sh).
- **Track a write that frees or fills the disk.** The end of a tracked action
  ([`ActionState.endTracked`](../../macos/Sources/Tiny/ProcessActions.swift)) reads the disk once, for the board's Disk tile and the menu
  bar alike ([`StorageState.onCapacity`](../../macos/Sources/Tiny/StorageState.swift)). A write outside `beginTracked` leaves both on the
  old figure for up to a minute.
- **The item's window can hear every pointer move on screen.** AppKit sometimes leaves the status item's window listening for
  moves in the background, after an enter without its exit (seen 2026-11-27 with two displays, each with a menu bar). Each move
  then resets the cursor, which costs ~15 ms with an Accessibility pointer colour or size. [`BackgroundMouseMoves`](../../macos/Sources/Tiny/BackgroundMouseMoves.swift)
  drops window-less moves while the app is in the background, away from its windows; keep its local monitor when changing the item.
- **A full-size popover is sized before it shows.** With `NSPopover.hasFullSizeContent` (the fill in the arrow) AppKit hands the
  arrow's room back to the content as safe area, so a size taken from the content (`sizingOptions = .preferredContentSize`) counts
  that room twice: the content sits in the corner of a popover 26 pt too wide and too tall. Set `contentSize` from a measurement, as
  the menu bar popover and [`MenuBarToastPopover`](../../macos/Sources/Tiny/MenuBarToastPopover.swift) do. It has shipped twice
  (#43, then #170), and a scene cannot see it: a scene draws the content without its popover.
- **A scheduled scan selects nothing.** [`ScheduledScan`](../../macos/Sources/Tiny/ScheduledScan.swift) starts only
  `AppState.startScheduledCleanScan`, which passes `selecting: false` to the Clean scan. Do not give it an engine, a preview
  or a clean request, and do not let it tick items: a scan nobody asked for must remove nothing, and an automatic tick would put
  items under the next Clean click. A schedule the person set to also clean goes on after the scan, in
  [`ScheduledCleanFlow`](../../macos/Sources/Tiny/ScheduledClean.swift): core picks the items, and the ticks held for the first open lose
  what it took. [`LowSpaceWatch`](../../macos/Sources/Tiny/LowSpaceWatch.swift) starts the same scan when the disk runs low and keeps to
  the same rule. A run has an owner (`UnattendedClean`): turning one of the two off never stops the other's.
- **The hot key lives behind `HotKeyRegistrar`.** [`CarbonHotKey.swift`](../../macos/Sources/Tiny/CarbonHotKey.swift) is the only
  file that names Carbon's `RegisterEventHotKey` (no Accessibility permission, works with the window closed). Checks and scenes use
  `FakeHotKeyRegistrar`; a combination macOS refuses must leave nothing registered and stay stored with its message.
- **Claude Code's status line runs in a terminal only.** Through the Agent SDK or a desktop client it never runs, so the tap's
  file froze for days while the account kept working (2026-12-06: tap 6%, server 22%). [`ClaudeUsage`](../../macos/Sources/Tiny/ClaudeUsage.swift)
  asks the undocumented `/api/oauth/usage` with Claude Code's token, read through `/usr/bin/security` (Claude Code writes the
  item with it, so no Keychain prompt). Never renew an expired token: renewal replaces the one Claude Code holds and signs it out.
  Only the app passes `ClaudeUsageClient.live` to `AppState`; checks stay offline. `AppSettings.asksClaudeServer` (Settings spec S11)
  gates the request before the token is read, and `reset()` must leave it, so a reset never starts sending the token again (S21).
- **Codex moves a finished session's log to `~/.codex/archived_sessions`**, sometimes minutes after its last reply, so the
  newest reading can sit there and not under `sessions/yyyy/mm/dd` ([reader](../../macos/Sources/Tiny/AgentLimits.swift)).

## Repository

- **Branches cut before 2026-10-11 are a different codebase**: the single-crate CLI under
  `src/`, from before `feat/clean-trust` landed on `main`. A code fix made there lands in
  `src/` and must be ported to the separate core repository by hand.
- **The CLI's clean and scan modules are mostly shims**: files such as
  [`render/clean/types.rs`](../../crates/tiny/src/render/clean/types.rs) only re-export
  `tiny-core`, where the logic belongs.
