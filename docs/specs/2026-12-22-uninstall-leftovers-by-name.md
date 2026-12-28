# Uninstall shows the data an app keeps under its own name

Started: 2026-12-22 · Owner: maintainer · Repos: `tinysift-core` → `~/Documents/Development/Personal/tinysift/tinysift-core`

## Goal

A person who uninstalls an app in TinySift sees every folder the app keeps under its own name, with its size, and decides whether it
goes. Today core looks up nine exact paths keyed by the bundle identifier
([`exact_candidates`](../../crates/tiny-core/src/uninstall/ownership.rs)), so an app that names its folder after itself leaves gigabytes
behind and the review does not say so. Core also knows for certain which apps Homebrew installed, instead of guessing from the app's name.

- Demand evidence: the owner asked how Mole's app removal compares (2026-12-22). A read-only measurement on the owner's Mac that day: for
  Claude the identifier rule finds 2 MB while 1.6 GB sits in `Application Support/Claude`; matching the names apps declare finds
  25 folders, 10.1 GB in all. No outside user has asked.
- Pre-build test: done on 2026-12-22, read-only. The 25 matched folders were compared with the apps that claim them by the names of the files
  inside: 23 fit their app, one is empty and one does not fit (`Logs/mole` belongs to the Mole command-line tool, not to the Mole app). A
  renamed build of Cursor declares the name `Cursor`, so its 4.0 GB folder is found although the bundle's file name differs.
- Post-ship check: over the owner's next three uninstalls, each folder left behind was listed in the review, and nothing offered by name
  belonged to something else. One wrong folder stops the rule: named folders go back to being shown only.

## Scope

- Core: leftovers found by the names an app declares, the rules that hold one back, and the check repeated before the move.
- The FFI record and the uninstall review's group for them, and the result line's words for what was left.
- `sift uninstall`: lists them, removes none.
- Core: which installed apps are Homebrew casks, read from Homebrew's own record.

## Out of scope

- Data under a vendor's folder (`Google/Chrome`) or a hidden home folder (`~/.vscode`): they need a rule per product (owner, 2026-12-22: later).
- Listing apps in folders inside `/Applications`: the top level only is deliberate
  ([`user_apps.rs`](../../crates/tiny-core/src/cask/user_apps.rs) header).
- Uninstalling a cask through `brew`. A cask stays blocked, as D211 of [widget-board](2026-12-13-widget-board.md) says.
- Containers and Group Containers by name, system `/Library`, login items and administrator deletion.
- Leftovers of an app that is already gone ([`app_orphans.rs`](../../crates/tiny-core/src/clean/providers/app_orphans.rs) stays report-only).
- Two faults found in the same review, each its own fix: Xcode's `Part of macOS` reason, and the name of a blocked row drawn higher than the others.

## Decisions

The owner approved the direction as a whole on 2026-12-22, after seeing the measurement, over the alternative of showing named folders without ever letting them go.

| ID | Owner's decision (confirmed, in English) | Requirement | Acceptance check |
| --- | --- | --- | --- |
| D1 | Find an app's folders by the name the app declares about itself, matched exactly; do not copy Mole's name guessing or its per-app rules. | A folder is a candidate only when its whole name equals a declared name. No prefix, suffix, spacing or version variant is tried. | AC1 |
| D2 | When two apps claim the same folder, it is shown and locked. | The item is listed with its size and names the other app; no selection can include it. | AC2 |
| D3 | A folder found by name is never ticked ahead. | It starts unticked in every build, caches and logs included. | AC3 |
| D4 | Every check made right before a deletion stays. | The route, fingerprint, real-parent, home-volume, running-app and Always keep checks of [`checked.rs`](../../crates/tiny-core/src/uninstall/checked.rs) apply unchanged, and D2's claim is read again before the move. | AC4 |
| D5 | Ask Homebrew's record which apps it installed, not the app's name. | An app a cask installed is blocked whatever the cask is called. | AC5 |
| D6 | An exception to D2: Claude's folder can be ticked although Claude Code's background helper has an executable named `claude` (owner, 2026-12-22, chosen over locking it). | An app that only runs in the background (`LSBackgroundOnly`) does not claim a folder by its executable name alone; its declared name, file name and identifier still count. | AC2 |

## Inferred, not decided

