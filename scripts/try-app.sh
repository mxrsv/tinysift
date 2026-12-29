#!/bin/bash
# Tries a build of the app the way a person would, before it is released: opens it, goes through every tile, sheet, popover and
# Settings section, runs the scans, and leaves a picture of each stop with a report. It presses nothing that cleans or deletes
# (`Allowed` in app-tour.swift). It fails on a crash, a hang, a control that is missing or does nothing, a failed scan, or a file
# of the ones it planted that is gone afterwards.
#
#   scripts/try-app.sh (--app BUNDLE | --dmg FILE | --version X.Y.Z) --out FOLDER [--full-disk-access] [--unreleased]
#
#   --version            the released DMG of that version, from GitHub
#   --full-disk-access   a second round with Full Disk Access, as a later launch (needs a Mac without System Integrity Protection,
#                        as GitHub's are)
#   --unreleased         leaves the switches of unreleased features on in a development or canary build; by default they are turned
#                        off, so the build shows what a release would
#
# It runs in a virtual machine only (GitHub's Macs, through .github/workflows/try-app.yml, or a local macOS VM): it takes the mouse,
# plants files in the home folder and scans the disk. On a real Mac it refuses. Use a virtual machine you throw away: the app, the
# planted files, the app's settings and its Full Disk Access stay behind.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP=""; DMG=""; VERSION=""; OUT=""; ACCESS=0; UNRELEASED=0
usage() { awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0" >&2; exit 2; }
while [ $# -gt 0 ]; do
  case "$1" in
    --app) APP="${2:?}"; shift 2 ;;
    --dmg) DMG="${2:?}"; shift 2 ;;
    --version) VERSION="${2:?}"; shift 2 ;;
    --out) OUT="${2:?}"; shift 2 ;;
    --full-disk-access) ACCESS=1; shift ;;
    --unreleased) UNRELEASED=1; shift ;;
    *) usage ;;
  esac
done
[ -n "$OUT" ] || usage
if [ "$(sysctl -n kern.hv_vmm_present 2>/dev/null || echo 0)" != 1 ]; then
  echo "STOP: this is not a virtual machine. The tour takes the mouse and scans the disk, so it never runs on a real Mac." >&2
  exit 2
fi
mkdir -p "$OUT"; OUT="$(cd "$OUT" && pwd)"
WORK="$(mktemp -d)"
MOUNT=""
trap '[ -z "$MOUNT" ] || hdiutil detach -quiet "$MOUNT" || true; rm -rf "$WORK"' EXIT

if [ -n "$VERSION" ]; then
  gh release download "app-v$VERSION" -R mxrsv/tinysift -p "TinySift-$VERSION.dmg" -D "$WORK"
  DMG="$WORK/TinySift-$VERSION.dmg"
fi
if [ -n "$DMG" ]; then
  MOUNT="$WORK/mount"; mkdir "$MOUNT"
  hdiutil attach -quiet -readonly -nobrowse -mountpoint "$MOUNT" "$DMG"
  APP="$MOUNT/TinySift.app"
fi
[ -d "$APP" ] || usage
INSTALLED="/Applications/$(basename "$APP")"
[ ! -e "$INSTALLED" ] || { echo "STOP: $INSTALLED is already there; start from a fresh virtual machine." >&2; exit 2; }
ditto "$APP" "$INSTALLED"
ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$INSTALLED/Contents/Info.plist")"
echo "Trying $(basename "$INSTALLED") $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INSTALLED/Contents/Info.plist") ($ID)"
if [ "$UNRELEASED" -eq 0 ]; then
  sed -nE 's/^ *case [A-Za-z]+ = "(TinyDev[A-Za-z]+)"$/\1/p' "$ROOT/macos/Sources/Tiny/DevFlags.swift" | while read -r flag; do
    defaults write "$ID" "$flag" -bool NO
  done
fi

# What the scans must find: a large old file, two copies and a project whose build output was left alone. The cache is there to stay untouched.
PLANTED=("$HOME/Movies/tour-large.mov" "$HOME/tour-files/tour-copy-1.bin" "$HOME/tour-files/tour-copy-2.bin" "$HOME/Projects/tour-project" "$HOME/Library/Caches/com.example.tour")
mkdir -p "$HOME/Movies" "$HOME/tour-files" "$HOME/Projects/tour-project/node_modules/left" "$HOME/Library/Caches/com.example.tour"
dd if=/dev/urandom of="$HOME/Movies/tour-large.mov" bs=1m count=160 2>/dev/null
dd if=/dev/urandom of="$HOME/tour-files/tour-copy-1.bin" bs=1m count=12 2>/dev/null
cp "$HOME/tour-files/tour-copy-1.bin" "$HOME/tour-files/tour-copy-2.bin"
printf '{"name":"tour-project","version":"1.0.0"}\n' > "$HOME/Projects/tour-project/package.json"
printf '{"name":"tour-project","lockfileVersion":3,"packages":{}}\n' > "$HOME/Projects/tour-project/package-lock.json"
dd if=/dev/urandom of="$HOME/Projects/tour-project/node_modules/left/index.js" bs=1m count=40 2>/dev/null
dd if=/dev/urandom of="$HOME/Library/Caches/com.example.tour/cache.bin" bs=1m count=30 2>/dev/null
find "${PLANTED[@]}" -exec touch -t 202501010900 {} +
sums() { find "${PLANTED[@]}" -type f -exec shasum {} + | sort; }
sums > "$WORK/before"

