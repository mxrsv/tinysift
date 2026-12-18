# Scene groups by screen, sourced by scripts/test-native.sh (every group, in --packaged-only) and scripts/snapshot-native.sh
# (a lowercase group name such as `smart-clean` renders that group). Each name is a `--snapshot` scene: the `SnapshotScene` raw value in
# macos/Sources/Tiny/Snapshot.swift, plus `-light` (light appearance), `-glass` (Liquid Glass), `-1024` (the smallest window) or `-min`.
# Scenes are named by the screen they show, never by a redesign; the scene check (`--check-scenes`) fails on one the app cannot reach.
# Overview.
OVERVIEW_SCENES=(overview-live overview overview-hot overview-busy welcome welcome-glass overview-glass overview-empty overview-worst
  overview-partial overview-hot-glass overview-empty-glass overview-worst-glass overview-partial-glass overview-worst-1024
  overview-worst-1024-glass overview-dashboard overview-dashboard-never overview-dashboard-scanning overview-dashboard-worst
  overview-dashboard-one-column overview-dashboard-bare overview-dashboard-last-scan
  overview-dashboard-relaunch)
# CPU.
CPU_SCENES=(cpu-live cpu cpu-busy cpu-glass cpu-empty cpu-hot cpu-worst cpu-error cpu-partial cpu-empty-glass cpu-hot-glass
  cpu-worst-glass cpu-error-glass cpu-partial-glass cpu-filter cpu-no-match cpu-crowded cpu-filter-glass cpu-no-match-glass
  cpu-crowded-glass cpu-worst-1024 cpu-worst-1024-glass)
# Memory.
MEMORY_SCENES=(memory-live memory memory-busy memory-glass memory-empty memory-hot memory-worst memory-error memory-partial
  memory-empty-glass memory-hot-glass memory-worst-glass memory-error-glass memory-partial-glass memory-filter memory-no-match
  memory-crowded memory-filter-glass memory-no-match-glass memory-crowded-glass memory-worst-1024 memory-worst-1024-glass)
# Agents and its Worktrees.
AGENTS_SCENES=(agents-live agents agents-one agents-calm agents-panel-repo agents-none agents-limits-off
  agents-waiting agents-light agents-one-light agents-calm-light agents-panel-repo-light agents-none-light
  agents-limits-off-light agents-waiting-light agents-worktrees agents-worktrees-measuring agents-worktrees-none agents-worktrees-no-git
  agents-worktrees-confirm agents-worktrees-moving agents-worktrees-partial agents-glass agents-tools-off agents-worst agents-partial
  agents-ended-toast agents-worktrees-failed agents-one-glass agents-calm-glass agents-panel-repo-glass
  agents-none-glass agents-limits-off-glass agents-waiting-glass agents-tools-off-glass agents-worst-glass agents-worktrees-glass
  agents-worktrees-none-glass agents-partial-glass agents-ended-toast-glass agents-worktrees-failed-glass agents-worst-1024
  agents-worst-1024-glass agents-collapsed agents-no-limits)
# Storage and its Applications.
STORAGE_SCENES=(storage storage-1024 storage-idle storage-scanning storage-opening storage-cancelled storage-failed
  storage-unavailable storage-partial storage-other storage-file storage-full storage-disk storage-disk-never storage-disk-saved
  storage-disk-measuring storage-disk-back storage-disk-worst storage-level-applications storage-level-applications-min
  storage-level-group storage-level-gap storage-level-folder storage-apps storage-apps-calc storage-apps-pick storage-apps-update
  storage-apps-waiting storage-apps-measuring storage-apps-refuse storage-apps-nobrew storage-apps-long storage-glass
  storage-apps-uninstall-done storage-apps-uninstall-done-glass storage-empty storage-worst storage-search storage-search-worst
  storage-1024-glass storage-idle-glass storage-scanning-glass storage-opening-glass storage-cancelled-glass
  storage-failed-glass storage-unavailable-glass storage-partial-glass storage-other-glass storage-file-glass storage-full-glass
  storage-empty-glass storage-worst-glass storage-search-glass storage-search-worst-glass storage-worst-1024 storage-worst-1024-glass)
