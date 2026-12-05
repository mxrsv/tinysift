# Snapshot scene inventory (2026-12-05)

Part of [the spec](../2026-12-05-snapshot-scenes-follow-app.md). Every `SnapshotScene` case in [`Snapshot.swift`](../../../macos/Sources/Tiny/Snapshot.swift) at `main` 2026-12-05, grouped by the file that renders it. Rows that share a class, a drawn view and a note are merged; every case appears exactly once.

Totals: 553 scenes. LIVE 371, DEAD 121, SPECIMEN 38, UNSURE 23.

Classes: **LIVE** draws a view the running app shows (routing traced from `TinyApp`/`TinyAppDelegate` with every `*Switch.built` as built). **DEAD** draws a view, or a view state, the app no longer reaches. **SPECIMEN** draws components outside a screen; the note says which are live. **UNSURE** the facts are settled (nothing opens the view) but the class waits on an owner decision: the pages HN1/HN2/HN4 parked on purpose.

How reachability was decided: `ProcessesView.page` routes `state.screen` (`NewLookPageView` first, then Smart Clean, card screens, Agents); `AppState.screen`'s didSet turns `.apps` into Storage at its Applications level; the sidebar and Search list only `NavigationSections.listed` (Overview, CPU, Memory, Agents, Smart Clean, Large Files, Browsers, Storage) plus Applications; Search's port results (which land on Network) are gated on Network being listed; the popover draws `PopoverTabbedFrame` (`NewPopoverSwitch.built`) with tabs fixed to CPU, RAM, Agents, Disk; Settings lists every `SettingsSection`; the window content is `FirstRunLookGate` (Welcome, the permission step) around `ProcessesView`. A type-reference graph over `macos/Sources/Tiny` (snapshot-only code stripped) confirmed which views have no caller outside scenes.


## Snapshot.swift (real Mac) (20)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `overview`, `cpu`, `ram`, `notice`, `overview-no-disk` | LIVE | ProcessesView → LookOverviewPage / LookCPUPage / LookMemoryPage | – |
| `member`, `app`, `cpu-app`, `ram-app`, `minimum`, `app-actions`, `process-actions` | DEAD | ProcessesView on a live page, but the state the scene sets (`inspectGroup`/`selectGroup`: the 0.5.1 inspector and row selection) is read by no live page, so the render equals `overview`/`cpu`/`ram` | `overview`, `cpu`, `ram` (with `-min`); the live detail is `process-detail-*`. `member` is also the default scene of `--snapshot` with no name |
| `smart-clean-live` | LIVE | ProcessesView → SmartCleanRefreshScreen → LookSmartCleanPage | – |
| `review` | DEAD | CleanReviewSheet (no caller outside scenes) | `look-smart-clean-review*` (Review modal, CleanReviewPanel) |
| `window-agents`, `window-cpu`, `window-ram`, `window-overview` | LIVE | ProcessesView → AgentsBoardPage / Look pages | – |
| `window-battery` | UNSURE | ProcessesView → BatteryStatsScreen; `.battery` is listed nowhere (NavigationSections, Search pages, popover tabs) since HN1, and the stranded-screen guard sends it back to Overview | parked by HN1/HN4: owner decides |
| `window-network` | UNSURE | ProcessesView → LookNetworkPage; Network is listed nowhere since HN1 (sidebar, Search pages; port results are gated on Network being listed), so no path opens it | parked by HN1/HN4: owner decides whether parked pages count as dead |

## SidebarCleanFixtureSnapshot.swift (8)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `review-fixture`, `review-all`, `review-empty`, `review-rules`, `review-scope`, `review-failed`, `review-clean` | DEAD | CleanReviewSheet (no caller outside scenes) | `look-smart-clean-review*`; rules panel: `settings-kept` |
| `sidebar-drag` | LIVE | ProcessesView › Storage at minimum size; drives the sidebar drag handle (a check, not a look) | – |

