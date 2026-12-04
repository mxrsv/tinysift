# The menu bar release's shared blocks, as --snapshot scene names. Each also renders with -light.
STATS_BLOCK_SCENES=(stats-session-bar stats-core-grid stats-ram-bar stats-rail stats-limit-tile stats-table stats-table-agents stats-table-states stats-controls)
# The popover's pages, on sample data. Each also renders with -light.
MENU_BAR_POPOVER_SCENES=(menu-bar-agents menu-bar-none menu-bar-cpu menu-bar-ram menu-bar-network menu-bar-disk menu-bar-cpu-low menu-bar-disk-low menu-bar-waiting menu-bar-close-notice menu-bar-agents-low menu-bar-agents-off menu-bar-battery menu-bar-battery-low menu-bar-battery-charging menu-bar-battery-plugged menu-bar-battery-first menu-bar-battery-quiet menu-bar-battery-waiting menu-bar-battery-unreadable menu-bar-battery-no-list menu-bar-battery-disk-low menu-bar-no-battery)
# The Agents screen, on sample data. Each also renders with -light.
AGENTS_SCREEN_SCENES=(agents-limits agents-sessions agents-ended agents-ended-limits agents-none agents-waiting agents-limit-states agents-no-limits)
# The Network screen, on sample data. Each also renders with -light.
RESOURCE_SCENES=(resource-network resource-network-waiting)
# The Battery screen, on sample data. Each also renders with -light.
BATTERY_SCENES=(battery-on battery-low battery-charging battery-plugged battery-collecting battery-quiet battery-unavailable battery-hidden battery-unreadable battery-gap)
# The whole window with the switch's screens in their slots, on this Mac's own readings.
WINDOW_SLOT_SCENES=(window-agents window-cpu window-ram window-battery window-overview window-network)
# Smart Clean's page: results at the 1024 pt window, Review, Cleaning and Done. Dark only.
SMART_CLEAN_SCENES=(smart-clean-refresh-results-1024 smart-clean-refresh-results-floor smart-clean-refresh-review smart-clean-refresh-review-in-use smart-clean-refresh-cleaning smart-clean-refresh-done)
# The stats pages by role's shared blocks and regions. Each also renders with -light.
STATS_PAGES_SCENES=(stats-pages-verdict stats-pages-verdict-calm stats-pages-logos stats-pages-cards stats-pages-popover-cpu stats-pages-popover-ram stats-pages-sidebar stats-pages-agents-default stats-pages-agents-one stats-pages-agents-calm stats-pages-agents-panel-session stats-pages-agents-panel-repo stats-pages-agents-none stats-pages-agents-limits-off stats-pages-agents-waiting stats-pages-search-results stats-pages-search-actions stats-pages-search-confirm stats-pages-search-none)
# The new look's shared blocks and pages. Dark only: no -light variant.
NEW_LOOK_SCENES=(new-look-blocks new-look-blocks-waiting new-look-table new-look-toast new-look-overview new-look-overview-hot new-look-memory new-look-cpu new-look-cleanup new-look-overview-real new-look-memory-real new-look-cpu-real new-look-apps new-look-apps-free new-look-apps-names new-look-apps-updates new-look-apps-updating new-look-apps-loading new-look-apps-failed new-look-apps-empty new-look-apps-no-brew)
# Storage in the new look (NewLookStorageSnapshot.swift): the page at three sizes and each state.
NEW_LOOK_SCENES+=(new-look-storage new-look-storage-1024 new-look-storage-1440 new-look-storage-idle new-look-storage-scanning new-look-storage-opening new-look-storage-cancelled new-look-storage-failed new-look-storage-unavailable new-look-storage-partial new-look-storage-other new-look-storage-file new-look-storage-full)
# Storage breakdown and its Applications and folder levels, including the first run, saved figures, Back and a scrolling table.
NEW_LOOK_SCENES+=(storage-disk storage-disk-never storage-disk-saved storage-disk-measuring storage-disk-back storage-disk-worst
  storage-level-applications storage-level-applications-min storage-level-group storage-level-gap storage-level-folder
  apps-table apps-table-calc apps-table-pick apps-table-update apps-table-waiting apps-table-measuring apps-table-refuse
  apps-table-nobrew apps-table-long)