# Large Files.
LARGE_FILES_SCENES=(large-files large-files-idle large-files-scanning large-files-picked large-files-panel large-files-moved
  large-files-none large-files-unreadable large-files-moving large-files-move-stopped large-files-glass large-files-scanning-folder
  large-files-failed large-files-filtered large-files-filter-empty large-files-elsewhere large-files-worst
  large-files-stopped large-files-busy large-files-panel-narrow large-files-none-folder large-files-none-moved large-files-idle-stale
  large-files-modal large-files-modal-1024 large-files-modal-worst large-files-row-picked large-files-idle-glass
  large-files-scanning-glass large-files-scanning-folder-glass large-files-picked-glass large-files-panel-glass large-files-moved-glass
  large-files-none-glass large-files-unreadable-glass large-files-failed-glass large-files-filtered-glass large-files-filter-empty-glass
  large-files-elsewhere-glass large-files-worst-glass large-files-stopped-glass large-files-busy-glass
  large-files-panel-narrow-glass large-files-none-folder-glass large-files-none-moved-glass large-files-idle-stale-glass
  large-files-moving-glass large-files-move-stopped-glass large-files-modal-glass large-files-modal-1024-glass
  large-files-modal-worst-glass large-files-row-picked-glass large-files-worst-1024 large-files-picked-1024
  large-files-unreadable-worst-1024 large-files-failed-worst-1024 large-files-scanning-folder-1024 large-files-worst-1024-glass
  large-files-picked-1024-glass large-files-unreadable-worst-1024-glass large-files-failed-worst-1024-glass
  large-files-scanning-folder-1024-glass)
# Smart Clean.
SMART_CLEAN_SCENES=(smart-clean-results-1024 smart-clean-results-floor smart-clean-review smart-clean-review-in-use smart-clean-cleaning
  smart-clean-done smart-clean-results smart-clean-results-glass smart-clean-results-floor-glass smart-clean-idle smart-clean-waiting
  smart-clean-failed smart-clean-scanning smart-clean-ticked-1 smart-clean-ticked-5 smart-clean-ticked-7 smart-clean-empty
  smart-clean-worst smart-clean-done-stopped smart-clean-done-trash smart-clean-done-1024 smart-clean-scanning-worst
  smart-clean-results-finder smart-clean-cleaning-worst smart-clean-done-empty smart-clean-done-worst smart-clean-done-failed
  smart-clean-review-1024 smart-clean-review-trash smart-clean-review-keep smart-clean-results-held smart-clean-results-held-1024
  smart-clean-results-held-tool smart-clean-results-refused smart-clean-results-huge smart-clean-review-transcripts
  smart-clean-review-toolchains smart-clean-review-output smart-clean-review-agents smart-clean-results-few smart-clean-results-few-1024)
# Browsers.
BROWSERS_SCENES=(browsers-ready browsers-scanning browsers-running browsers-perm browsers-cleaned browsers-empty browsers-worst
  browsers-idle browsers-tabs browsers-tabs-ask browsers-tabs-denied browsers-tabs-firefox browsers-tabs-timeout browsers-tabs-worst browsers-panel
  browsers-panel-running browsers-panel-worst browsers-idle-eight browsers-idle-one browsers-idle-zero browsers-first-scan browsers-first-scan-eight browsers-none browsers-failed
  browsers-failed-worst browsers-ready-glass browsers-scanning-glass browsers-running-glass browsers-perm-glass browsers-cleaned-glass
  browsers-empty-glass browsers-worst-glass browsers-idle-glass browsers-tabs-glass browsers-tabs-ask-glass browsers-tabs-denied-glass
  browsers-tabs-firefox-glass browsers-tabs-timeout-glass browsers-tabs-worst-glass browsers-panel-glass browsers-panel-worst-glass browsers-idle-eight-glass browsers-idle-one-glass
  browsers-idle-zero-glass browsers-first-scan-glass browsers-first-scan-eight-glass browsers-none-glass browsers-failed-glass
  browsers-failed-worst-glass browsers-worst-1024 browsers-panel-worst-1024 browsers-idle-eight-1024 browsers-first-scan-eight-1024 browsers-failed-worst-1024)