## Snapshot.swift (3)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `report` | DEAD | CleanReportView (no caller outside scenes) | `look-smart-clean-done*` |
| `clean-settings` | LIVE | SettingsView › Clean (same render as `settings-clean`) | duplicate of `settings-clean` |
| `dialog` | SPECIMEN | ConfirmDialogCard ×6 copies (live component); two copies are `CleanState.requestMove()` base copies, which Smart Clean renames before showing | – |

## NewLookStorageSnapshot.swift (17)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `new-look-storage`, `new-look-storage-1024`, `new-look-storage-1440`, `new-look-storage-idle`, `new-look-storage-scanning`, `new-look-storage-opening`, `new-look-storage-cancelled`, `new-look-storage-failed`, `new-look-storage-unavailable`, `new-look-storage-partial`, `new-look-storage-other`, `new-look-storage-file`, `new-look-storage-full`, `new-look-storage-search`, `new-look-storage-search-worst`, `new-look-storage-empty`, `new-look-storage-worst` | LIVE | ProcessesView → LookStorageMergedPage | – |

## NewLookLargeFilesSnapshot.swift (29)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `new-look-large-files`, `new-look-large-files-idle`, `new-look-large-files-scanning`, `new-look-large-files-picked`, `new-look-large-files-panel`, `new-look-large-files-moved`, `new-look-large-files-none`, `new-look-large-files-unreadable`, `new-look-large-files-filtered`, `new-look-large-files-filter-empty`, `new-look-large-files-small`, `new-look-large-files-elsewhere`, `new-look-large-files-worst`, `new-look-large-files-panel-narrow`, `new-look-large-files-failed`, `new-look-large-files-stopped`, `new-look-large-files-busy`, `new-look-large-files-none-folder`, `new-look-large-files-none-moved`, `new-look-large-files-idle-stale`, `new-look-large-files-modal`, `new-look-large-files-modal-1024`, `new-look-large-files-modal-worst`, `new-look-large-files-row-picked`, `new-look-large-files-moving`, `new-look-large-files-move-stopped`, `new-look-large-files-unreadable-worst`, `new-look-large-files-failed-worst`, `new-look-large-files-scanning-folder` | LIVE | ProcessesView → LookLargeFilesPage | – |

## UninstallFixture.swift (10)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `apps`, `apps-report`, `apps-loading`, `apps-failed`, `apps-empty`, `apps-report-loading` | LIVE | ProcessesView; `screen = .apps` redirects to Storage › Applications (LookApplicationsLevel) | written for the old Apps screen; overlaps `apps-table-*` |
| `apps-review`, `apps-review-running`, `apps-review-unsearched` | LIVE | UninstallReviewSheet (UninstallReviewHost on LookApplicationsLevel) | – |
| `apps-report-details` | LIVE | UninstallReportView (LookApplicationsLevel report sheet) | – |

## CaskFixture.swift (18)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `apps-get-review`, `apps-get-admin`, `apps-get-warning` | DEAD | CaskInstallSheet; `CaskState.openInstall` has no caller, so no install review opens | none |
| `apps-updates`, `apps-updates-working`, `apps-updates-working-next`, `apps-updates-done`, `apps-updates-failed`, `apps-updates-versions` | DEAD | UpdatesView, drawn only by LookAppsPage (unreachable)  | `apps-table-update`, `apps-table-updating`, `apps-table-fail` |
| `apps-updates-review`, `apps-updates-blocked`, `apps-updates-warning`, `apps-updates-review-missing` | LIVE | CaskUpdateSheet (CaskReviewHost on LookApplicationsLevel) | – |
| `apps-nobrew` | DEAD | HomebrewMissingView (no caller outside scenes) | `apps-table-nobrew` |
| `apps-get-loading`, `apps-get-unread`, `apps-updates-loading`, `apps-updates-unread` | DEAD | CaskListStage (no caller outside scenes) | `apps-table-calc`, `apps-table-fail` |

## LandingSnapshot.swift (3)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `landing-overview`, `landing-storage`, `landing-apps` | LIVE | ProcessesView (Overview, Storage, Storage › Applications via the `.apps` redirect) | – |

