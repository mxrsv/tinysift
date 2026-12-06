# Snapshot scenes draw only what the app shows

Started: 2026-12-05 · Owner: maintainer · Repos: tinysift-core → this checkout; tiny-cli → `../tiny-cli` (its `verify` skill names scenes)

## Why

`scripts/snapshot-native.sh <scene>` renders `SnapshotScene` cases offscreen. Many cases still draw views the running app no
longer routes to: the old rail popover (`menu-bar-*` draws `PopoverFrame`, while `MenuBarPopover` draws `PopoverTabbedFrame`
since `NewPopoverSwitch.built = true`), the 0.5.1 Agents page, the per-screen Clean cards, the old review sheet and report,
the unreachable Applications page. Agents pick these scenes by name, render them and show the maintainer a look the app does not
have. Scene names that carry a version (`new-look-`, `look-`, `smart-clean-refresh-`, `popover-frame-`, the retired `-v2`
suffix) make it worse: nothing in a name says which family is current.

## Goal

Every scene draws something the running app (development and release builds, every switch as built) can show, scenes are named
by the screen they show, and a check fails the moment a scene draws a view the app no longer reaches.

## Scope

- The 553 cases of `Main.SnapshotScene` ([`Snapshot.swift`](../../macos/Sources/Tiny/Snapshot.swift)), their renderers
  (`macos/Sources/Tiny/*Snapshot*.swift`, the snapshot-only fixtures) and the scene lists in
  `stats-block-scenes.sh` (now [`scenes.sh`](../../scripts/scenes.sh)) and [`snapshot-native.sh`](../../scripts/snapshot-native.sh).
- App views, models and tests that only the deleted scenes reach.
- Living docs and skills that name scenes (this repo, and `tiny-cli/.claude/skills/verify`).

## Out of scope

- Redesigning any live view, or adding scenes beyond the gaps named in the inventory.
- Rewriting dated plans and frozen specs in `tiny-cli/docs/` that name old or `-v2` scenes (history, not guidance).
- Dead code that no scene draws (listed under Open questions as a follow-up).

## Requirements

| ID | Requirement | Acceptance check |
| --- | --- | --- |
| R1 | One-time cleanup: delete every DEAD scene in the [inventory](2026-12-05-snapshot-scenes-follow-app/inventory.md), the app views, models and tests that only those scenes reach, and the dead routing branches that led to them (for example `MenuBarPopover`'s `PopoverFrame` branch, `ProcessesView`'s `AgentsScreen` and card-screen branches, `NewLookPage.applications`). UNSURE scenes follow the owner's answer to Q1. | AC1, AC2 |
| R2 | Scenes are named by the screen they show, never by a version or a redesign (`new-look-`, `look-`, `look-v2`, `-v2`, `smart-clean-refresh-`, `popover-frame-`, `stats-pages-`). Where two families draw the same page in the same state, one scene stays. | AC3 |
| R3 | A check fails when a scene draws a view the app does not reach (an unlisted screen, a popover page no tab opens, a Settings section not listed, or a view type nothing outside snapshot code reaches). | AC4, AC5 |
| R4 | Rule: the commit that cuts a feature over deletes the old view and its scenes in the same commit, and `AGENTS.md` says so. | AC6 |

## Acceptance criteria

1. AC1: every scene the inventory marks DEAD is gone from `SnapshotScene`, `stats-block-scenes.sh` and `snapshot-native.sh`;
   `swift build --package-path macos -Xswiftc -DTINY_SNAPSHOTS` and the release build pass.
2. AC2: `scripts/test-native.sh --quick` and `scripts/test-native.sh --packaged-only` exit 0 on the cleanup branch (the full CI
   pair on `main`).
3. AC3: `grep -E '"(new-look|look|smart-clean-refresh|popover-frame|stats-pages)-|-v2"' macos/Sources/Tiny/Snapshot.swift`
   finds nothing; every renamed scene renders.
