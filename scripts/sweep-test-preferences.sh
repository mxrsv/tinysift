#!/bin/bash
# Removes the settings files a test or scene run left in ~/Library/Preferences:
#   sweep-test-preferences.sh MARK [PREFIX]   files changed after the file MARK, whose name starts with PREFIX (default: tinysift-)
#   sweep-test-preferences.sh --check         removes nothing; fails when any is left (CI, on a fresh runner)
# `removePersistentDomain` empties a suite, but macOS keeps its file, so every suite named with a UUID left one: about 135,700 files on
# the maintainer's Mac by 2026-12-24. Every suite a check or a scene opens is named `tinysift-…`; the app's own files start with its
# bundle identifier and are never matched. The Sparkle startup check has a bundle of its own, `com.mxrsv.tinysift.updater-check.…`, which
# only the default PREFIX matches. Files older than MARK stay.
set -euo pipefail
PREFERENCES="${TINY_PREFERENCES_DIR:-$HOME/Library/Preferences}"
# macOS writes a settings file a moment after the change, also after the program has ended: look until 15 passes in
# a row, a second apart, find nothing. Five were too few: on a GitHub runner two files came after them and failed `--check` (2026-12-26).
PASSES=60
QUIET_PASSES="${TINY_PREFERENCES_QUIET:-15}"
[ $# -ge 1 ] || { echo "usage: $0 MARK [PREFIX] | --check" >&2; exit 2; }
[ -d "$PREFERENCES" ] || exit 0

if [ "$1" = --check ]; then
  [ -r "$PREFERENCES" ] || { echo "FAIL: cannot read $PREFERENCES" >&2; exit 1; }
  HEX='[0-9A-F]'
  LEFT="$(find "$PREFERENCES" -maxdepth 1 -type f \( -name 'tinysift-*.plist' -o -name 'com.mxrsv.tinysift.updater-check.*.plist' \) || true)"
  # A suite named with a UUID outside the prefix is one the sweep cannot know.
  STRAY="$(find "$PREFERENCES" -maxdepth 1 -type f -name "*$HEX$HEX$HEX$HEX$HEX$HEX$HEX$HEX-$HEX$HEX$HEX$HEX-$HEX$HEX$HEX$HEX-*.plist" \
    ! -name 'com.apple.*' ! -name 'tinysift-*' || true)"
  # The times tell a file written after the sweep from one it missed.
  [ -z "$LEFT" ] || { echo "$LEFT" | tr '\n' '\0' | { xargs -0 ls -lT || true; } >&2; date >&2; echo "FAIL: test runs left settings files behind" >&2; exit 1; }
  [ -z "$STRAY" ] || { echo "$STRAY" >&2; echo "FAIL: name every UserDefaults suite of a check or a scene tinysift-…, so its file is removed" >&2; exit 1; }
  echo "PASS: no test settings files left"
  exit 0
fi

MARK="$1"
PREFIX="${2:-tinysift-}"
[ -f "$MARK" ] || { echo "$0: no mark file $MARK" >&2; exit 2; }
case "$PREFIX" in tinysift-*) ;; *) echo "$0: the prefix must start with tinysift-" >&2; exit 2 ;; esac
NAMES=(-name "$PREFIX*.plist")
[ "$PREFIX" != tinysift- ] || NAMES+=(-o -name 'com.mxrsv.tinysift.updater-check.*.plist')
REMOVED=0
QUIET=0
for ((PASS = 1; PASS <= PASSES; PASS++)); do
  # A file that goes while `find` looks makes it fail; the next pass looks again.
  FOUND="$({ find "$PREFERENCES" -maxdepth 1 -type f -newer "$MARK" \( "${NAMES[@]}" \) -print -delete 2>/dev/null || true; } | wc -l)"
  REMOVED=$((REMOVED + FOUND))
  if [ "$FOUND" -gt 0 ]; then QUIET=0; else QUIET=$((QUIET + 1)); fi
  [ "$QUIET" -lt "$QUIET_PASSES" ] || break
  sleep 1
done
echo "Removed $REMOVED settings files left by test runs"