## PermissionSnapshot.swift (40)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `permissions-intro` | LIVE | PermissionWelcomeStep (FirstRunLookGate) | – |
| `permissions-fda`, `permissions-finder` | LIVE | PermissionGuideView (permission sheet) | – |
| `permissions-settings` | LIVE | PermissionsSettingsView (Settings › Permissions) | – |
| `permissions-unavailable` | LIVE | LookStorageMergedPage with a refused scan | – |
| `settings-permissions`, `settings-clean`, `settings-updates`, `settings-about`, `settings-kept`, `settings-permissions-busy`, `settings-clean-trash`, `settings-clean-busy`, `settings-updates-ready`, `settings-updates-checking`, `settings-permissions-observed`, `settings-kept-empty`, `settings-kept-unavailable`, `settings-general`, `settings-general-login-off`, `settings-general-shortcut`, `settings-general-recording`, `settings-general-keypad`, `settings-general-shortcut-set`, `settings-alerts-widest`, `settings-menu-bar`, `settings-menu-bar-numbers`, `settings-menu-bar-warn`, `settings-menu-bar-wide`, `settings-monitor`, `settings-agents`, `settings-alerts`, `settings-alerts-denied`, `settings-alerts-allowed`, `settings-permissions-notifications`, `settings-panes`, `settings-general-approval` | LIVE | SettingsView (TinyApp Settings scene), every listed section | – |
| `settings-keep-dialog` | DEAD | the keep-path dialog (live) hosted by SettingsView via `initialProtectionPanel: .keep`; the app creates SettingsView with `.none` only and opens `.keep` over Smart Clean (`openKeepPath`), so this host/dialog pair never shows | none: a `smart-clean-keep-dialog` scene over LookSmartCleanPage would cover it |
| `permissions-review` | DEAD | CleanReviewSheet | `permission-warnings-smart*`, `look-smart-clean-review*` |
| `permissions-denied` | DEAD | CleanReportView | `look-smart-clean-done-failed` |

## AppQuitControlSnapshot.swift (1)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `app-quit-control` | DEAD | SPECIMEN of AppQuitButton in a LookDetailCard; both are drawn only by LookAppsPage, which is unreachable | none needed (Smart Clean held-quit uses SmartCleanHeldQuitButton) |

## RefreshSnapshot.swift (14)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `overview-healthy`, `overview-stale`, `overview-unavailable`, `overview-incomplete`, `overview-paused`, `overview-warning`, `overview-critical`, `cpu-fixture`, `ram-fixture` | LIVE | ProcessesView → LookOverviewPage / LookCPUPage / LookMemoryPage on LandingFixture data | – |
| `overview-popover`, `overview-popover-ram`, `overview-popover-disk`, `cpu-popover`, `ram-popover` | DEAD | ProcessesView plus `previewedPopover`, which only the dead `detailPopover` (CleanCategoryList) reads; Overview tile popovers (`OverviewReadingPopover`) have no caller, so the render equals the base page | CPU/RAM: `process-detail-*`; Overview tiles: none (no tile popover exists) |

## StatsBlocksSnapshot.swift (9)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `stats-session-bar`, `stats-core-grid`, `stats-ram-bar`, `stats-rail`, `stats-limit-tile`, `stats-table`, `stats-table-agents`, `stats-table-states` | DEAD | SPECIMEN of 0.5.1 blocks: LargeSessionBar, CoreGrid, RAMBar, StatsRailItem, LimitTileRow, StatsList; reached only from AgentsScreen / BatteryStatsScreen / NetworkStatsScreen or nothing | `look-blocks-*`, `new-look-table` |
| `stats-controls` | SPECIMEN | StatsChipGroup, StatsRangeControl, StatsMoreMenu live; StatsSearchField dead (0.5.1 lists only) | – |

