# Scene groups by screen, sourced by scripts/test-native.sh (every group, in --packaged-only) and scripts/snapshot-native.sh
# (a lowercase group name such as `board` renders that group). Each name is a `--snapshot` scene: the `SnapshotScene` raw value in
# macos/Sources/Tiny/Snapshot.swift, plus `-light` (light appearance), `-glass` (Liquid Glass), `-1024` (the smallest window) or `-min`.
# Scenes are named by the screen they show, never by a redesign; the scene check (`--check-scenes`) fails on one the app cannot reach.
# Search on the board's field.
SEARCH_SCENES=(search-panel search-panel-app search-panel-actions search-panel-uninstall search-panel-none search-panel-many search-panel-goal search-panel-goal-short)
# Settings.
SETTINGS_SCENES=(permissions-fda permissions-fda-observed permissions-fda-reopen permissions-finder permissions-settings
  settings-clean-trash settings-clean-busy settings-clean-schedule settings-clean-schedule-denied settings-clean-low-space settings-updates-ready settings-updates-checking settings-kept-empty settings-general-keypad
  settings-menu-bar-numbers settings-menu-bar-warn settings-menu-bar-wide settings-alerts settings-alerts-denied settings-alerts-allowed settings-permissions-notifications settings-alerts-widest
  settings-general settings-general-min settings-general-glass settings-menu-bar settings-monitor settings-search
  settings-agents settings-clean settings-permissions settings-updates settings-about settings-kept
  settings-general-login-off settings-general-shortcut settings-general-shortcut-set settings-general-recording
  settings-general-approval settings-kept-unavailable settings-permissions-observed settings-permissions-busy
  settings-general-min-glass settings-menu-bar-glass settings-monitor-glass settings-alerts-glass
  settings-agents-glass settings-clean-glass settings-permissions-glass settings-updates-glass settings-about-glass
  settings-kept-glass settings-general-login-off-glass settings-general-shortcut-glass settings-general-shortcut-set-glass
  settings-general-recording-glass settings-general-approval-glass settings-alerts-denied-glass settings-alerts-allowed-glass
  settings-alerts-widest-glass settings-kept-unavailable-glass settings-permissions-observed-glass
  settings-permissions-notifications-glass settings-permissions-busy-glass)
# Menu bar popover and status item.
POPOVER_SCENES=(menu-bar-close-notice menu-bar-close-notice-light menu-bar-toasts menu-bar-item-logo menu-bar-item-numbers
  menu-bar-item-logo-light menu-bar-item-numbers-light popover-calm popover-warning popover-short popover-first-open
  popover-search-typing popover-search-one popover-search-none popover-search-worst popover-search-waiting
  popover-search-refused popover-search-unmeasured popover-search-left popover-search-short)
# Shared blocks and specimens.
BLOCKS_SCENES=(blocks-logos blocks-logos-light blocks-toast blocks-notice blocks-surfaces blocks-notice-glass
  blocks-surfaces-glass blocks-broom blocks-board-tiles blocks-confirm-dialogs)