# Login Items (development builds only, LoginItemsSwitch).
LOGIN_ITEMS_SCENES=(login-items login-items-pending login-items-undo login-items-empty login-items-worst login-items-reading
  login-items-1024 login-items-pending-1024 login-items-undo-1024 login-items-empty-1024 login-items-worst-1024)
# Duplicates (development builds only, DuplicatesSwitch).
DUPLICATES_SCENES=(duplicates duplicates-none duplicates-modal duplicates-family duplicates-confirm duplicates-moving duplicates-done
  duplicates-idle duplicates-scanning duplicates-empty duplicates-empty-blocked duplicates-worst-1024 duplicates-worst-modal-1024
  duplicates-1024)
# Projects (every build, ProjectsPageSwitch).
PROJECTS_SCENES=(projects projects-part projects-worktrees projects-confirm projects-modal projects-worktree-modal projects-sleeping
  projects-idle projects-scanning projects-empty projects-worst-1024)
DOCKER_SCENES=(docker docker-many docker-idle docker-down docker-cleaning docker-done)
# A folder in Storage, Smart Clean and Large Files.
FOLDER_SCENES=(folder-storage folder-storage-outside folder-storage-opaque folder-storage-worst folder-storage-guarded
  folder-smart-clean-scanning folder-smart-clean-results folder-smart-clean-review folder-smart-clean-confirm folder-smart-clean-done
  folder-smart-clean-done-home folder-smart-clean-empty folder-smart-clean-results-worst folder-smart-clean-done-worst folder-large-files
  folder-large-files-worst)
# The window search.
SEARCH_SCENES=(search-results search-actions search-confirm search-none search-results-light search-actions-light search-confirm-light
  search-none-light)
# Process detail panel.
PROCESS_DETAIL_SCENES=(process-detail-chrome process-detail-chrome-open process-detail-code-cpu process-detail-safari process-detail-ended
  process-detail-protected process-detail-fold process-detail-session process-detail-drag process-detail-drag-refused
  process-detail-cpu-worst)
# Scan automatically card.
SCAN_AUTO_CARD_SCENES=(scan-auto-card-weekly scan-auto-card-off scan-auto-card-monthly scan-auto-card-missed scan-auto-card-power
  scan-auto-card-failed scan-auto-card-running scan-auto-card-notifications-off scan-auto-card-desktop scan-auto-card-narrow)
# Settings.
SETTINGS_SCENES=(settings-alerts settings-alerts-denied settings-alerts-allowed settings-permissions-notifications settings-alerts-widest
  settings-general settings-general-glass settings-panes settings-panes-min settings-menu-bar settings-monitor settings-agents
  settings-clean settings-permissions settings-updates settings-about settings-kept settings-general-login-off settings-general-shortcut
  settings-general-shortcut-set settings-general-recording settings-general-approval settings-kept-unavailable
  settings-permissions-observed settings-permissions-busy settings-panes-glass settings-panes-min-glass settings-menu-bar-glass
  settings-monitor-glass settings-alerts-glass settings-agents-glass settings-clean-glass settings-permissions-glass
  settings-updates-glass settings-about-glass settings-kept-glass settings-general-login-off-glass settings-general-shortcut-glass
  settings-general-shortcut-set-glass settings-general-recording-glass settings-general-approval-glass settings-alerts-denied-glass
  settings-alerts-allowed-glass settings-alerts-widest-glass settings-kept-unavailable-glass settings-permissions-observed-glass
  settings-permissions-notifications-glass settings-permissions-busy-glass)
# Menu bar popover and status item.
POPOVER_SCENES=(menu-bar-close-notice menu-bar-close-notice-light menu-bar-toasts menu-bar-item-logo menu-bar-item-numbers menu-bar-item-logo-light
  menu-bar-item-numbers-light popover-calm popover-warning popover-short popover-first-open
  popover-search-typing popover-search-one popover-search-none popover-search-worst
  popover-search-waiting popover-search-refused popover-search-unmeasured popover-search-left popover-search-short)