## MenuBarPopoverSnapshot.swift (23)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `menu-bar-agents`, `menu-bar-none`, `menu-bar-cpu`, `menu-bar-ram`, `menu-bar-disk`, `menu-bar-cpu-low`, `menu-bar-disk-low`, `menu-bar-waiting`, `menu-bar-agents-low`, `menu-bar-agents-off`, `menu-bar-network`, `menu-bar-battery`, `menu-bar-battery-low`, `menu-bar-battery-charging`, `menu-bar-battery-plugged`, `menu-bar-battery-first`, `menu-bar-battery-quiet`, `menu-bar-battery-waiting`, `menu-bar-battery-unreadable`, `menu-bar-battery-no-list`, `menu-bar-battery-disk-low`, `menu-bar-no-battery` | DEAD | PopoverFrame (old rail popover); MenuBarPopover draws PopoverTabbedFrame since `NewPopoverSwitch.built = true` | `popover-frame-*`, `popover-page-*` (battery/network: none) |
| `menu-bar-close-notice` | LIVE | MenuBarCloseNoticeView (MenuBarController shows it) | – |

## MenuBarPopoverFrameSnapshot.swift (9)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `popover-frame-cpu`, `popover-frame-ram`, `popover-frame-agents`, `popover-frame-disk`, `popover-frame-calm`, `popover-frame-short` | LIVE | PopoverTabbedFrame + PopoverPageContent (MenuBarPopover with `NewPopoverSwitch.built`) | – |
| `popover-frame-network`, `popover-frame-battery` | UNSURE | PopoverTabbedFrame on a Network / Battery page that no tab opens (`tabOrder` = CPU, RAM, Agents, Disk; HN2) | parked by HN2/HN4: owner decides |
| `popover-frame-no-battery` | LIVE | PopoverTabbedFrame on CPU with no battery: renders as `popover-frame-cpu`, since no tab is Battery any more | duplicate of `popover-frame-cpu` |

## AgentsScreenSnapshot.swift (8)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `agents-limits`, `agents-sessions`, `agents-ended`, `agents-ended-limits`, `agents-none`, `agents-waiting`, `agents-limit-states`, `agents-no-limits` | DEAD | AgentsPage (AgentsScreen); ProcessesView routes `.agents` to AgentsBoardPage because `StatsPagesSwitch.built` holds every region | `stats-pages-agents-*` |

## ResourceStatsSnapshot.swift (2)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `resource-network`, `resource-network-waiting` | DEAD | NetworkStatsPage (NetworkStatsScreen); `.network` routes to LookNetworkPage first | none live (`look-region-network*` is the parked look v2 page) |

## BatteryStatsScreenSnapshot.swift (10)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `battery-on`, `battery-low`, `battery-charging`, `battery-plugged`, `battery-collecting`, `battery-quiet`, `battery-unavailable`, `battery-hidden`, `battery-unreadable`, `battery-gap` | UNSURE | BatteryStatsPage (BatteryStatsScreen); Battery is unlisted in every build (HN1), nothing opens it | parked by HN1/HN4: owner decides |

## NewLookSnapshot.swift (4)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `new-look-blocks`, `new-look-blocks-waiting` | SPECIMEN | block gallery: live except LookLink, LookCallout, LookScrim (no caller outside scenes) | – |
| `new-look-table`, `new-look-toast` | SPECIMEN | LookTable / ActionToast: live | – |