# Large Files in the new look (NewLookLargeFilesSnapshot.swift): the list, picked, the details panel, after a move, and each stage.
NEW_LOOK_SCENES+=(new-look-large-files new-look-large-files-idle new-look-large-files-scanning new-look-large-files-picked new-look-large-files-panel new-look-large-files-moved new-look-large-files-none new-look-large-files-unreadable new-look-large-files-moving new-look-large-files-move-stopped)
# The first-run look picker (WelcomeLookSnapshot.swift): Default picked, and Liquid Glass picked (`-glass`).
NEW_LOOK_SCENES+=(welcome welcome-glass)
# Settings › Alerts with a fake notifier: macOS not asked, notifications turned off, allowed;
# and the Permissions page with its Notifications row. Dark, as the app draws Settings.
ALERTS_SCENES=(settings-alerts settings-alerts-denied settings-alerts-allowed settings-permissions-notifications settings-alerts-widest)
# The shared Quit control (AppQuitControlSnapshot.swift): its faces and its states on one specimen. Dark.
APP_QUIT_SCENES=(app-quit-control)
# The detail panel in four clusters, in the new look's tokens: dark only.
NEW_LOOK_SCENES+=(process-detail-chrome process-detail-chrome-open process-detail-code-cpu process-detail-safari process-detail-ended process-detail-protected process-detail-fold process-detail-session process-detail-drag process-detail-drag-refused process-detail-cpu-worst)
# Agent worktrees beside Sessions: the list, measuring, none and no git; the Move to Trash confirmation,
# moving, and a partial failure. Dark only, as the window draws it.
AGENT_WORKTREES_SCENES=(agent-worktrees agent-worktrees-measuring agent-worktrees-none agent-worktrees-no-git agent-worktrees-confirm
  agent-worktrees-moving agent-worktrees-partial)
# The redrawn popover's six pages in the frame's content box, with a long list scrolled, RAM's hover from
# the ring and from a name, first open, no sessions, limits off and Turn on notifications. Dark only.
NEW_LOOK_SCENES+=(popover-page-cpu popover-page-ram popover-page-agents popover-page-network popover-page-disk popover-page-battery
  popover-page-cpu-scrolled popover-page-ram-hover popover-page-ram-hover-name popover-page-first-open popover-page-disk-first-open
  popover-page-agents-none popover-page-agents-off popover-page-agents-notify popover-page-battery-first)
# The new menu bar popover's frame: each tab with its dot, the Clean rail with and without news,
# the footer with and without N alerts, a short screen and no battery. Dark only, as the new look draws it.
POPOVER_FRAME_SCENES=(popover-frame-cpu popover-frame-ram popover-frame-agents popover-frame-network popover-frame-disk popover-frame-battery
  popover-frame-calm popover-frame-short popover-frame-no-battery)
# Picking a row and acting on it: CPU, RAM and Battery with the top row picked, a refused app (no Quit), a long name, the
# window's confirmation over the popover and the result line after a Quit. Dark only.
POPOVER_FRAME_SCENES+=(popover-act-cpu popover-act-ram popover-act-battery popover-act-refused popover-act-worst-name popover-act-confirm
  popover-act-result)
# Search in the popover: the states with text in the field, an app that cannot quit,
# figures not measured on a Mac whose totals are not known, the picked app gone, and a short screen. Nothing typed is
# `popover-frame-cpu`. Dark only.
POPOVER_FRAME_SCENES+=(popover-search-typing popover-search-one popover-search-none popover-search-worst popover-search-waiting
  popover-search-refused popover-search-unmeasured popover-search-left popover-search-short)
