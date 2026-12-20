# One press of Clean takes everything that comes back, and says what it took

Started: 2026-12-20 · Owner: maintainer · Repos: `tinysift-core` → `~/Documents/Development/Personal/tinysift/tinysift-core`

## Goal

A person who looks only at the figure on Smart Clean's Clean button and presses it, never opening Review, gets the most space a
scan can free without losing anything that does not come back by itself or with one install command. After the clean, the
Result sheet says what was taken, group by group, and a history of past cleans answers "how much have I cleaned, and from where".

- Demand evidence: the owner's own use (2026-12-20): they never read Review, press Clean on the figure alone, do not know what
  Settings holds, and work through coding agents that rebuild and reinstall by themselves. On the owner's Mac the last release
  scan (2026-12-17, `cleanLastScan`) ticked 1.94 of 4.59 GB; a read-only `sift clean --dry-run` of the newly ticked categories found
  0.98 GB (Playwright browsers 0.55 GB, an old Codex release 0.43 GB). The owner's large cleans (9.9 to 44.3 GB, run reports
  2026-12-11 to 2026-12-18) are build output, which is already ticked: this change adds about 1 GB a run on that Mac.
- Post-ship check: over the owner's next three Smart Cleans, none opens Review, each Result sheet's parts add up to the button's
  figure (D3), and the owner finds a past clean in the history. Review on 2027-01-10.

## Scope

- The categories a scan ticks ahead in Smart Clean, for every user (D1, D2).
- The confirmation's words when a ticked item comes back only by hand.
- The Result sheet: how its figures add up to the button's (D3), and a list of what was cleaned beside Stayed (D8).
- A history of past cleans, one row per run, read from the existing run reports (D5 to D7).
- A `source` field on new run reports (D6).
- Docs and copy that state the old tick rule (D10).

## Out of scope

- New cleanup categories, and any change to what core may delete or how (routes, consent, the re-checks before acting).
- Ticking AI models ahead (owner, 2026-12-20): core cannot tell a downloaded model from an imported one
  ([`ai_models.rs`](../../crates/tiny-core/src/clean/providers/ai_models.rs) header), and Hugging Face and LM Studio models move to the
  Trash in every mode ([`trash_in_every_mode`](../../crates/tiny-core/src/clean/providers/mod.rs)), so they would never read as freed.
- A Settings switch for the rule (owner chose a changed default instead, D1).
- Quitting an app that holds an item so the item can go.
- Keeping more than the 20 run reports kept today, and records of a run that crashed before it wrote its report.

## Decisions

| ID | Owner's decision (confirmed, in English) | Requirement | Acceptance check |
| --- | --- | --- | --- |
| D1 | Change the default for every user; no switch (owner, 2026-12-20, after learning a Settings switch would go unnoticed). | The tick rule below applies to every scan in every build; no setting turns it on or off. | AC1 |
| D2 | "Narrow" set (owner, 2026-12-20): also tick ahead `puppeteer`, `playwright`, `cypress`, `codex-releases`, `codex-runtimes`, `rustup-toolchains`, `xcode-devicesupport`, `device-updates`. Keep unticked: `nvm-versions` (an old Node version takes its global npm packages with it, for good: [`toolchains.rs`](../../crates/tiny-core/src/clean/providers/toolchains.rs) `NvmVersions::inclusion_reason`), `android-sdk` (`system-images` is one item, tens of GB, deleted for good: [`android_sdk.rs`](../../crates/tiny-core/src/clean/providers/android_sdk.rs)), simulator runtimes core marks Review (it could not read every device set: [`simulator_runtimes.rs`](../../crates/tiny-core/src/clean/providers/simulator_runtimes.rs) `unused_runtimes`), `macos-installers`, `agent-releases` Review items (owner, 2026-11-30), `quarantine`, AI models, Your files, the Trash, Docker. Supersedes I3's "never ticked ahead" for `rustup-toolchains` and the test browsers' "listed and never ticked ahead" in `CleanCatalog`. | `CleanCatalog.tickedAhead` gains the eight ids; `ticksSafeItemsOnly` keeps `agent-releases` and `simulator-runtimes`; every other rule in `CleanCategoryRules.preselected` (private-looking, held by a process, idle unproven, Trash mode) still applies. | AC1 |
| D3 | Shared call, accepted (owner, 2026-12-20): success is that the parts add up, not that freed alone equals the button. | The Result sheet's freed, moved to the Trash, requested and stayed figures add up to what the confirmed selection planned, and the sheet names the part that is not freed (a held item, the Trash, a request macOS has not finished). | AC3 |
| D4 | On for release, no `DevFlag` (owner, 2026-12-20). | The rule ships in the next release build; no `DevFlag` case is added. | AC1 |
| D5 | History answers "how much have I cleaned, and from where" (owner, 2026-12-20). | One row per run: its date, what it freed and its largest groups; a click opens the run's items. | AC5 |
| D6 | Shared call, accepted (owner, 2026-12-20): every run shows, labelled by where it came from. | New run reports carry `source` (Smart Clean, Large Files, a page's clean); a report without it reads as `Clean`. | AC5, AC6 |
| D7 | Agent's call, accepted with the summary (owner, 2026-12-20). | History reads the existing reports ([`CleanRunReportStore`](../../macos/Sources/Tiny/CleanRunReport.swift), 20 kept, local only); nothing new leaves the Mac. | AC5 |
| D8 | Agent's call, accepted with the summary (owner, 2026-12-20): place it where the owner looks, not in Settings. | The Result sheet lists what was cleaned beside Stayed; the history opens from the Result sheet and from the CLEAN tile. | AC4, AC5 |
| D9 | Agent's call, accepted with the summary (owner, 2026-12-20). | One set feeds every reader of the tick rule (`preselected`'s start, `SmartCleanCards.startsSelected`, `CleanHeadroom.roundScope` and `roundItems`), so the button's figure is the sum of the selected cards'; the rule applies from the next scan and never re-ticks results on screen. | AC2 |
| D10 | Agent's call, accepted with the summary (owner, 2026-12-20). | Paths read `~/…` and take `.mayCutOff()`; the confirmation, `CleanCopy.selectionRules`, the `CleanCatalog` comments, I3 in [clean.md](../internals/clean.md) and the [desktop guide](../user/desktop.md) state the new rule in the same commit. | AC7, AC8 |