# Shared blocks and specimens.
BLOCKS_SCENES=(blocks-logos blocks-sidebar blocks-logos-light blocks-sidebar-light blocks-gallery blocks-gallery-waiting blocks-table
  blocks-toast blocks-toolbar blocks-notice blocks-surfaces blocks-sidebar-hidden blocks-toolbar-glass
  blocks-notice-glass blocks-surfaces-glass blocks-sidebar-hidden-glass blocks-broom blocks-process-count blocks-process-count-glass
  blocks-sidebar-smart-clean blocks-lanes blocks-lanes-worst blocks-bar blocks-bar-worst blocks-hub blocks-hub-worst blocks-large-files
  blocks-large-files-worst blocks-avatar blocks-quit-line blocks-board-tiles)
# The widget board (development builds only, WidgetBoardSwitch).
BOARD_SCENES=(board board-first-scan board-first-scan-ask board-scanning board-cleaning board-worst board-cpu board-memory board-memory-worst board-disk board-disk-never
  board-disk-group board-disk-not-measured board-disk-worst board-disk-measuring board-disk-failed board-review board-review-kept board-review-worst
  board-review-never board-review-nothing board-empty-trash
  board-review-items board-review-items-worst board-review-items-models
  board-result board-result-clean board-result-trash board-result-worst board-review-after-clean
  board-scan-failed board-reason-worst board-review-held board-review-scanning board-disk-held board-edit board-edit-reset
  board-review-from-disk board-disk-after-clean board-result-stayed-open
  board-large-files board-large-files-moved board-large-files-never board-large-files-scanning board-large-files-none board-large-files-failed
  board-large-files-more board-large-files-from-disk
  board-duplicates board-duplicates-moved board-duplicates-skipped board-duplicates-family board-duplicates-more
  board-duplicates-never board-duplicates-scanning board-duplicates-none board-duplicates-blocked board-duplicates-failed
  board-projects board-projects-confirm board-projects-confirm-for-good board-projects-cleaned board-projects-freed board-projects-sleeping board-projects-worktree
  board-projects-worktrees-off board-projects-never board-projects-scanning board-projects-empty board-projects-failed board-projects-more
  board-docker board-docker-removing board-docker-done board-docker-not-running board-docker-first board-docker-empty board-docker-failed
  board-docker-more
  board-browsers board-browsers-held board-browsers-cleaned board-browsers-perm board-browsers-first board-browsers-scanning
  board-browsers-empty board-browsers-none board-browsers-failed board-browsers-worst board-browsers-extensions board-browsers-tabs
  board-browsers-tabs-ask
  board-applications board-applications-blocked board-applications-many board-applications-calculating board-applications-first
  board-applications-empty board-applications-failed board-applications-waiting board-applications-no-match board-applications-no-homebrew
  board-applications-quit-refused board-applications-updating board-applications-updates board-applications-uninstall
  board-applications-uninstall-running board-applications-uninstalled board-applications-report
  board-processes board-processes-memory board-processes-detail board-processes-detail-memory board-processes-session board-processes-fold
  board-processes-refused board-processes-ended board-processes-first board-processes-unavailable board-processes-nomatch board-processes-worst)
SCENE_GROUPS=(overview cpu memory agents storage large-files smart-clean browsers login-items duplicates projects docker folder search process-detail scan-auto-card settings popover blocks board)
ALL_SCENES=("${OVERVIEW_SCENES[@]}" "${CPU_SCENES[@]}" "${MEMORY_SCENES[@]}" "${AGENTS_SCENES[@]}" "${STORAGE_SCENES[@]}"
  "${LARGE_FILES_SCENES[@]}" "${SMART_CLEAN_SCENES[@]}" "${BROWSERS_SCENES[@]}" "${LOGIN_ITEMS_SCENES[@]}" "${DUPLICATES_SCENES[@]}" "${PROJECTS_SCENES[@]}" "${DOCKER_SCENES[@]}" "${FOLDER_SCENES[@]}" "${SEARCH_SCENES[@]}"
  "${PROCESS_DETAIL_SCENES[@]}" "${SCAN_AUTO_CARD_SCENES[@]}" "${SETTINGS_SCENES[@]}" "${POPOVER_SCENES[@]}" "${BLOCKS_SCENES[@]}" "${BOARD_SCENES[@]}")