# The status item's picture in each style: contact sheets of every pair and data state. Each also renders with -light.
MENU_BAR_ITEM_SCENES=(menu-bar-item-logo menu-bar-item-numbers)
# Each page of the look, in both materials, Default and Liquid Glass (`-glass`). Dark
# only, as the window draws it. The scenes below render in Default and Liquid Glass unless their note says otherwise.
LOOK_PAGES=(new-look-overview new-look-cpu new-look-memory resource-network stats-pages-agents-default smart-clean-refresh-results smart-clean-refresh-results-floor
  new-look-large-files new-look-apps new-look-storage settings-general)
LOOK_SCENES=("${LOOK_PAGES[@]}" "${LOOK_PAGES[@]/%/-glass}")
# Blocks A
# The shared blocks, part A (LookBlocksSnapshot.swift): the page toolbar, the floating
# notice, cards and controls and the window with its sidebar hidden.
LOOK_BLOCKS_A=(look-blocks-toolbar look-blocks-notice look-blocks-surfaces look-blocks-sidebar-hidden)
LOOK_SCENES+=("${LOOK_BLOCKS_A[@]}" "${LOOK_BLOCKS_A[@]/%/-glass}")
# Blocks B (LookV2BlocksSnapshot.swift): the lane chart, the stepped bar, the ring hub and
# Large Files' chips, summary strip, group band and recognition slot, each on normal and worst-case data. Default only.
LOOK_BLOCKS_B=(look-blocks-lanes look-blocks-lanes-worst look-blocks-bar look-blocks-bar-worst look-blocks-hub
  look-blocks-hub-worst look-blocks-large-files look-blocks-large-files-worst)
# The Browsers page's blocks (LookV2BlocksBrowsersSnapshot.swift): the profile avatar and the quit line.
LOOK_BLOCKS_B+=(look-blocks-avatar look-blocks-quit-line)
LOOK_BLOCKS_B_SCENES=("${LOOK_BLOCKS_B[@]}")
# End of blocks B
# The broom (LookV2BroomSnapshot.swift): the sidebar's symbols with the broom, two sizes, two weights. Default only.
LOOK_SCENES+=(look-broom)
# End of the broom
# Region agents (LookAgents*.swift): the Agents page in every state.
# `stats-pages-agents-default` is already in LOOK_PAGES. Data (one, calm), the panel on a session and on a repo,
# empty (none), waiting for a sample, the limits offer, every tool off, worst-case data, and Agent worktrees.
# Also covers a CPU figure read in part (a trailing `+`), End Idle Sessions' toast, and worktrees that could not be listed.
LOOK_AGENTS=(stats-pages-agents-one stats-pages-agents-calm stats-pages-agents-panel-session stats-pages-agents-panel-repo
  stats-pages-agents-none stats-pages-agents-limits-off stats-pages-agents-waiting stats-pages-agents-tools-off
  stats-pages-agents-worst agent-worktrees agent-worktrees-none
  stats-pages-agents-partial stats-pages-agents-ended-toast agent-worktrees-failed)
LOOK_SCENES+=("${LOOK_AGENTS[@]}" "${LOOK_AGENTS[@]/%/-glass}")
# End of region agents
# Region cpu-memory-network (LookRegionCPUMemoryNetworkSnapshot.swift): CPU, Memory and
# Network with nothing read yet, with the Mac in a state (maxed CPU, pressure warning, heavy traffic)
# and on worst-case data; the data scenes are new-look-cpu, new-look-memory and resource-network.
LOOK_REGION_CPU_MEMORY_NETWORK=(look-region-cpu-empty look-region-cpu-hot look-region-cpu-worst look-region-memory-empty look-region-memory-hot
  look-region-memory-worst look-region-network look-region-network-empty look-region-network-hot look-region-network-worst
  look-region-cpu-error look-region-cpu-partial look-region-memory-error look-region-memory-partial)