## NewLookPageSnapshot.swift (8)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `new-look-overview`, `new-look-overview-hot`, `new-look-memory`, `new-look-cpu`, `new-look-overview-real`, `new-look-memory-real`, `new-look-cpu-real` | LIVE | ProcessesView → LookOverviewPage / LookMemoryPage / LookCPUPage | – |
| `new-look-cleanup` | SPECIMEN | LookCleanupCard (Overview's cleanup card) in six states: live | – |

## NewLookAppsSnapshot.swift (19)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `new-look-apps`, `new-look-apps-free`, `new-look-apps-quit`, `new-look-apps-names`, `new-look-apps-updates`, `new-look-apps-updating`, `new-look-apps-loading`, `new-look-apps-failed`, `new-look-apps-empty`, `new-look-apps-no-brew`, `new-look-apps-filter`, `new-look-apps-filter-none`, `new-look-apps-filter-follow`, `new-look-apps-updates-names`, `new-look-apps-updates-empty`, `new-look-apps-updates-loading`, `new-look-apps-updates-failed`, `new-look-apps-updates-done`, `new-look-apps-updates-partial` | DEAD | written for LookAppsPage, which nothing reaches: `screen = .apps` redirects to Storage › Applications in `AppState.screen`'s didSet; the render is LookApplicationsLevel without the scene's pick (`lookAppsStart` is LookAppsPage's key; the level reads `appsLevelStart`) | `apps-table-*`; `-filter*` have no apps-table twin (port them) |

## SmartCleanRefreshSnapshot.swift (33)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `smart-clean-refresh-idle`, `smart-clean-refresh-scanning`, `smart-clean-refresh-results`, `smart-clean-refresh-review`, `smart-clean-refresh-review-selected`, `smart-clean-refresh-cleaning`, `smart-clean-refresh-done`, `smart-clean-refresh-cleaning-1024`, `smart-clean-refresh-done-stopped`, `smart-clean-refresh-done-trash`, `smart-clean-refresh-results-1024`, `smart-clean-refresh-results-1440`, `smart-clean-refresh-idle-1024`, `smart-clean-refresh-idle-1440`, `smart-clean-refresh-scanning-1024`, `smart-clean-refresh-scanning-1440`, `smart-clean-refresh-review-1024`, `smart-clean-refresh-review-1440`, `smart-clean-refresh-review-in-use`, `smart-clean-refresh-review-models`, `smart-clean-refresh-review-narrow`, `smart-clean-refresh-review-selected-1024`, `smart-clean-refresh-review-selected-1440`, `smart-clean-refresh-cleaning-1440`, `smart-clean-refresh-done-1024`, `smart-clean-refresh-done-1440`, `smart-clean-refresh-done-stopped-1024`, `smart-clean-refresh-done-stopped-1440`, `smart-clean-refresh-done-trash-1024`, `smart-clean-refresh-done-trash-1440`, `smart-clean-refresh-scanning-reduce-motion`, `smart-clean-refresh-results-floor`, `smart-clean-refresh-results-reduce-motion` | LIVE | SmartCleanRefreshPage → LookSmartCleanPage (same page as `look-smart-clean-*`) | – |

## CleanCardsSnapshot.swift (3)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `clean-rows-developer`, `clean-rows-states`, `clean-rows-marked` | DEAD | CleanRowsPage (only inside CleanCardsScreen) | `look-smart-clean-results*` |

## CleanRoundButtonSnapshot.swift (4)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `round-button-ready`, `round-button-cleaning`, `round-button-done`, `round-button-partial` | DEAD | CleanRoundButton (only in CleanRowsPage) | `look-smart-clean-results`, `-cleaning`, `-done` |

## CleanRunSnapshot.swift (1)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `clean-rows-cleaning` | DEAD | CleanCardsScreen during a run | `look-smart-clean-cleaning*` |

## CleanNavigationSnapshot.swift (9)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `window-smart-clean`, `window-smart-clean-results`, `window-smart-clean-mine`, `window-smart-clean-busy` | LIVE | ProcessesView → Smart Clean (LookSmartCleanPage) | – |
| `window-clean-nav-caches`, `window-clean-nav-developer`, `window-clean-nav-files` | DEAD | ProcessesView → CleanFlowScreen(.screen) → CleanCardsScreen; the three card screens are unlisted (CV1) and nothing sets `screen` to them | `window-smart-clean*`, `look-smart-clean-*` |
| `window-clean-nav-apps` | LIVE | ProcessesView; `screen = .apps` redirects to Storage › Applications (LookApplicationsLevel) | duplicate of `storage-level-applications` |
| `window-clean-nav-storage` | LIVE | ProcessesView → LookStorageMergedPage | – |

## StatusSidebarSnapshot.swift (1)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `window-status-sidebar` | UNSURE | ProcessesView on Network with CLEAN rows busy: the subject (LookSidebar status marks) is live, the page behind it is the parked Network page | re-point to a listed page (Overview) whatever the parked decision |

## CleanReviewPanesSnapshot.swift (4)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `review-panes-developer`, `review-panes-caches`, `review-panes-files`, `review-panes-xcode` | DEAD | CleanReviewPanesSheet; CleanFlowScreen opens it only from CleanCardsScreen hooks | `look-smart-clean-review-*` |

## CleanCardsLiveSnapshot.swift (3)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `clean-cards-live-caches`, `clean-cards-live-developer`, `clean-cards-live-files` | DEAD | CleanCardsScreen (card screens unlisted, CV1) | `look-smart-clean-*` |

## AgentsBoardSnapshot.swift (20)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `stats-pages-agents-default`, `stats-pages-agents-one`, `stats-pages-agents-calm`, `stats-pages-agents-panel-session`, `stats-pages-agents-panel-repo`, `stats-pages-agents-none`, `stats-pages-agents-limits-off`, `stats-pages-agents-waiting`, `stats-pages-agents-tools-off`, `agent-worktrees`, `agent-worktrees-measuring`, `agent-worktrees-none`, `agent-worktrees-no-git`, `agent-worktrees-confirm`, `agent-worktrees-moving`, `agent-worktrees-partial`, `stats-pages-agents-worst`, `stats-pages-agents-partial`, `stats-pages-agents-ended-toast`, `agent-worktrees-failed` | LIVE | LookAgentsPage (AgentsBoardPage), worktrees card, ConfirmDialogScene | – |

## MenuBarPopoverPagesSnapshot.swift (15)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `popover-page-cpu`, `popover-page-ram`, `popover-page-agents`, `popover-page-disk`, `popover-page-cpu-scrolled`, `popover-page-ram-hover`, `popover-page-ram-hover-name`, `popover-page-first-open`, `popover-page-disk-first-open`, `popover-page-agents-none`, `popover-page-agents-off`, `popover-page-agents-notify` | LIVE | PopoverPageContent / PopoverCPUPage / PopoverRAMPage (the tabbed frame's page slot) | – |
| `popover-page-network`, `popover-page-battery`, `popover-page-battery-first` | UNSURE | PopoverNetworkPage / PopoverBatteryPage, reachable only for pages no tab opens (HN2) | parked by HN2/HN4: owner decides |

## MenuBarPopoverActSnapshot.swift (7)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `popover-act-cpu`, `popover-act-ram`, `popover-act-refused`, `popover-act-worst-name`, `popover-act-confirm`, `popover-act-result` | LIVE | PopoverTabbedFrame + PopoverPickActions / PopoverResultLine | – |
| `popover-act-battery` | UNSURE | PopoverTabbedFrame on a Battery page; the tabs are fixed to CPU, RAM, Agents, Disk (`PopoverPage.tabOrder`, HN2) | parked by HN2/HN4: owner decides |

## MenuBarPopoverSearchSnapshot.swift (9)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `popover-search-typing`, `popover-search-one`, `popover-search-none`, `popover-search-worst`, `popover-search-waiting`, `popover-search-refused`, `popover-search-unmeasured`, `popover-search-left`, `popover-search-short` | LIVE | PopoverTabbedFrame + PopoverSearchPage | – |

## MenuBarItemSnapshot.swift (2)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `menu-bar-item-logo`, `menu-bar-item-numbers` | SPECIMEN | MenuBarItemImage (status item picture): live | – |

## StatsPagesSnapshot.swift (7)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `stats-pages-verdict`, `stats-pages-verdict-calm`, `stats-pages-cards` | DEAD | SPECIMEN of StatsVerdict / StatsCard / StatsLabelChip (no caller outside scenes or dead pages) | none |
| `stats-pages-logos`, `stats-pages-sidebar` | SPECIMEN | AgentLogoStack, StatsRowIconView / SidebarSearchButton, SidebarRow: live | – |
| `stats-pages-popover-cpu`, `stats-pages-popover-ram` | DEAD | ProcessPopoverContent (no caller outside scenes) | `process-detail-*` |

## SearchSnapshot.swift (4)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `stats-pages-search-results`, `stats-pages-search-actions`, `stats-pages-search-confirm`, `stats-pages-search-none` | LIVE | SearchModalView over LookSidebar | – |

## ProcessDetailClustersSnapshot.swift (11)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `process-detail-chrome`, `process-detail-chrome-open`, `process-detail-code-cpu`, `process-detail-safari`, `process-detail-ended`, `process-detail-protected`, `process-detail-fold`, `process-detail-session`, `process-detail-drag`, `process-detail-drag-refused`, `process-detail-cpu-worst` | LIVE | ProcessDetailClustersView (StatsDetailPanel, AgentsDetailPanel) | – |

## WelcomeLookSnapshot.swift (1)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `welcome` | LIVE | WelcomeLookPage (FirstRunLookGate in TinyApp) | – |

## LookBlocksSnapshot.swift (4)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `look-blocks-toolbar`, `look-blocks-notice` | SPECIMEN | toolbar / floating notice blocks: all live | – |
| `look-blocks-surfaces`, `look-blocks-sidebar-hidden` | SPECIMEN | surfaces gallery: live except LookCallout (no caller outside scenes) | – |

## LookV2BlocksSnapshot.swift (10)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `look-blocks-lanes`, `look-blocks-lanes-worst`, `look-blocks-bar`, `look-blocks-bar-worst`, `look-blocks-hub`, `look-blocks-hub-worst` | SPECIMEN | LookLaneChart, LookSteppedBar, LookRingHub: live | – |
| `look-blocks-large-files`, `look-blocks-large-files-worst` | SPECIMEN | LookKindChips, LookGroupBand, LookRecognitionSlot live; LookSummaryStrip has no caller outside scenes | – |
| `look-blocks-avatar`, `look-blocks-quit-line` | SPECIMEN | LookProfileAvatar, LookQuitLine live (Browsers); the LookDetailCard they sit in is drawn only by the dead LookAppsPage | – |

## LookV2BroomSnapshot.swift (1)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `look-broom` | SPECIMEN | BroomGlyph / GlyphImage: live (Smart Clean hub) | – |

## LookRegionCPUMemoryNetworkSnapshot.swift (14)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `look-region-cpu-empty`, `look-region-cpu-hot`, `look-region-cpu-worst`, `look-region-memory-empty`, `look-region-memory-hot`, `look-region-memory-worst`, `look-region-cpu-error`, `look-region-cpu-partial`, `look-region-memory-error`, `look-region-memory-partial` | LIVE | ProcessesView → LookCPUPage / LookMemoryPage | – |
| `look-region-network`, `look-region-network-empty`, `look-region-network-hot`, `look-region-network-worst` | UNSURE | LookNetworkPage (drawn directly); Network is parked (HN1) | parked by HN1/HN4: owner decides |

## LookProcessTableSnapshot.swift (7)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `look-process-cpu-filter`, `look-process-cpu-no-match`, `look-process-cpu-crowded`, `look-process-memory-filter`, `look-process-memory-no-match`, `look-process-memory-crowded` | LIVE | ProcessesView → LookCPUPage / LookMemoryPage (table filter) | – |
| `look-process-count` | SPECIMEN | LookProcessCountSpecimen over LookTable: live | – |

## AppsTableSnapshot.swift (12)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `apps-table`, `apps-table-calc`, `apps-table-idle`, `apps-table-pick`, `apps-table-update`, `apps-table-waiting`, `apps-table-measuring`, `apps-table-quit`, `apps-table-refuse`, `apps-table-fail`, `apps-table-updating`, `apps-table-nobrew` | LIVE | LookApplicationsLevel (Storage › Applications) | – |

## LookSmartCleanSnapshot.swift (39)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `look-smart-clean-idle`, `look-smart-clean-waiting`, `look-smart-clean-failed`, `look-smart-clean-scanning`, `look-smart-clean-results`, `look-smart-clean-ticked-1`, `look-smart-clean-ticked-5`, `look-smart-clean-ticked-7`, `look-smart-clean-empty`, `look-smart-clean-worst`, `look-smart-clean-review`, `look-smart-clean-cleaning`, `look-smart-clean-done`, `look-smart-clean-done-stopped`, `look-smart-clean-done-trash`, `look-smart-clean-done-small`, `look-smart-clean-scanning-worst`, `look-smart-clean-results-finder`, `look-smart-clean-cleaning-worst`, `look-smart-clean-done-empty`, `look-smart-clean-done-worst`, `look-smart-clean-done-failed`, `look-smart-clean-review-small`, `look-smart-clean-review-trash`, `look-smart-clean-review-keep`, `look-smart-clean-results-held`, `look-smart-clean-results-held-small`, `look-smart-clean-results-held-tool`, `look-smart-clean-results-refused`, `look-smart-clean-results-huge`, `look-smart-clean-review-transcripts`, `look-smart-clean-review-toolchains`, `look-smart-clean-review-output`, `look-smart-clean-review-ai`, `look-smart-clean-review-packages`, `look-smart-clean-review-selected`, `look-smart-clean-review-packages-small`, `look-smart-clean-review-trash-list` | LIVE | SmartCleanRefreshPage → LookSmartCleanPage | – |
| `look-smart-clean-sidebar` | SPECIMEN | SidebarRowFace (Smart Clean row): live | – |

## FolderScopeSnapshot.swift (16)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `folder-storage`, `folder-storage-outside`, `folder-storage-opaque`, `folder-storage-guarded`, `folder-storage-worst`, `folder-smart-clean-scanning`, `folder-smart-clean-results`, `folder-smart-clean-review`, `folder-smart-clean-confirm`, `folder-smart-clean-done`, `folder-smart-clean-done-home`, `folder-smart-clean-empty`, `folder-smart-clean-results-worst`, `folder-smart-clean-done-worst`, `folder-large-files`, `folder-large-files-worst` | LIVE | ProcessesView / SmartCleanRefreshPage on a folder, ConfirmDialogCard | – |

## ScanAutomaticallySnapshot.swift (10)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `scan-auto-card-weekly`, `scan-auto-card-off`, `scan-auto-card-monthly`, `scan-auto-card-missed`, `scan-auto-card-power`, `scan-auto-card-failed`, `scan-auto-card-running`, `scan-auto-card-notifications-off`, `scan-auto-card-desktop`, `scan-auto-card-narrow` | SPECIMEN | ScanAutomaticallyCard (Smart Clean rail): live | – |

## LookOverviewSnapshot.swift (3)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `new-look-overview-empty`, `new-look-overview-worst`, `new-look-overview-partial` | LIVE | ProcessesView → LookOverviewPage | – |

## DiskBreakdownSnapshot.swift (12)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `storage-disk-never`, `storage-disk-measuring`, `storage-disk`, `storage-disk-system`, `storage-disk-failed`, `storage-disk-worst`, `storage-disk-saved`, `storage-disk-back`, `storage-level-applications`, `storage-level-group`, `storage-level-gap`, `storage-level-folder` | LIVE | ProcessesView → LookStorageMergedPage (breakdown and levels) | – |

## LookBrowsersSnapshot.swift (22)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `browsers-ready`, `browsers-scanning`, `browsers-running`, `browsers-perm`, `browsers-cleaned`, `browsers-empty`, `browsers-worst`, `browsers-idle`, `browsers-first-scan`, `browsers-first-scan-eight`, `browsers-none`, `browsers-failed`, `browsers-failed-worst`, `browsers-idle-eight`, `browsers-idle-one`, `browsers-idle-zero`, `browsers-tabs`, `browsers-tabs-ask`, `browsers-tabs-denied`, `browsers-tabs-firefox`, `browsers-tabs-timeout`, `browsers-tabs-worst` | LIVE | ProcessesView → LookBrowsersPage | – |

## PermissionWarningsSnapshot.swift (14)

| Scenes | Class | Draws | Live replacement / note |
| --- | --- | --- | --- |
| `permission-warnings-smart`, `permission-warnings-smart-six`, `permission-warnings-smart-unverified`, `permission-warnings-smart-observed`, `permission-warnings-large`, `permission-warnings-large-folder`, `permission-warnings-storage`, `permission-warnings-storage-full`, `permission-warnings-trash`, `permission-warnings-trash-refused`, `permission-warnings-welcome`, `permission-warnings-first-smart`, `permission-warnings-first-large`, `permission-warnings-first-storage` | LIVE | ProcessesView → Smart Clean / Large Files / Storage; PermissionWelcomeStep | – |
