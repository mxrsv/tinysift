#!/bin/bash
# The menu bar CPU gate (spec criteria 3, 4 and 13): CPU and memory footprint of a menu bar app with every window closed.
#
#   scripts/measure-menu-bar-cpu.sh [--app BUNDLE] [--seconds N] [--out DIR]    launch BUNDLE in the foreground, close its window, measure
#   scripts/measure-menu-bar-cpu.sh --name PROCESS [--seconds N] [--out DIR]    measure an app already running (Stats, PureMac) the same way
#
# Run it while nobody uses the Mac: it brings the app's window to the front for a few seconds, and a busy Mac measures the
# Mac, not the app. `open -g` would start the app covered and invalidate the numbers, so the app is opened normally.
# Gate (spec criterion 3): at most 1.5% of one core and 80 MB footprint over 10 minutes (600 s) on an otherwise idle Mac.
# A 6-hour run (--seconds 21600) is criterion 13: it fills the record, so the footprint then includes its cost.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/macos/.build/TinySift Dev.app"; SECONDS_TOTAL=600; NAME=""; OUT=""; SETTLE="${SETTLE:-30}"; STEP="${STEP:-10}"
while [ $# -gt 0 ]; do
  case "$1" in
    --app) APP="$2"; shift 2 ;;
    --seconds) SECONDS_TOTAL="$2"; shift 2 ;;
    --name) NAME="$2"; shift 2 ;;
    --out) OUT="$2"; shift 2 ;;
    *) echo "usage: $0 [--app BUNDLE | --name PROCESS] [--seconds N] [--out DIR]" >&2; exit 2 ;;
  esac
done
OUT="${OUT:-${TMPDIR:-/tmp}/menu-bar-cpu-$(date +%Y%m%d-%H%M%S)}"; mkdir -p "$OUT"
cpu_seconds() { ps -o time= -p "$1" | awk -F'[:.]' '{ if (NF==3) print $1*60+$2+$3/100; else print $1*3600+$2*60+$3+$4/100 }'; }
footprint_bytes() { footprint -p "$1" -f bytes 2>/dev/null | sed -nE 's/.*Footprint: ([0-9]+) B.*/\1/p' | head -1; }
LOAD="$(sysctl -n vm.loadavg | awk '{print $2}')"
echo "load average $LOAD $(awk -v l="$LOAD" 'BEGIN { print (l > 2 ? "(busy: results will be unreliable)" : "(idle enough)") }')"

if [ -n "$NAME" ]; then
  PID="$(pgrep -nx "$NAME")" || { echo "FAIL: no running process named $NAME" >&2; exit 1; }
  LABEL="$NAME"
else
  [ -d "$APP" ] || { echo "FAIL: $APP not found; run scripts/build-native-app.sh first" >&2; exit 1; }
  BIN="$APP/Contents/MacOS/Tiny"
  pkill -f "$BIN" 2>/dev/null && sleep 2
  open -n "$APP"
  for _ in $(seq 20); do PID="$(pgrep -nf "$BIN")" && break; sleep 0.5; done
  [ -n "${PID:-}" ] || { echo "FAIL: the app did not start" >&2; exit 1; }
  LABEL="$(basename "$APP" .app)"
  sleep 6
  # Closing the window must leave a menu bar app: a UIElement has no Dock icon, which is what the lifecycle promises (R4).
  osascript -e "tell application \"$LABEL\" to close front window" >/dev/null 2>&1
  sleep 2
  KIND="$(lsappinfo info -only ApplicationType "$(lsappinfo find pid="$PID")" 2>/dev/null | sed -nE 's/.*"ApplicationType"="([A-Za-z]+)".*/\1/p')"
  if [ "$KIND" != "UIElement" ]; then
    read -r -p "Close the app's window with ⌘W now, then press Return. " _
    sleep 2
    KIND="$(lsappinfo info -only ApplicationType "$(lsappinfo find pid="$PID")" 2>/dev/null | sed -nE 's/.*"ApplicationType"="([A-Za-z]+)".*/\1/p')"
  fi
  echo "after closing the window: ApplicationType=${KIND:-unknown} $([ "$KIND" = UIElement ] && echo '(PASS criterion 1: process alive, no Dock icon)' || echo '(FAIL criterion 1)')"
  kill -0 "$PID" 2>/dev/null || { echo "FAIL: closing the window ended the process (criterion 1)" >&2; exit 1; }
fi

echo "measuring $LABEL pid $PID: ${SETTLE}s to settle, then ${SECONDS_TOTAL}s; samples in $OUT/samples.csv"
sleep "$SETTLE"
echo "elapsed_s,cpu_s,footprint_bytes" > "$OUT/samples.csv"
START="$(date +%s)"; C0="$(cpu_seconds "$PID")"
echo "0,0,$(footprint_bytes "$PID")" >> "$OUT/samples.csv"
while true; do
  sleep "$STEP"
  kill -0 "$PID" 2>/dev/null || { echo "FAIL: $LABEL exited during the run" >&2; exit 1; }
  NOW="$(date +%s)"; E=$((NOW - START))
  echo "$E,$(awk -v a="$C0" -v b="$(cpu_seconds "$PID")" 'BEGIN { printf "%.2f", b - a }'),$(footprint_bytes "$PID")" >> "$OUT/samples.csv"
  [ "$E" -ge "$SECONDS_TOTAL" ] && break
done
python3 -I - "$OUT/samples.csv" "$LABEL" <<'PY' | tee "$OUT/summary.txt"
import csv, statistics, sys
rows = [(float(r["elapsed_s"]), float(r["cpu_s"]), int(r["footprint_bytes"] or 0)) for r in csv.DictReader(open(sys.argv[1]))]
elapsed, cpu, _ = rows[-1]
foot = [f for _, _, f in rows if f]
pct = cpu / elapsed * 100
mb = lambda b: b / 1_000_000
print(f"{sys.argv[2]}: {cpu:.2f} cpu-s over {elapsed:.0f} s = {pct:.2f}% of one core")
print(f"footprint: first {mb(foot[0]):.1f} MB, last {mb(foot[-1]):.1f} MB, max {mb(max(foot)):.1f} MB, median {mb(statistics.median(foot)):.1f} MB")
print(f"growth over the run: {mb(foot[-1] - foot[0]):+.1f} MB")
if elapsed >= 590:
    print(f"gate (10 min): CPU {'PASS' if pct <= 1.5 else 'FAIL'} (limit 1.5%), footprint {'PASS' if mb(max(foot)) <= 80 else 'FAIL'} (limit 80 MB)")
else:
    print(f"run shorter than 10 minutes ({elapsed:.0f} s): no verdict")
PY
[ -z "$NAME" ] && kill "$PID" 2>/dev/null
exit 0