LOOK_SCENES+=("${LOOK_REGION_CPU_MEMORY_NETWORK[@]}" "${LOOK_REGION_CPU_MEMORY_NETWORK[@]/%/-glass}")
# The processes table's filter (LookProcessTableSnapshot.swift): a typed query, no match, 3,000 processes, the count at seven digits.
LOOK_PROCESS_TABLE=(look-process-cpu-filter look-process-cpu-no-match look-process-cpu-crowded look-process-memory-filter
  look-process-memory-no-match look-process-memory-crowded look-process-count)
LOOK_SCENES+=("${LOOK_PROCESS_TABLE[@]}" "${LOOK_PROCESS_TABLE[@]/%/-glass}")
# End of region cpu-memory-network
# Region applications: Applications with data, picked, the long names (worst case),
# empty, loading and failed lists, the Updates tab (data, long names, running, none, loading, failed, no Homebrew) and the payoff after an
# uninstall. The update run's end: every app updated (`N apps updated`, Done) and
# one failed (the `N failed` pill and the row's error with Retry).
LOOK_APPS=(new-look-apps-free new-look-apps-quit new-look-apps-names new-look-apps-empty new-look-apps-loading new-look-apps-failed new-look-apps-updates
  new-look-apps-updates-names new-look-apps-updates-empty new-look-apps-updates-loading new-look-apps-updates-failed new-look-apps-updating
  new-look-apps-no-brew apps-report new-look-apps-updates-done new-look-apps-updates-partial new-look-apps-filter new-look-apps-filter-none new-look-apps-filter-follow)
LOOK_SCENES+=("${LOOK_APPS[@]}" "${LOOK_APPS[@]/%/-glass}")
# End of region applications
# Region smartClean (LookSmartCleanSnapshot.swift): Smart Clean's page in each state,
# with one, five and seven categories ticked, nothing found, the worst case and a queued or failed scan. Default only: the page alone has
# no window behind it, so Liquid Glass renders it on white (whole-window glass scenes are the pages' own `-glass`).
# Also covers the longest place name while scanning, results with Finder refused, cleaning
# on worst-case data and on empty folders, and done on nothing freed, on worst-case data and with one line per cause.
LOOK_SMART_CLEAN=(look-smart-clean-idle look-smart-clean-waiting look-smart-clean-failed look-smart-clean-scanning look-smart-clean-results
  look-smart-clean-ticked-1 look-smart-clean-ticked-5 look-smart-clean-ticked-7 look-smart-clean-empty look-smart-clean-worst
  look-smart-clean-review look-smart-clean-cleaning look-smart-clean-done look-smart-clean-done-stopped look-smart-clean-done-trash
  look-smart-clean-done-small look-smart-clean-scanning-worst look-smart-clean-results-finder
  look-smart-clean-cleaning-worst look-smart-clean-done-empty look-smart-clean-done-worst look-smart-clean-done-failed
  look-smart-clean-review-small look-smart-clean-review-trash look-smart-clean-review-keep look-smart-clean-results-held
  look-smart-clean-results-held-small look-smart-clean-results-held-tool look-smart-clean-results-refused look-smart-clean-results-huge look-smart-clean-sidebar
  look-smart-clean-review-transcripts look-smart-clean-review-toolchains look-smart-clean-review-output look-smart-clean-review-ai)
LOOK_SCENES+=("${LOOK_SMART_CLEAN[@]}")
# End of region smartClean
# Scan automatically (ScanAutomaticallySnapshot.swift): the card alone in Smart Clean's
# right column in each schedule state, and on worst-case data at the 1024 pt window's column.
SCAN_AUTO_CARD=(scan-auto-card-weekly scan-auto-card-off scan-auto-card-monthly scan-auto-card-missed scan-auto-card-power
  scan-auto-card-failed scan-auto-card-running scan-auto-card-notifications-off scan-auto-card-desktop scan-auto-card-narrow)