## Inferred, not decided

| Line | Source |
| --- | --- |
| The history and the Cleaned list name groups by their card names (`CleanCatalog` cards), mapped from the report's category ids. | Agent's choice |
| `device-updates` sits on the Files & Trash screen but in core's Rebuilt section, so `preselected` ticks it; whether the board's round figure (`roundScope` filters by screen) covers it is checked at build. | Code read, unverified |
| Whether a full scan's start (`CleanState`, `options.categories` empty) narrows by `startsSelected` the way `scopedStart` does is checked at build; AC2 pins the outcome either way. | Code read, unverified |
| A card that now holds ticked and unticked categories (Old toolchains: `rustup-toolchains` ticked, `nvm-versions` not) shows as partly ticked and keeps its pill. | Agent's choice |
| Codex releases and test browsers are skipped while their apps run ([`codex_releases.rs`](../../crates/tiny-core/src/clean/providers/codex_releases.rs), [`test_browsers.rs`](../../crates/tiny-core/src/clean/providers/test_browsers.rs)); with agents always running, they may show under Stayed often. | Inference, not measured |

## Behavior and error cases

- Entry and first open: a scan ticks the D2 set with the rest of Rebuilt automatically. The saved CLEAN figure (`CleanLastScan`)
  keeps the old rule's figure until the next scan.
- Steps and exit: Clean → the confirmation (which says which ticked items come back only when installed again, with the command)
  → the run → the Result sheet: the figures (D3), Cleaned (by group, opening to items), Stayed, Left to clean, and the way into the
  history.
- Cancel and recovery: a stopped run's Cleaned lists what went before the stop; a run that threw saves no items, and its history
  row says so. No history yet: the history says there is none.
- Touches existing features: D84's `Last clean` line on the Review sheet header, the Result sheet (D70 to D77, D83, D156 of
  [widget-board](2026-12-13-widget-board.md)), the confirmation's opening line (`rebuildsAll`), Large Files and the page cleans
  (they now write `source`).

## Acceptance criteria

1. A native test over a discovery fixture holding every D2 id and every excluded id: the start selection holds the eight ids'
   items, and none of `nvm-versions`, `android-sdk`, a Review simulator runtime, `macos-installers`, an `agent-releases` Review item,
   `quarantine`, the models, Your files, the Trash, a private-looking item or an idle-unproven build folder.
2. For the same fixture, the round button's figure equals the sum of the selected cards' figures and `CleanHeadroom`'s round figure.
3. A `BoardResult` test per run fixture (all freed; one item held by a process; Trash-bound items; a requested runtime; a stopped
   run): freed + moved to the Trash + requested + stayed equals the planned figure, and each non-freed part has its words.
4. The Result sheet's Cleaned part: a scene render and a real-window screenshot beside the approved mock.
5. The history: rows newest first, up to 20, each with date, freed figure, largest groups and source label; a click opens items; it
   opens from the Result sheet and the CLEAN tile; empty and failed-run states. Scene renders and a real-window screenshot beside
   the approved mock.
6. A `CleanRunReport` test: a report without `source` decodes and reads as `Clean`; Smart Clean, Large Files and a page clean
   write their own `source`.
7. A `CleanCopy` test: a confirmation that takes a `comeBackOnlyByHand` item names it and its command; no confirmation opens
   with "Apps and tools make these again" while it does.
8. `python3 scripts/check-deletion-calls.py`, `cargo fmt --all --check`, `cargo test --workspace --all-targets --locked`,
   `cargo clippy --workspace --all-targets --locked -- -D warnings`, `scripts/test-native.sh` and
   `node scripts/export-site-metadata.mjs --check` pass.

## Constraints

- Core's consent contract and every deletion rule in [AGENTS.md](../../AGENTS.md) stay as they are; only listed IDs move.
- The history and the Cleaned list are new surfaces: a mock and the owner's direction come before their build
  (`~/.claude/rules/frontend.md`). The tick change (D1, D2, D9, D10's copy) does not wait for them.
- Never mix a fresh capacity sample with saved sizes in one figure ([traps](../internals/traps.md#storage-scan)).

## Open questions

- The look of the Cleaned list and the history, and the control that opens the history from the CLEAN tile: settled on the mock.
- Pre-build test (recommended before the tick change merges): on the next Smart Clean, the owner ticks Test browsers and Old agent
  versions by hand, works with agents for a week, and notes any reinstall they had to type.

## Status

- Done: intent locked and decisions D1 to D10 settled with the owner (2026-12-20); spec written.
- Remaining: the mock for the Cleaned list and the history; the pre-build test; the build in two parts (tick rule and copy; Result
  sheet, history and `source`).
- Checkout / branch / PR: `.claude/worktrees/smart-clean-default-ticks` / `docs/smart-clean-default-ticks` / none yet.
- Checks run: read-only `cargo run -p tinysift -- clean --dry-run --include-review --category …` on the owner's Mac → 0.98 GB
  across the D2 candidates.
- Blockers: none.

/goal AC1 to AC8 pass, and the owner approves the Cleaned list and history beside their mock