# The widget board, its Agents sheet and an agent session's popover.
BOARD_SCENES=(agents-sheet agents-sheet-empty agents-sheet-off agents-sheet-waiting agents-sheet-offer agents-sheet-limit agents-sheet-unavailable agents-sheet-worst
  agents-sheet-session-popover board-session-popover-worst
  board board-first-scan board-scanning board-cleaning board-last-scan board-running board-ready board-freed board-trash-empty board-trash-access board-flight board-worst board-cpu board-memory board-memory-worst board-disk board-disk-never
  board-disk-group board-disk-system board-disk-applications board-disk-macos board-disk-changed board-disk-changed-first board-disk-folder board-disk-not-measured board-disk-worst board-disk-measuring board-disk-failed board-review board-review-kept board-review-worst
  board-review-never board-review-nothing board-review-unread board-review-unread-open board-review-held-caches board-review-held-quitting
  board-review-held-only board-review-goal board-review-open-apps board-review-open-apps-added board-review-open-apps-many board-review-open-apps-all board-review-locked board-review-found-more board-review-found-more-open board-review-app-caches board-review-no-containers board-review-offline-apps board-result-unread board-result-low-space board-result-low-space-on board-result-low-space-off board-empty-trash board-empty-trash-unread
  board-clean-tick board-clean-ticked board-clean-ticked-apps
  board-review-items board-review-items-worst board-review-items-models board-review-build-output board-review-build-output-open board-review-build-output-clean
  board-ready-glass board-review-glass board-cpu-glass board-edit-glass agents-sheet-glass
  board-result board-result-clean board-result-trash board-result-older board-result-put-back board-put-back board-put-back-after board-put-back-many board-put-back-past board-review-past-cleans board-result-worst board-review-after-clean
  board-scan-failed board-reason-worst board-review-held board-review-scanning board-review-rescanning board-review-cleaning board-disk-held board-edit board-edit-reset
  board-apps board-apps-worst board-monitor board-monitor-worst
  board-cpu-moment board-memory-growth board-battery-unplugged
  board-ports board-ports-worst board-battery board-battery-waiting board-network board-heat board-claude-wait board-whats-new board-whats-new-panel
  board-review-from-disk board-review-ask board-review-folder board-disk-after-clean board-result-stayed-open
  board-everything board-everything-scanning board-everything-stopped board-everything-ask
  board-large-files board-large-files-moved board-large-files-never board-large-files-scanning board-large-files-rescanning board-large-files-none board-large-files-failed
  board-large-files-more board-large-files-from-disk board-large-files-emptied board-large-files-left-out
  board-duplicates board-duplicates-moved board-duplicates-skipped board-duplicates-family board-duplicates-more
  board-duplicates-never board-duplicates-scanning board-duplicates-none board-duplicates-blocked board-duplicates-failed
  board-waiting board-waiting-next board-waiting-footer board-waiting-stop board-waiting-tiles
  board-projects board-projects-confirm board-projects-confirm-for-good board-projects-cleaned board-projects-freed board-projects-sleeping board-projects-worktree
  board-projects-worktrees-off board-projects-never board-projects-kept board-projects-kept-scanning board-projects-scanning board-projects-empty board-projects-failed board-projects-more
  board-projects-move board-projects-moved board-projects-empty-trash board-clean-history board-interrupted board-projects-reasons
  board-docker board-docker-removing board-docker-done board-docker-not-running board-docker-first board-docker-empty board-docker-failed
  board-docker-more
  board-login-items board-login-items-undo board-login-items-pending board-login-items-locked board-login-items-reading
  board-login-items-empty board-login-items-failed board-login-items-worst
  board-browsers board-browsers-held board-browsers-cleaned board-browsers-perm board-browsers-locked board-browsers-first board-browsers-scanning
  board-browsers-empty board-browsers-none board-browsers-failed board-browsers-worst board-browsers-extensions board-browsers-tabs
  board-browsers-tabs-ask
  board-applications board-applications-blocked board-applications-many board-applications-calculating board-applications-first
  board-applications-empty board-applications-failed board-applications-waiting board-applications-no-match board-applications-no-homebrew
  board-applications-quit-refused board-applications-updating board-applications-updates board-applications-uninstall
  board-applications-uninstall-running board-applications-uninstall-named board-applications-uninstalled board-applications-report board-applications-leftovers
  board-processes board-processes-memory board-processes-detail board-processes-detail-memory board-processes-session board-processes-fold
  board-processes-refused board-processes-ended board-processes-first board-processes-unavailable board-processes-nomatch board-processes-worst)
# The onboarding cards; the last card's three buttons also at the smallest window.
ONBOARDING_SCENES=(onboarding-welcome onboarding-scan onboarding-clean onboarding-share onboarding-access onboarding-access-reopen
  onboarding-access-reopen-1024 onboarding-access-note onboarding-welcome-glass
  first-clean-welcome first-clean-scanning first-clean-found first-clean-found-many first-clean-nothing first-clean-access
  first-clean-access-1024 first-clean-cleaning first-clean-done)
SCENE_GROUPS=(search settings popover blocks board onboarding)
ALL_SCENES=("${SEARCH_SCENES[@]}" "${SETTINGS_SCENES[@]}" "${POPOVER_SCENES[@]}" "${BLOCKS_SCENES[@]}"
  "${BOARD_SCENES[@]}" "${ONBOARDING_SCENES[@]}")