LOOK_SCENES+=("${SCAN_AUTO_CARD[@]}")
# Region overview (LookOverview*.swift): Overview.
# `new-look-overview` is already in LOOK_PAGES. Hot (warning and critical states), nothing read yet,
# worst-case data (names past every column, 100% CPU, critical memory, a full disk, rates past the unit, many ticked categories),
# and part-read (Storage's split with used and free only, Memory refused).
LOOK_OVERVIEW=(new-look-overview-hot new-look-overview-empty new-look-overview-worst new-look-overview-partial)
LOOK_SCENES+=("${LOOK_OVERVIEW[@]}" "${LOOK_OVERVIEW[@]/%/-glass}")
# End of region overview
# Region storage (NewLookStorageSnapshot.swift): Storage Explorer with data (at three window
# sizes), before a scan, scanning, a folder opening, stopped, failed, refused by macOS, a folder with unreadable parts, a root that is not
# Home, a file picked, a nearly full disk, a folder with nothing counted and worst-case data. `new-look-storage` is already in
# LOOK_PAGES.
LOOK_STORAGE=(new-look-storage-1024 new-look-storage-1440 new-look-storage-idle new-look-storage-scanning new-look-storage-opening
  new-look-storage-cancelled new-look-storage-failed new-look-storage-unavailable new-look-storage-partial new-look-storage-other
  new-look-storage-file new-look-storage-full new-look-storage-empty new-look-storage-worst new-look-storage-search new-look-storage-search-worst)
LOOK_SCENES+=("${LOOK_STORAGE[@]}" "${LOOK_STORAGE[@]/%/-glass}")
# End of region storage
# Region settings (LookSettingsPaneBar.swift): every pane under the pane bar.
# `settings-general` is already in LOOK_PAGES. `settings-panes` lists all panes, also at the 720 pt minimum width
# (`-min`: the bar's narrowest case); `settings-kept` has the kept-path dialog over the whole window.
# General's login rows (off, the shortcut, recording, login item waiting for approval), Alerts denied and allowed,
# a kept path unavailable and the observed permissions complete the list.
LOOK_SETTINGS=(settings-panes settings-panes-min settings-menu-bar settings-monitor settings-alerts settings-agents settings-clean
  settings-permissions settings-updates settings-about settings-kept
  settings-general-login-off settings-general-shortcut settings-general-shortcut-set settings-general-recording settings-general-approval
  settings-alerts-denied settings-alerts-allowed settings-alerts-widest settings-kept-unavailable settings-permissions-observed settings-permissions-notifications
  settings-permissions-busy settings-keep-dialog)
LOOK_SCENES+=("${LOOK_SETTINGS[@]}" "${LOOK_SETTINGS[@]/%/-glass}")
# End of region settings
# Region large-files (LookLargeFiles{Board,List}.swift): Large Files in every state:
# idle, scanning, found, picked, the details panel, moved with its notice, none, unreadable, a failed scan,
# a kind filter hiding picks, the empty filter, the 100 MB size filter, group 5's panel and the worst case,
# a scan stopped and a scan refused for another operation; the hub with no list after a folder's scan found nothing,
# after every file moved, and back on Idle under the notice; scanning one folder with a long name.
# `new-look-large-files` itself is in LOOK_PAGES.
LOOK_LARGE_FILES=(new-look-large-files-idle new-look-large-files-scanning new-look-large-files-scanning-folder new-look-large-files-picked new-look-large-files-panel
  new-look-large-files-moved new-look-large-files-none new-look-large-files-unreadable new-look-large-files-failed new-look-large-files-filtered
  new-look-large-files-filter-empty new-look-large-files-small new-look-large-files-elsewhere new-look-large-files-worst
  new-look-large-files-stopped new-look-large-files-busy new-look-large-files-panel-narrow new-look-large-files-none-folder
  new-look-large-files-none-moved new-look-large-files-idle-stale new-look-large-files-moving new-look-large-files-move-stopped
  new-look-large-files-modal new-look-large-files-modal-1024 new-look-large-files-modal-worst new-look-large-files-row-picked)