4. AC4: the scene check (below) passes on the cleaned tree and lists the scene count it checked.
5. AC5: the scene check fails, naming the scene, when a test fixture adds a scene drawing `.window(.battery)`,
   `.popover(.network)` or a view type with no caller outside snapshot code (run once by hand, recorded in Status).
6. AC6: `AGENTS.md` (Native macOS rules) carries the cut-over rule from R4 with a Why line, and the verify skill and
   `AGENTS.md`'s scene-list pointer name only scenes that exist.

## Decisions

| ID | Owner's decision (confirmed, in English) | Requirement | Acceptance check |
| --- | --- | --- | --- |
| D1 | 2026-12-05: fix the drift with a one-time cleanup that deletes scenes (and the dead views only they reach) that draw views the app no longer routes to. | R1 | AC1, AC2 |
| D2 | 2026-12-05: scenes are named by screen, not by version. | R2 | AC3 |
| D3 | 2026-12-05: add a test that fails when a scene renders a view the app does not reach, so the drift cannot return. | R3 | AC4, AC5 |
| D4 | 2026-12-05: a cut-over commit deletes the old view and its scenes. | R4 | AC6 |
| D5 | 2026-12-05: the parked Network and Battery pages count as dead: delete their 23 scenes and the views only they reach; git history brings a page back (answers Q1). `window-status-sidebar` moves to Overview. | R1 | AC1, AC2 |

## Inferred, not decided

| Line | Source |
| --- | --- |
| **Rename scheme.** `<surface>-<state>[-<variant>]`. Surface is the page as the sidebar names it (`overview`, `cpu`, `memory`, `agents`, `smart-clean`, `large-files`, `browsers`, `storage`, `storage-apps` for Storage › Applications), `popover-<tab>` (`cpu`, `ram`, `agents`, `disk`, `search`), `settings-<section>`, `welcome`, `permissions`, or `blocks-<component>` for specimens. Scenes that read this Mac end in `-live`; the bare name is the fixture scene. Window size and appearance stay flags (`-1024`, `-min`, `-light`, `-glass`), never part of a name. | agent's choice |
| Examples: `new-look-storage-scanning` → `storage-scanning`; `look-smart-clean-results` and `smart-clean-refresh-results` → one `smart-clean-results`; `smart-clean-refresh-results-1024` → `smart-clean-results` rendered with `-1024`; `look-region-cpu-hot` → `cpu-hot`; `look-process-memory-filter` → `memory-filter`; `stats-pages-agents-panel-repo` → `agents-panel-repo`; `stats-pages-search-results` → `search-results`; `agent-worktrees-confirm` → `agents-worktrees-confirm`; `apps-table-pick` → `storage-apps-pick`; `apps-review` → `storage-apps-uninstall-review`; `apps-updates-review` → `storage-apps-update-review`; `popover-frame-cpu` → `popover-cpu`; `popover-act-confirm` → `popover-cpu-quit-confirm`; `look-blocks-hub` → `blocks-hub`; `new-look-cleanup` → `blocks-cleanup-card`; `window-cpu` → `cpu-live`; `ram` → `memory-live`; `overview` → `overview-live`. | agent's choice |
| Where two scenes collide after the rename, the newer region set (`look-smart-clean-*`) stays and the other goes once both renders were compared. Popover page-slot scenes (`popover-page-*`) are redrawn as the whole popover (`popover-<tab>-<state>`), so one popover family remains. | agent's choice |
| **Test mechanism (chosen: B).** Options weighed: (A) a static check alone (each app view a scene file instantiates must be referenced from code reachable from `Main`/`TinyAppDelegate` with snapshot-only code stripped): cheap and in the house style (`check-*.py`), but blind to runtime routing, so it misses an unlisted screen (Battery, Network, the card screens), a fixed tab set (popover Network/Battery) and the `.apps` redirect, about half of today's DEAD and UNSURE scenes. (C) A render-time probe that tags routed roots: most faithful, but it instruments app views and only runs where scenes render (the 24-minute CI half). (B) Each scene declares what it draws, and the app's own routing tables answer whether that is reachable. | agent's choice |
| B in detail: a plain file outside `#if TINY_SNAPSHOTS` (so the logic checks compile it) holds `SceneSurface` per scene name: `.window(AppState.Screen)`, `.popover(PopoverPage)`, `.settings(SettingsSection)`, `.view(name)` for a sheet, dialog, welcome step or card, `.specimen([names])`. A logic check in `test-native.sh --quick` passes `.window` only for a screen in `NavigationSections.listed` or the `.apps` opener as `AppState.screen` resolves it, `.popover` only for `PopoverPage.tabOrder`, `.settings` only for `SettingsSection.listed(...)` with the built switches. A small `scripts/check-scene-views.py` (also `--quick`) checks each `.view`/`.specimen` name is a type referenced from app code reachable from `Main`/`TinyAppDelegate`, snapshot-only code stripped (the graph used for this inventory). The snapshot binary's `--check-scenes` (run before the renders in `--packaged-only`) fails when a `SnapshotScene` case has no entry or an entry names no case, so a new scene cannot skip the declaration. | agent's choice |
| Known limit of B: a scene that sets state no live view reads (the old `member`, `cpu-popover` kind) still passes; R4 and review catch those. | agent's choice |

