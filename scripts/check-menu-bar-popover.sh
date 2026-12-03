#!/bin/bash
# The popover checks that need a front window and a person (plan T5): open and close, outside click, keyboard, VoiceOver,
# the window closed, sleep and wake. Run it when you are not using the Mac for anything else: it opens the dev app in front.
#
#   scripts/check-menu-bar-popover.sh [--app BUNDLE] [--out FILE] [--fresh claude|codex|none]
#
# --fresh meets the app as a stranger would: a separate copy with its own settings, so the first-open steps come first and
# your dev app and its settings stay as they are, and a fake home holding only that persona's limit files. Sessions still
# come from the agents really running on this Mac, so quit them to see `none` properly.
#
# Each step says what to do and what you should see; answer y (as described), n (not as described) or s (skip). Notes go
# to FILE (default: a file in the temp directory), and the run exits 1 if any step was answered n.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/macos/.build/TinySift Dev.app"; OUT="${TMPDIR:-/tmp}/menu-bar-popover-$(date +%Y%m%d-%H%M%S).txt"; PERSONA=""
REVIEW_ID="com.mxrsv.tiny.review"; REVIEW_DIR="${TMPDIR:-/tmp}/tinysift-stranger"
while [ $# -gt 0 ]; do
  case "$1" in
    --app) APP="$2"; shift 2 ;;
    --out) OUT="$2"; shift 2 ;;
    --fresh) PERSONA="$2"; shift 2 ;;
    *) echo "usage: $0 [--app BUNDLE] [--out FILE] [--fresh claude|codex|none]" >&2; exit 2 ;;
  esac
done
[ -d "$APP" ] || { echo "FAIL: $APP not found; run scripts/build-native-app.sh first" >&2; exit 1; }

# Only the limit fields the app reads. Percentages are used, so 27 reads as 73% left.
write_persona_limits() {
  local home="$1" resets
  resets=$(($(date +%s) + 7200))
  case "$PERSONA" in
    claude)
      mkdir -p "$home/Library/Application Support/TinySift/limits"
      printf '{"written_at":%s,"five_hour":{"used_percentage":27,"resets_at":%s},"seven_day":{"used_percentage":41,"resets_at":%s}}\n' \
        "$(date +%s)" "$resets" "$((resets + 86400))" >"$home/Library/Application Support/TinySift/limits/claude-code.json" ;;
    codex)
      mkdir -p "$home/.codex/sessions/$(date +%Y/%m/%d)"
      printf '{"timestamp":"%s","type":"event_msg","payload":{"type":"token_count","info":null,"rate_limits":{"primary":{"used_percent":27,"window_minutes":10080,"resets_at":%s},"secondary":null}}}\n' \
        "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$resets" >"$home/.codex/sessions/$(date +%Y/%m/%d)/rollout-review.jsonl" ;;
    none) ;;
    *) echo "FAIL: --fresh takes claude, codex or none" >&2; exit 2 ;;
  esac
}

open_fresh_copy() {
  local copy="$REVIEW_DIR/TinySift Dev.app"
  rm -rf "$REVIEW_DIR"; mkdir -p "$REVIEW_DIR/home"
  cp -R "$APP" "$copy"
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $REVIEW_ID" "$copy/Contents/Info.plist"
  codesign --force --sign - "$copy" || exit 1
  defaults delete "$REVIEW_ID" 2>/dev/null
  write_persona_limits "$REVIEW_DIR/home"
  trap 'pkill -f "$REVIEW_DIR/TinySift Dev.app/Contents/MacOS/Tiny" 2>/dev/null; defaults delete "$REVIEW_ID" 2>/dev/null; rm -rf "$REVIEW_DIR"' EXIT
  open -n --env CFFIXED_USER_HOME="$REVIEW_DIR/home" "$copy"
}

if [ -n "$PERSONA" ]; then
  open_fresh_copy
else
  pkill -f "$APP/Contents/MacOS/Tiny" 2>/dev/null && sleep 2
  open -n "$APP"