LOOK_SCENES+=("${LOOK_LARGE_FILES[@]}" "${LOOK_LARGE_FILES[@]/%/-glass}")
# End of region large-files
# The minimum window (`-1024`): each page's worst-case scene with the window at 1024 × 640
# (`WindowLayout`), where a figure truncates, a line wraps or a column shifts first, Default and Liquid Glass; Large Files' hub with its
# longest sentences (an unread list, core's failure message) and scanning a long-named folder. Settings is its own window,
# 720 pt at the narrowest (`settings-panes-min`), and Smart Clean's `look-smart-clean-worst` and `-done-worst` already draw at 1024 × 640.
LOOK_NARROW=(new-look-overview-worst-1024 look-region-cpu-worst-1024 look-region-memory-worst-1024 look-region-network-worst-1024
  stats-pages-agents-worst-1024 new-look-large-files-worst-1024 new-look-large-files-picked-1024
  new-look-large-files-unreadable-worst-1024 new-look-large-files-failed-worst-1024 new-look-large-files-scanning-folder-1024 new-look-apps-names-1024
  new-look-apps-updates-names-1024 new-look-storage-worst-1024)
LOOK_SCENES+=("${LOOK_NARROW[@]}" "${LOOK_NARROW[@]/%/-glass}")
# End of the minimum window
# Region browsers (LookBrowsers*.swift): the Browsers page in every state (ready, scanning, a browser running,
# Full Disk Access refused, cleaned with its notice, nothing left, worst case) and before the first scan;
# the worst case also at the window's minimum. Open tabs card listed, asking, refused, Firefox, a browser that did not answer,
# and the worst case (486 tabs, long titles, the close notice).
# The page with no list is its hub (LookBrowsersHub.swift): before a scan with three, eight,
# one and no browsers on the ring, the first scan reading one of three and of eight, no browsers found, and a failed scan with a short
# and a long message; eight browsers and the long message also at the window's minimum.
LOOK_BROWSERS=(browsers-ready browsers-scanning browsers-running browsers-perm browsers-cleaned browsers-empty browsers-worst browsers-idle
  browsers-tabs browsers-tabs-ask browsers-tabs-denied browsers-tabs-firefox browsers-tabs-timeout browsers-tabs-worst
  browsers-idle-eight browsers-idle-one browsers-idle-zero browsers-first-scan browsers-first-scan-eight browsers-none browsers-failed
  browsers-failed-worst)
LOOK_SCENES+=("${LOOK_BROWSERS[@]}" "${LOOK_BROWSERS[@]/%/-glass}" browsers-worst-1024 browsers-idle-eight-1024
  browsers-first-scan-eight-1024 browsers-failed-worst-1024)
# End of region browsers
# Smart Clean and Large Files on one folder (FolderScopeSnapshot.swift): Storage's `Clean inside
# this folder` in the home, outside it, on a folder macOS kept closed and on the worst tree; Smart Clean on a folder scanning, with results,
# its Review panel, the confirmation, Done from Storage and from `Scan Folder…`, nothing found, and the worst case at 1024 × 640;
# Large Files on a folder and on the worst case's deep path. Default only.
FOLDER_SCOPE=(folder-storage folder-storage-outside folder-storage-opaque folder-storage-worst folder-storage-guarded folder-smart-clean-scanning
  folder-smart-clean-results folder-smart-clean-review folder-smart-clean-confirm folder-smart-clean-done folder-smart-clean-done-home
  folder-smart-clean-empty folder-smart-clean-results-worst folder-smart-clean-done-worst folder-large-files folder-large-files-worst)
LOOK_SCENES+=("${FOLDER_SCOPE[@]}")
# End of folder scope
