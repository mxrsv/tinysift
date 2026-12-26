#!/bin/bash
# Rebuild the dev app, then render scenes to PNGs: scripts/snapshot-native.sh [scene ...]
# Scenes are the --snapshot names (default: overview-live). Output goes to TINY_SNAPSHOT_DIR.
# `@` and a screen group from scripts/scenes.sh (`@overview`, `cpu`, `memory`, `agents`, `storage`, `large-files`, `smart-clean`, `browsers`,
# `folder`, `search`, `process-detail`, `scan-auto-card`, `settings`, `popover`, `blocks`) renders every scene in it; `@all` renders them all.
# A group needs the `@`: `overview` alone is the Overview scene.
# A `-glass` suffix on a scene renders it in Liquid Glass (`overview-glass`); offscreen it shows the shapes and tints, not the glass.
# TINY_SNAPSHOT_LOCALE=en_US formats numbers and dates in that locale instead of this Mac's own (the landing scenes).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${TINY_SNAPSHOT_DIR:-/tmp/tiny-snapshots}"
LOCALE_FLAGS=()
[ -z "${TINY_SNAPSHOT_LOCALE:-}" ] || LOCALE_FLAGS=(-AppleLocale "$TINY_SNAPSHOT_LOCALE")
[ "$#" -gt 0 ] || set -- overview-live
if [ "$#" -eq 1 ]; then
  source "$ROOT/scripts/scenes.sh"
  if [ "$1" = @all ]; then
    set -- "${ALL_SCENES[@]}"
  elif [[ $1 == @* && " ${SCENE_GROUPS[*]} " == *" ${1#@} "* ]]; then
    GROUP="$(tr 'a-z-' 'A-Z_' <<<"${1#@}")_SCENES[@]"
    set -- "${!GROUP}"
  fi
fi
"$ROOT/scripts/build-native-app.sh" >/dev/null
mkdir -p "$OUT"
PREFERENCES_MARK="$(mktemp "${TMPDIR:-/tmp}/tinysift-snapshot-started.XXXXXX")"
# A shorter wait than a gate's, for quick renders: a file that comes later stays, unless a gate ran before since the last restart.
trap 'TINY_PREFERENCES_QUIET=5 "$ROOT/scripts/sweep-test-preferences.sh" "$PREFERENCES_MARK" tinysift-snapshot- >&2 || true; rm -f "$PREFERENCES_MARK"' EXIT
for SCENE in "$@"; do
  "$ROOT/macos/.build/TinySift Dev.app/Contents/MacOS/Tiny" --snapshot "$OUT/$SCENE.png" "$SCENE" ${LOCALE_FLAGS[@]+"${LOCALE_FLAGS[@]}"} >/dev/null
  printf '%s\n' "$OUT/$SCENE.png"
done