fi
sleep 5
FAILED=0
step() {
  printf '\n%s\n  Expect: %s\n  [y/n/s] ' "$1" "$2"
  read -r answer
  printf '%s | %s\n' "${answer:-s}" "$1" >>"$OUT"
  [ "$answer" != n ] || { FAILED=1; printf '  What did you see instead? '; read -r note; printf '    %s\n' "$note" >>"$OUT"; }
}
if [ -n "$PERSONA" ]; then
  step "Read the first thing the app shows, then choose Not Now." "You understand what it asks and that you can skip it; after Not Now it does not come back on relaunch."
  step "Open Agents from the sidebar, on Limits." "claude: a Claude Code tile; codex: a Codex tile; none: a line that says why there is no reading."
  step "Read one limit tile as a stranger would." "You can tell the percent is what is left, and that the time is when it resets."
  step "Tab from the sidebar through Limits, Sessions and the rows on Agents; hover each, press each." "Every stop shows a ring only for the keyboard, hover lights without moving anything, and selected stays distinct from focused."
  step "Switch macOS between light and dark with Agents open." "Rings, hover, selected rows and the tool colours all stay visible in both."
fi
step "Click the TinySift logo in the menu bar." "The popover opens at 440 × 520 on Agents; each rail item is a symbol over its name, and a green dot appears on each within a few seconds."
step "Hover each rail item, then click each one." "No tooltip (the name is already there); the page fades in with a small rise; the popover never changes size."
step "Press Tab until a rail item has a ring, then Return." "The ring shows only for the keyboard, and Return chooses that page."
step "Click a rail item with the mouse, then move the pointer away without pressing a key." "No ring appears: a click is not keyboard focus."
step "Close the popover, bring Terminal to the front, open the popover with the mouse, press Tab, then Escape." "The keys reach the popover, not Terminal."
step "Press Tab until the white Open button has focus." "A ring shows clearly outside the capsule."
step "Click the logo ten times with the popover open." "It closes on every odd click and opens on every even one, never reopening at once."
step "Click anywhere outside the popover; open it again." "It closes on the outside click, and reopens on the page you left."
step "With it open, press Escape." "The popover closes."
step "Open the popover on CPU, choose a top-app row." "The window opens on CPU with that app chosen, and the popover closes."
step "Close the main window with its red button." "The status item stays, the Dock icon goes, and TinySift keeps running."
step "Right-click the logo, then Control-click it." "Both open a menu under the logo: Open TinySift, Smart Clean…, Settings… ⌘,, Open at Login, Check for Updates…, Report a Problem…, Quit TinySift ⌘Q; an open popover closes first."
step "With the menu closed, left-click the logo." "The popover still opens: the menu did not take over the left click."
step "Right-click the logo and choose Settings… (window still closed, popover never opened)." "Settings comes to the front, above other apps."
step "In Settings, open General and flip Open at login; then right-click the logo." "The menu's Open at Login checkmark matches the switch, and System Settings › Login Items agrees."
step "Right-click the logo and choose Smart Clean…." "The window opens on Clean and no scan starts."
step "Close the window, quit from the menu, start TinySift again without opening its window (Open at Login, or open -g), then right-click the logo and choose Settings…." "Settings still comes to the front."
if [ -n "$PERSONA" ]; then
  step "Without using the popover, reopen TinySift from Spotlight." "The window comes back; you never wondered whether it had quit."
  step "Close it again. Try to find a way to start TinySift at login." "There is a control for it, and it matches System Settings."
fi
step "Click the logo with the window closed; wait three seconds." "The popover's numbers and top apps fill in and keep changing every couple of seconds."
step "Close the popover and wait ten seconds; open it again." "Nothing is stale: the figures are current within a few seconds, with no old app list shown as live."
step "Open the main window on CPU and wait 20 seconds. Cover it with another app's window, open the popover for 20 seconds, close it, then uncover TinySift." "The CPU chart shows a gap for the covered time, not a line through it: the popover's readings never reach the window's chart."
step "Click Open on the popover." "The window comes back, with its Dock icon, on the page the button names."
step "Turn VoiceOver on (Command-F5) and move over the rail." "Each item reads its name and value, such as 'CPU, 38 percent', and the chosen one says selected."
step "Turn VoiceOver off. Put the Mac to sleep, wake it, open the popover." "It opens and fills in within a few seconds, with no restart."
printf '\nNotes: %s\n' "$OUT"
exit "$FAILED"