| Line | Source |
| --- | --- |
| Declared names are `CFBundleDisplayName` and `CFBundleName`. The bundle's file name is not used (a person can rename it) and neither is `CFBundleExecutable`: on the owner's Mac the file name adds no folder, and the executable adds only the two that TinySift and its canary build share. | Measurement, 2026-12-22 |
| Only direct children of `~/Library/Application Support`, `~/Library/Caches` and `~/Library/Logs` are matched, compared without letter case, as APFS does. Two entries that differ only by case are both locked. | Agent's choice |
| A name is ignored when it is shorter than three characters, starts with a dot, or holds `/`, `:` or a control character. Without a valid bundle identifier nothing is looked up by name either (O1 stands). | Agent's choice |
| Who else can claim a folder (D2): every app in `twin_inventory` ([`catalog.rs`](../../crates/tiny-ffi/src/uninstall/catalog.rs)) and in `/System/Applications` with its `Utilities`, by declared name, file name, executable name or bundle identifier. An app whose Info.plist cannot be read claims its file name. The app itself, or a link to it, is not another claimant. An inventory that cannot be read, or a second copy with the same identifier (O5), locks every named folder. | Agent's choice: broad when it locks, narrow when it offers |
| Folders that belong to macOS or to a shared runtime are never offered, whatever app declares the name: a fixed list in core (`AddressBook`, `CallHistoryDB`, `CloudDocs`, `CrashReporter`, `DiagnosticReports`, `Electron` and the like), checked by a test. | Agent's choice |
| Steam's folder in Application Support is held too, with its own reason: it holds the games Steam installed, not only Steam's data. | Agent's choice, 2026-12-22 |
| A folder of apps that cannot be read (a vendor's folder, `~/Applications`) holds every named folder at the preview and refuses one at the run; other leftovers are not affected. | Build review, 2026-12-22 |
| A ticked named folder that a running program uses refuses the run before the app moves, naming the program: Claude keeps Claude Code in its folder, and the running-app check asks only about the bundle and the app's process name. Asked again right before the folder's own move. This adds a check and removes none (D4). | Build review, 2026-12-22 |
| When the app's declared name is not the name the list shows (`Grok Build` declares `Cursor`), the row says whose name the folder has. | Build review, 2026-12-22 |
| A command-line tool can share an app's name and core cannot see it (`Logs/mole`). D3 and the group's words are the only guard. | Measurement, 2026-12-22 |
| `sift uninstall` lists named folders as kept, with the reason. Its menu takes everything selectable in one answer (`MENU_CONSENT`, [`model.rs`](../../crates/tiny/src/tui/pages/uninstall/model.rs)), so there is no per-folder consent to rely on; `-y` and `--hard` never take them. | Code read; follows D3 |
| In the review they form their own group after Your data. Title `Under this app’s name`; subtitle `Matched by name only. Kept unless you check them.`; tag `NAME`. A locked one sits under Shown, never moved, with `<other app> uses this name too.` | Agent's proposal |
| The confirmation shows the path of each ticked folder found by name, six at most, then how many more, and says they were matched by name only: it is the last look at the one part of the move that may be another tool's. | Agent's proposal, 2026-12-28 |
| After an uninstall the result line also says how much of the person's data is still on the Mac, whatever kept it (unticked, held by an Always keep rule, or asked to move and still in place), without a folder another app may own: `1.6 GB of its data left`. Show Details lists the ones not asked to move with their paths; before, the report only counted them (`UninstallCopy.notSelected`). | Agent's proposal: the review is often skimmed. Amended during the build (2026-12-22): counting only what was unticked read `4 KB left` after a ticked 1.5 GB folder failed to move |
| Homebrew's record is each cask's `Caskroom/<token>/.metadata/INSTALL_RECEIPT.json`: all 38 casks on the owner's Mac have one, and all are read in 3 ms against about 1 s for `brew info`. The file is not a documented interface, so today's folder-name check stays as a second source: an app either one names is blocked. It is still needed for a cask that installs a package (Cloudflare WARP). | Measurement, 2026-12-22 |
| D5 turns `Uninstall…` off for apps that have it today (iTerm and AltTab on the owner's Mac), with the existing Homebrew reason. | Follows D5 and widget-board D211 |
| It ships after 0.17.0, whose scope is frozen (R6 of [release-0.17](2026-12-20-release-0.17.md)): both parts are older than 0.16.4, not regressions. Until the owner says it is on for release, the review's group and the result line's words sit behind a `DevFlag`. | R6; [AGENTS.md](../../AGENTS.md) |

## Behavior and error cases

- Entry: `Uninstall…` on a row opens the review as today. Named folders are measured with the other leftovers, before the review shows.
- Steps and exit: the person ticks a named folder or leaves it; the footer, the confirmation and its data count treat a ticked one as
  the person's data. The move puts the bundle in the Trash first, then the ticked items. The result line says what moved and what was left.
- Cancel and recovery: closing the review moves nothing. A folder that changed since the review is skipped, as any leftover. When
  another app that claims a ticked folder appears before the move, the run is refused, nothing moves and the review is rebuilt.
- States:

  | State | Behavior |
  | --- | --- |
  | The app declares no name, or no folder has it | No group; the review reads as today. |
  | The matched folder is a symbolic link, or its parent is not a real folder | Listed under Could not be checked, never moved (`leftover_item`'s rule). |
  | An Always keep rule holds the folder | Shown with the rule, not selectable. |
  | The declared name equals the bundle identifier | One row, under the identifier's rule; never listed twice. |
  | The folder cannot be measured in full | Its size reads as every other leftover's does, with no mark. Amended during the build (agent, 2026-12-22): core's `dir_size_safe` returns only a number, so no leftover can say it is a lower bound today; that change covers every leftover and is its own fix. |
  | Homebrew is missing, or a receipt is unreadable or malformed | That receipt says nothing; the folder-name check still applies and the list loads. |

- Touches existing features: O4 of the uninstall rules ("display-name paths are never candidates") now holds only outside the three
  folders above. The [uninstall guide](../user/uninstall.md), the [clean contract](../internals/clean.md), the header of
  `ownership.rs` and the glossary's **Leftover** change in the commit that builds each part.

## Acceptance criteria

1. Core tests over a temporary home: a folder equal to a declared name is found in each of the three places, in another letter case too; a
   prefix, a suffix, a spacing variant, a name with `/` or `..`, a two-character name, the file name alone and the executable name alone find nothing.
2. Core tests: a folder claimed by a second app (by declared name, file name, executable or identifier; at the top level, one folder down, in
   `~/Applications` or a system app), one on the fixed list, and every named folder under an unreadable inventory or beside a second copy
   with the same identifier are listed and refused by `execute_checked_uninstall`. A background-only app
   whose executable alone has the name does not lock it (D6); one whose declared name has it does.
3. Tests: the preview's start selection holds no named folder; `sift uninstall` with `-y`, with `--hard` and through its menu leaves them in place and lists them as kept.
4. FFI tests: a claimant that appears between preview and execute refuses the run with nothing moved; a named folder that was replaced, sits
   on another volume or is held by an Always keep rule is not moved.
5. Core tests over a fixture Caskroom: an app whose cask has another name is blocked; an app named like its cask folder stays blocked with no
   receipt; an unreadable receipt changes nothing else. The first test fails on the code before the change.
6. Scene renders of the review (a named folder unticked, one ticked, one locked) and of the result line, then a real-window screenshot once the owner allows the launch.
7. On the owner's Mac, `cargo run -p tinysift -- uninstall <app> --dry-run` lists the named folder for an app known to have one, and names the reason it is kept.
8. `python3 scripts/check-deletion-calls.py`, `cargo fmt --all --check`, `cargo clippy --workspace --all-targets --locked -- -D warnings`
   and `cargo test --workspace --all-targets --locked` pass; `scripts/build-native-app.sh` builds. Native checks run in CI when the owner asks.

## Constraints

- No new deletion route and no raw deletion call; Swift keeps naming item IDs, never a path.
- Tests use temporary homes and fixture bundles; none reads the real `/Applications` or runs a real uninstall.
- Mole was read for comparison only; no code is copied from it.

## Build order

1. Core: declared names, the match, the claims and the fixed list, and the CLI's listing. Verify: AC1 to AC3's core and CLI tests.
2. FFI: the record for a named folder and the claim check at execute, with Swift's switches over the record updated in the same commit
   and the items hidden while the `DevFlag` is off. Verify: AC3 and AC4.
3. App: the group, its words and the result line, behind the `DevFlag`. Verify: AC6 and the build.
4. Homebrew's record, in its own pull request; it needs none of the steps above and can run beside them. Verify: AC5.

## Status

- On for release: the owner chose it for the release after 0.17 on 2026-12-26, on condition that the review is
  checked on a real Mac before the merge. The cut-over deletes the switch `namedLeftovers`: every review looks by name.
- Next: the review and the result line looked at in the real window (AC6). The switch also
  turned on U1 to U4 of [2026-12-25-uninstall-general-rules](2026-12-25-uninstall-general-rules.md), so that spec's AC5 comes before the merge
  too: it starts an updater's `Caches/<id>.ShipIt` and the caches of helpers inside the app ticked. Step 4 (Homebrew's record) shipped with #390.
- Issues: this spec → MXR-251. Steps 1 to 3 → MXR-253. Step 4 → MXR-254.
- Checkout / branch / PR: steps 1 to 3 on `feat/uninstall-leftovers-by-name`, see the PR.
- Checks run (2026-12-22): AC1, AC2, AC4, AC8 and AC3's command half by the Rust tests and checks, the app build included; AC7 with
  `--dry-run` on the owner's Mac (Claude 1.52 GB and superwhisper 1.0 GB listed as `name-match`, both left out of the subtotal). Two
  rounds of build review by fresh agents: eight defects, then seven smaller ones in the fixes; each has a fix, the last round's not
  reviewed again.
- Not run: AC6's scene renders and every native check (CI only, when the owner asks); the Swift checks, AC3's start selection among them,
  were type-checked, not run. No
  real uninstall was made.
- Blockers: none. The owner approved this spec on 2026-12-22.

/goal AC1 to AC8 pass, and the owner accepts the review and the result line in the real window
