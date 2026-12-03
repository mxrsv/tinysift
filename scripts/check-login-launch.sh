#!/bin/bash
# The login-launch check that needs a person and a real log-out: can a launch at login be told
# from a launch by hand, and does the window stay away? Nothing here is automatic; the dev build writes one line per launch
# to ~/Library/Logs/TinySift Dev/launch.log and this script shows it.
#
#   scripts/check-login-launch.sh [--app BUNDLE]      prints the steps and the last launch lines
#   scripts/check-login-launch.sh --log               prints only the last launch lines
#
# Run the steps in order. After each launch, run this script again to read the new line: it is written three seconds after
# the app starts. A distribution build writes no log, so use the dev build, from /Applications.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/macos/.build/TinySift Dev.app"
LOG="$HOME/Library/Logs/TinySift Dev/launch.log"
SHOW_STEPS=1
while [ $# -gt 0 ]; do
  case "$1" in
    --app) APP="$2"; shift 2 ;;
    --log) SHOW_STEPS=0; shift ;;
    *) echo "usage: $0 [--app BUNDLE] [--log]" >&2; exit 2 ;;
  esac
done

show_log() {
  if [ ! -s "$LOG" ]; then
    echo "No launch log yet at $LOG."
    return
  fi
  echo "Last launches (newest last), from $LOG:"
  tail -n 5 "$LOG" | sed 's/^/  /'
  echo
  echo "Newest line, read as:"
  tail -n 1 "$LOG" | tr ' ' '\n' | grep -E '^(origin|event|propData|hidden|policy|windowsBefore|windowsAt3s|mainWindowAppeared|registeredAtWindow|registeredAt3s|hooks|activeAt3s)=' | sed 's/^/  /'
}

if [ "$SHOW_STEPS" -eq 1 ]; then
  cat <<EOF
Login launch check (GN1: Open in the menu bar only at login)

Before you start: quit TinySift Dev. Do not use this Mac for anything else during step 3 and 5.

1. Install the dev build and turn the rows on.
     ditto "$APP" "/Applications/TinySift Dev.app"
   Open it from /Applications, open Settings > General, turn on Open at login and Open in the menu bar only at login
   (it is on by default and enabled once Open at login is on), then quit TinySift.

2. Open it by hand four ways: from Finder, from Spotlight, from the Dock, and with: open -a "TinySift Dev"
   Quit it between launches. Expect for each: the window opens in front with a Dock icon and the menu bar showing TinySift's
   menus, and one new log line with origin=user and activeAt3s=true (leave the Mac alone for three seconds: false means
   another app was in front then, which is the 0.8.1 fault where the window opened behind it). A line with origin=other
   still passes if the window shows; note it in the verification log, because it means the by-hand launch carried no open-application
   event.

3. Log out with "Reopen windows when logging back in" OFF (the box in the log-out dialog), then log in.
   Wait ten seconds, then run: scripts/check-login-launch.sh --log
   Expect a NEW line with origin=login, hidden=true, no window and no Dock icon, and the menu bar item present.
   No new line means the test is invalid (the app did not start, or the log was not written), not passed.

4. From the menu bar item (right-click), choose Open TinySift, then Settings…: both must open. Then close the window and
   open it again from the Dock icon or from Finder. If either menu item does nothing, check registeredAtWindow and
   registeredAt3s in the line of step 3: openWindow=false or openSettings=false means SwiftUI created no window at the
   login launch and the menu bar had nothing to call.

5. Quit TinySift. Open it by hand, leave it running, and log out with "Reopen windows when logging back in" ON, then log in.
   Wait ten seconds and read the log. Expect the same as step 3: origin=login, hidden=true, no window, no Dock icon.
   (macOS may restore the window itself; if it shows, note which log line says what.)

Ship GN1 if steps 2 to 5 all pass. Otherwise the row leaves release 1: Open in the menu bar only at login stays out and
the setting's default is dropped from SW3.

EOF
fi
show_log