## Inventory

The full table, one row per group of scenes with the view each draws, is in
[`inventory.md`](2026-12-05-snapshot-scenes-follow-app/inventory.md) (traced at `7e0c470`, 2026-12-05).

Totals: 553 scenes. LIVE 371, DEAD 121, SPECIMEN 38, UNSURE 23.

DEAD, by the view they draw (live replacement in brackets):

- `menu-bar-*` except `menu-bar-close-notice` and `menu-bar-item-*` (22): `PopoverFrame`, the old rail popover [`popover-frame-*`, `popover-page-*`].
- `agents-*` (8): `AgentsPage`; `.agents` routes to `AgentsBoardPage` [`stats-pages-agents-*`].
- `new-look-apps*` (19): written for `LookAppsPage`, which nothing reaches (`AppState.screen` turns `.apps` into Storage at its
  Applications level), so they render that level without their pick [`apps-table-*`; port `-filter*` first].
- `apps-updates`, `-versions`, `-working`, `-working-next`, `-done`, `-failed` (6): `UpdatesView`, only in `LookAppsPage`
  [`apps-table-update`, `-updating`, `-fail`]. `apps-get-review`, `-admin`, `-warning` (3): `CaskInstallSheet`; nothing calls
  `CaskState.openInstall` [none]. `apps-get-loading`, `-get-unread`, `-updates-loading`, `-updates-unread` (4): `CaskListStage`
  [`apps-table-calc`, `-fail`]. `apps-nobrew`: `HomebrewMissingView` [`apps-table-nobrew`]. `app-quit-control`: `AppQuitButton`
  in `LookDetailCard`, only in `LookAppsPage` [none needed].
- `window-clean-nav-caches`, `-developer`, `-files`, `clean-cards-live-*`, `clean-rows-*`, `clean-rows-cleaning`,
  `round-button-*`, `review-panes-*` (18): the per-screen Clean cards (`CleanCardsScreen`, `CleanRowsPage`, `CleanRoundButton`,
  `CleanReviewPanesSheet`), unlisted since CV1 [`look-smart-clean-*`, `window-smart-clean*`].
- `review`, `review-fixture`, `-all`, `-empty`, `-rules`, `-scope`, `-failed`, `-clean`, `permissions-review` (9):
  `CleanReviewSheet` [`look-smart-clean-review*`; rules panel `settings-kept`]. `report`, `permissions-denied` (2):
  `CleanReportView` [`look-smart-clean-done*`].
- `stats-session-bar`, `-core-grid`, `-ram-bar`, `-rail`, `-limit-tile`, `-table`, `-table-agents`, `-table-states` (8):
  0.5.1 blocks [`look-blocks-*`, `new-look-table`]. `stats-pages-verdict`, `-verdict-calm`, `-cards` (3): `StatsVerdict`,
  `StatsCard` [none]. `stats-pages-popover-cpu`, `-ram` (2): `ProcessPopoverContent` [`process-detail-*`].