swiftc -swift-version 5 -O -o "$WORK/app-tour" "$ROOT/scripts/app-tour.swift"
touch "$WORK/started"
STATUS=0
mkdir -p "$OUT/first"
"$WORK/app-tour" "$INSTALLED" "$OUT/first" first || STATUS=1

if [ "$ACCESS" -eq 1 ]; then
  if sudo -n sqlite3 "/Library/Application Support/com.apple.TCC/TCC.db" "INSERT OR REPLACE INTO access
      (service, client, client_type, auth_value, auth_reason, auth_version, indirect_object_identifier)
      VALUES ('kTCCServiceSystemPolicyAllFiles', '$ID', 0, 2, 4, 1, 'UNUSED');"; then
    sudo -n killall tccd 2>/dev/null || true
    mkdir -p "$OUT/full-disk-access"
    "$WORK/app-tour" "$INSTALLED" "$OUT/full-disk-access" again || STATUS=1
  else
    echo "Full Disk Access could not be given on this Mac, so its round did not run."
    : > "$OUT/no-full-disk-access"
    STATUS=1
  fi
fi

# macOS writes a crash or hang report some seconds after the fact.
sleep 15
mkdir -p "$OUT/crashes"
for folder in "$HOME/Library/Logs/DiagnosticReports" /Library/Logs/DiagnosticReports; do
  [ -d "$folder" ] || continue
  find "$folder" -type f -name 'Tiny*' -newer "$WORK/started" -exec cp {} "$OUT/crashes/" \; 2>/dev/null || true
done
rmdir "$OUT/crashes" 2>/dev/null || STATUS=1
sums > "$WORK/after" 2>/dev/null || true
diff "$WORK/before" "$WORK/after" > "$OUT/planted-files.diff" && rm "$OUT/planted-files.diff" || STATUS=1

python3 - "$OUT" <<'PY' || STATUS=1
import json, pathlib, sys
out = pathlib.Path(sys.argv[1])
lines, failed, warned = [], 0, 0
for folder, title in [("first", "A Mac that never ran it"), ("full-disk-access", "With Full Disk Access, a later launch")]:
    if not (out / folder).is_dir(): continue
    lines += [f"### {title}", ""]
    record = out / folder / "stops.json"
    if not record.is_file():
        lines += ["The tour left no record.", ""]; failed += 1; continue
    lines += ["| | Stop | What happened |", "| --- | --- | --- |"]
    stops = json.loads(record.read_text())
    for stop in stops:
        failed += stop["result"] == "failed"
        warned += stop["result"] == "warning"
        mark = {"passed": "✅", "warning": "⚠️", "failed": "❌"}[stop["result"]]
        notes = " ".join(stop["notes"]).replace("|", "\\|").replace("\n", " ")
        lines.append(f"| {mark} | {stop['name']} | {notes} |")
    lines.append("")
    # Quitting the app is the last stop, so a tour without it broke off, whatever its stops say.
    if not stops or stops[-1]["name"] != "Quit":
        lines += ["❌ The tour broke off before its end, so the rest was not tried.", ""]; failed += 1
if (out / "no-full-disk-access").is_file():
    lines += ["❌ Full Disk Access could not be given here, so that round did not run.", ""]; failed += 1
crashes = sorted(p.name for p in (out / "crashes").iterdir()) if (out / "crashes").is_dir() else []
if crashes: lines += ["❌ Crash or hang reports: " + ", ".join(crashes), ""]
if (out / "planted-files.diff").is_file(): lines += ["❌ Files the tour planted changed or are gone, though it cleans nothing:", "", "```", (out / "planted-files.diff").read_text(), "```", ""]
bad = failed or crashes or (out / "planted-files.diff").is_file()
(out / "report.md").write_text("\n".join([("## ❌ The app tour found problems" if bad else "## ✅ The app tour passed" + (f", with {warned} ⚠️ to look at" if warned else "")), ""] + lines))
sys.exit(1 if bad else 0)
PY
cat "$OUT/report.md"
exit "$STATUS"
