#!/bin/bash
# Rebuild the dev app, then render scenes to PNGs: scripts/snapshot-native.sh [scene ...]
# Scenes are the --snapshot names (default: overview). Output goes to TINY_SNAPSHOT_DIR.
# `resources` stands for the Network screen, `battery` for the Battery screen's states, dark and light.
# `new-look` stands for the new look's scenes, dark only.
# `smart-clean-refresh` stands for Smart Clean's page in every state at 1024 × 640, 1180 × 760 and 1440 × 850, dark only.
# `stats-pages` stands for the stats pages by role's blocks and regions, dark and light.
# `stats-blocks` stands for every shared block of the menu bar release, dark and light; `menu-bar-popover` for the popover's pages; `menu-bar-item` for the status item's picture in each style; `agents-screen` for the Agents screen's states.
# A `-glass` suffix on a scene renders it in Liquid Glass (`overview-glass`); offscreen it shows the shapes and tints, not the glass.
# TINY_SNAPSHOT_LOCALE=en_US formats numbers and dates in that locale instead of this Mac's own (the landing scenes).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${TINY_SNAPSHOT_DIR:-/tmp/tiny-snapshots}"
LOCALE_FLAGS=()
[ -z "${TINY_SNAPSHOT_LOCALE:-}" ] || LOCALE_FLAGS=(-AppleLocale "$TINY_SNAPSHOT_LOCALE")
[ "$#" -gt 0 ] || set -- overview
if [ "$1" = stats-blocks ]; then
  source "$ROOT/scripts/stats-block-scenes.sh"
  set -- "${STATS_BLOCK_SCENES[@]}" "${STATS_BLOCK_SCENES[@]/%/-light}"
fi
if [ "$1" = agents-screen ]; then
  source "$ROOT/scripts/stats-block-scenes.sh"
  set -- "${AGENTS_SCREEN_SCENES[@]}" "${AGENTS_SCREEN_SCENES[@]/%/-light}"
fi
if [ "$1" = menu-bar-popover ]; then
  source "$ROOT/scripts/stats-block-scenes.sh"
  set -- "${MENU_BAR_POPOVER_SCENES[@]}" "${MENU_BAR_POPOVER_SCENES[@]/%/-light}"
fi
if [ "$1" = menu-bar-item ]; then
  source "$ROOT/scripts/stats-block-scenes.sh"
  set -- "${MENU_BAR_ITEM_SCENES[@]}" "${MENU_BAR_ITEM_SCENES[@]/%/-light}"
fi
if [ "$1" = stats-pages ]; then
  source "$ROOT/scripts/stats-block-scenes.sh"
  set -- "${STATS_PAGES_SCENES[@]}" "${STATS_PAGES_SCENES[@]/%/-light}"
fi
if [ "$1" = resources ]; then
  source "$ROOT/scripts/stats-block-scenes.sh"
  set -- "${RESOURCE_SCENES[@]}" "${RESOURCE_SCENES[@]/%/-light}"
fi
if [ "$1" = new-look ]; then
  source "$ROOT/scripts/stats-block-scenes.sh"
  set -- "${NEW_LOOK_SCENES[@]}"
fi
if [ "$1" = smart-clean-refresh ]; then
  SMART_CLEAN_REFRESH=()
  for STATE in idle scanning results review review-selected cleaning done done-stopped done-trash; do
    SMART_CLEAN_REFRESH+=("smart-clean-refresh-$STATE-1024" "smart-clean-refresh-$STATE" "smart-clean-refresh-$STATE-1440")
  done
  set -- "${SMART_CLEAN_REFRESH[@]}" smart-clean-refresh-review-narrow smart-clean-refresh-review-in-use smart-clean-refresh-review-models smart-clean-refresh-scanning-reduce-motion \
    smart-clean-refresh-results-reduce-motion
fi
if [ "$1" = battery ]; then
  source "$ROOT/scripts/stats-block-scenes.sh"
  set -- "${BATTERY_SCENES[@]}" "${BATTERY_SCENES[@]/%/-light}"
fi
"$ROOT/scripts/build-native-app.sh" >/dev/null
mkdir -p "$OUT"
for SCENE in "$@"; do
  "$ROOT/macos/.build/TinySift Dev.app/Contents/MacOS/Tiny" --snapshot "$OUT/$SCENE.png" "$SCENE" ${LOCALE_FLAGS[@]+"${LOCALE_FLAGS[@]}"} >/dev/null
  printf '%s\n' "$OUT/$SCENE.png"
done