- `resource-network`, `-waiting` (2): `NetworkStatsPage`; `.network` routes to `LookNetworkPage` first [none live].
- `member`, `app`, `minimum`, `cpu-app`, `ram-app`, `app-actions`, `process-actions` (7): a live page with the 0.5.1
  inspector or row selection set, which no live page reads, so each equals `overview`/`cpu`/`ram` [`process-detail-*`].
- `overview-popover`, `-ram`, `-disk`, `cpu-popover`, `ram-popover` (5): `previewedPopover`, read only by the dead
  `detailPopover`; Overview tiles have no popover [`process-detail-*`].
- `settings-keep-dialog`: the keep-path dialog over Settings; the app opens it only over Smart Clean (`openKeepPath`), and
  creates `SettingsView` with `.none` [none: add `smart-clean-keep-dialog`].

UNSURE (23), all because HN1, HN2 and HN4 parked the Network and Battery pages on purpose ("stay compiled, easy to bring
back") and nothing opens them: `battery-*` (10), `window-battery`, `window-network`, `look-region-network*` (4),
`popover-frame-network`, `popover-frame-battery`, `popover-page-network`, `popover-page-battery`, `popover-page-battery-first`,
`popover-act-battery`, and `window-status-sidebar` (its subject, the sidebar's status marks, is live; it sits on Network).

Views and files that go with the DEAD scenes (from a type-reference graph over `macos/Sources/Tiny`; the build is the final word,
and types used only through static-member lookup, such as `HandButtonStyle` via `.hand`, show up as false positives and stay):

- Old popover: `PopoverFrame`, `PopoverCapsule`, `PopoverQuit` (`MenuBarPopover.swift`), `PopoverPageView`, `PopoverLimitLine`
  (`MenuBarPopoverPages.swift`), the `!NewPopoverSwitch.built` branches and the switch itself (`MenuBarPopoverFrameModel.swift`,
  `MenuBarSettingsView.swift`, `MenuBarPopoverModel.swift`).
- 0.5.1 Agents: `AgentsScreen.swift`, `AgentsSessionsPanel.swift`, `AgentsLimitCard.swift`, `AgentsWarningCard.swift`,
  `AgentsPageModel` and `AgentsTab`; `ProcessesView`'s `.agents` fallback; `StatsPagesSwitch`'s off-region paths
  (`statsPage(for:)`, `openOnLegacyPage`).
- Clean cards: `CleanCardsScreen.swift`, `CleanCardsStatusBars.swift`, `CleanRowsPage.swift`, `CleanHeadroomRows.swift`,
  `CleanRoundButton.swift`, `CleanRunDock.swift`, `CleanPillStyle.swift`, `CleanPageControls.swift`, `HeadroomDiskBar.swift`,
  `CleanReviewPanesSheet.swift`, `CleanRoundModel`, `CleanReviewPanesCache`; `CleanFlowScreen`'s `.screen` kind and review sheet;
  `ProcessesView`'s card-screen branch. `CleanCatalog.Screen` stays: Smart Clean groups categories by it.
- Old review and report: `CleanReviewSheet.swift`, `CleanReviewRow.swift`, `CleanCategoryList.swift`,
  `CleanCategoryPopover.swift`, `CleanReportView`, `CleanRunDetailsSheet.swift`, `CleanSelectionView.swift`, `CleanStage.swift`,
  `ScreenHero.swift`, `DetailPopover`'s `PopoverCard`/`PopoverFact`/`PopoverSection`.
- Applications page and Homebrew lists: `LookAppsPage` (keep the live `UninstallReviewHost`/`CaskReviewHost` modifiers),
  `LookDetailCard`, `AppQuitButton.swift`, `UpdatesView.swift`, `CaskListStage.swift`, `CaskList`/`CaskTile` parts,
  `HomebrewMissingView.swift`, `AppsStage.swift`, `UninstallHero.swift`, `AppsScreen.swift` except `CaskReviewHost`,
  `CaskInstallSheet` and `CaskState.openInstall`; `NewLookPage.applications`.
- Stats 0.5.1: `StatsBars.swift`, `LimitTile`'s `LimitTileRow`/`LimitTile`/`LimitRow`, `StatsVerdict.swift`, `VerdictStyle.swift`,
  `StatsCard`, `ProcessPopoverContent.swift`, `DetailPopoverFrame`, `NetworkStatsScreen.swift`.
- Popover and inspector state: `OverviewReadingPopover` with `AppState.overviewPopover` and `performOverview(_: OverviewPopoverAction)`
  (no caller), `inspectGroup`/`inspectingGroup` where only scenes use them, `SettingsView(initialProtectionPanel:)`.
- If Q1 deletes the parked pages too: `BatteryStatsScreen.swift`, `BatteryStatsScreenTile.swift`, `LookNetworkPage.swift`,
  `MachineChart.swift`, `MenuBarPopoverBattery.swift`, `PopoverNetworkPage`, `ResourceTableView.swift`, `ResourceChart.swift`,
  `StatsDetailPane.swift`, `StatsList`, `StatsListSkeleton.swift`, and then `StatsChipGroup`/`StatsRangeControl` (making
  `stats-controls` dead too).

Things the cleanup must also change: `--snapshot` with no scene renders `member` (`runSnapshot`), the interactive fixture set
names `agents-sessions` and `apps`, `stats-block-scenes.sh` groups (`MENU_BAR_POPOVER_SCENES`, `AGENTS_SCREEN_SCENES`,
`RESOURCE_SCENES`, `BATTERY_SCENES`, `STATS_BLOCK_SCENES`, `APP_QUIT_SCENES`, parts of `NEW_LOOK_SCENES`), the tests of deleted
models (for example `CleanRoundButtonTests`, `CleanReviewPanesTests`, parts of `OverviewBoardTests`), and these docs:

- `AGENTS.md:112` points to `stats-block-scenes.sh` as the "current scene" list; it holds every DEAD group above.
- `docs/internals/desktop-clean.md:36` says the old Clean screen is "drawn only by snapshot scenes".
- `macos/Sources/Tiny/FolderScopeSnapshot.swift:6` says the folder scenes render "with `-v2`" (no such suffix any more).
- `../tiny-cli/.claude/skills/verify/SKILL.md:18` (`review` scene), `:50` (`review-panes-*`; "the popover, Agents, resource and
  Battery scenes"), `:67` (`review-panes-*`), `:81` (example trailer with `review-panes-caches`).

## Constraints

- Scene renders never touch real data; nothing in this change runs a real clean.
- Deleting a test of a deleted model is part of deleting that model, not editing a check to pass; the PR names each one.
- `CleanCatalog.Screen`, the FFI and core contracts are untouched.

## Open questions

- Q1: settled by D5 (2026-12-05).
- Q2: the dead code no scene draws (the graph also found `CPUSuspectsModel`, `CPUHourBand`, `LookFolderOptions`,
  `LookLargeFilesStage`, `SmartCleanRefreshCleaningView`, `SmartCleanManualSection`, `LookPageMenu`, `LookDetailPage`, among
  others). Recommended: a separate follow-up change, not this one.

## Status

- Done (2026-12-05, branch `chore/scene-cleanup`, PR linked below once open):
  - R1: 194 of 553 scenes gone (the 121 DEAD, the 23 Network and Battery scenes per D5, `stats-controls`, scenes that drew the
    same page as another, and the size-named copies). Six states only the old Smart Clean renderer drew moved into
    `smart-clean-*`. 50 app source files deleted, plus their routing branches (`ProcessesView` card-screen and `AgentsScreen`
    branches, `NewLookPage.applications`/`.network`, `MenuBarPopover`'s `PopoverFrame` branch, `CleanFlowScreen`'s card kind). The
    scene check then caught `LookCallout` and `LookSummaryStrip`, drawn only by specimens; both deleted.
  - Kept although the inventory called them dead, because live code uses them: `ReportOutcome`/`StoppedNotice`
    (`UninstallReportParts.swift`), `LookDetailHeader`/`LookHairline`, `CaskIconView`/`CaskColumns`, `StatsRowIconView`,
    `PopoverLeadView`/`PopoverFacts`/`PopoverList`, `ClaudeLimitsOffer`, `ContentHeightKey`, `StatsMoreMenu`. Left for Q2 (no
    scene draws them, but live tests or models still use them): `NewPopoverSwitch` paths, `StatsPagesSwitch.statsPage(for:)`,
    `AgentsPageModel`, `CleanRoundModel`, `CleanReviewPanesCache`, `VerdictStyle`, `MachineChartModel`, `OverviewReadingPopover`,
    `CaskInstallSheet`, the `.network`/`.battery` cases of `Screen` and `PopoverPage`, and the Battery models.
  - R2: 365 scenes, named by screen, 216 renamed. `look-smart-clean-*` and `smart-clean-refresh-*` merged into `smart-clean-*`
    (the look set kept where both drew one state); window size is the `-1024` flag (`-small` and `-1440` names dropped, 1440 × 850
    is `TINY_SNAPSHOT_SIZE=1440x850`); `popover-page-*` states draw the whole popover. `stats-block-scenes.sh` is now
    `scripts/scenes.sh`, grouped by screen; `snapshot-native.sh @<group>` renders a group. Swift case names stay as they were.
  - R3: `SceneSurfaces.swift`, `SceneSurfaceTests` (native-checks), `scripts/check-scene-views.py` (`--quick`), and the snapshot
    binary's `--check-scenes` (before the renders in `--packaged-only`).
  - R4: the cut-over rule and the scene naming rule in `AGENTS.md` (Native macOS rules); living docs and `tiny-cli`'s verify skill
    updated.
  - Test edited (not deleted): `NewLookTests.everyBuildRoutesTheSixScreens` pinned the routes R1 deletes (`.apps` to
    `LookAppsPage`, `.network`); it now pins the six routed screens. No test file deleted.
- Checks run (2026-12-05, on the branch):
  - `scripts/test-native.sh --quick`: exit 0, including `PASS: 365 scenes each draw a page, popover tab or Settings section the
    app reaches; Battery and Network fail` and `PASS: 66 view and specimen scenes name 44 app view types, each reached outside
    snapshot code`.
  - `scripts/test-native.sh --packaged-only`: exit 0; `PASS: 365 scenes each declare a surface the app reaches`, `PASS: 472 scenes
    in 15 screen groups render`.
  - The 76 scenes outside that list rendered once from the debug snapshot build: 76 of 76, no failure, no overflow.
  - AC3 grep on `Snapshot.swift`: no match.
  - AC5 by hand: three probe scenes (`.window(.battery)`, `.popover(.network)`, `.view("SmartCleanRefreshCleaningView")`) made
    `--check-scenes` exit 1 with `FAIL: probe-battery draws a surface the app does not reach: the sidebar does not list Battery` and
    `FAIL: probe-network-tab ... no popover tab opens network`, and `check-scene-views.py` exit 1 with `FAIL: probe-orphan draws
    SmartCleanRefreshCleaningView, which nothing in the app reaches outside snapshot code`; probes removed.
  - Renders looked at: `overview`, `popover-cpu-scrolled`, `smart-clean-review-1024`, `storage-1024`: all look v2.
- Remaining: Q2 (dead code no scene draws), a separate change.
- Blockers: none.

/goal Every SnapshotScene draws a view the running app reaches and is named by its screen: the DEAD scenes in docs/specs/2026-12-05-snapshot-scenes-follow-app/inventory.md and their dead views are deleted, the scene check fails on an unreachable surface or view type and passes on the tree, the cut-over rule is in AGENTS.md, and scripts/test-native.sh --quick and --packaged-only both exit 0.
