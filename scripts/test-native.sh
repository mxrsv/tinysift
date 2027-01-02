#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# --quick stops after the logic checks (lint, repo rules, debug build, native-checks, Sparkle startup), about 2 min
# instead of 6; it skips the packaged app and the scene renders. TINY_BUILD_CONFIG=debug builds that app without optimizing.
# --no-app, with --quick, builds only TinyEngine, all the checks link; CI's quick run compiles the app on another runner beside it.
# --dev-app, with --quick, builds that debug app as a development build, scenes included, in the same one compile. release-app.sh passes
# it: the distribution build of a release compiles the app without the scenes, and nothing else in a release compiles them.
# --packaged-only runs only the part --quick skips (the release build, the packaged app check and the scene renders), so CI
# runs the two halves side by side on two runners.
# --no-scenes, with --packaged-only, stops before the scene renders.
# --scenes REGEX renders only the scenes whose name matches, for example --scenes 'large-files|smart-clean'.
QUICK=0
PACKAGED_ONLY=0
NO_SCENES=0
NO_APP=0
DEV_APP=0
SCENE_FILTER=""
while [ $# -gt 0 ]; do
  case "$1" in
    --quick) QUICK=1 ;;
    --packaged-only) PACKAGED_ONLY=1 ;;
    --no-scenes) NO_SCENES=1 ;;
    --no-app) NO_APP=1 ;;
    --dev-app) DEV_APP=1 ;;
    --scenes) SCENE_FILTER="${2:?--scenes needs a pattern}"; shift ;;
    *) echo "usage: $0 [--quick [--no-app | --dev-app] | --packaged-only [--no-scenes]] [--scenes REGEX]" >&2; exit 2 ;;
  esac
  shift
done
[ "$QUICK$PACKAGED_ONLY" != 11 ] || { echo "usage: --quick and --packaged-only are the two halves; pass one" >&2; exit 2; }
[ "$NO_SCENES$PACKAGED_ONLY" != 10 ] || { echo "usage: --no-scenes goes with --packaged-only" >&2; exit 2; }
[ "$NO_APP$QUICK" != 10 ] || { echo "usage: --no-app goes with --quick" >&2; exit 2; }
[ "$DEV_APP$QUICK$NO_APP" != 100 ] && [ "$DEV_APP$NO_APP" != 11 ] || { echo "usage: --dev-app goes with --quick, without --no-app" >&2; exit 2; }
# One gate at a time on this Mac: this waits its turn behind a gate in another worktree or the CI runner (gate-lock.sh).
source "$ROOT/scripts/gate-lock.sh"
gate_lock_acquire
UPDATER_CHECK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/tinysift-updater-check.XXXXXX")"
# The checks and the scenes write settings files into ~/Library/Preferences; what this run made goes with it, while it still holds the
# lock: another gate's are in use. The mark stays in the lock's directory between runs, so a run also removes what an
# interrupted one left, or what macOS wrote after one had ended. macOS clears that directory at a restart; the next run then makes a
# new mark, and files from before it stay.
PREFERENCES_MARK="$GATE_LOCK_DIR/preferences-mark"
[ -f "$PREFERENCES_MARK" ] || touch "$PREFERENCES_MARK"
sweep_preferences() {
  [ "$(head -1 "$GATE_LOCK" 2>/dev/null)" != "$$" ] || "$ROOT/scripts/sweep-test-preferences.sh" "$PREFERENCES_MARK" || true
}
trap 'sweep_preferences; gate_lock_release; rm -rf "$UPDATER_CHECK_DIR"' EXIT
# --packaged-only skips to the packaged app and the scene renders: CI runs it beside --quick on a second runner.
if [ "$PACKAGED_ONLY" = 0 ]; then
# Lint hand-written Swift with the toolchain's swift format; macos/.swift-format picks the rules.
# Pretty-printer layout categories cannot be switched off in the config, so they are dropped
# here; every other finding, parse errors included, fails the run.
SWIFT_LINT="$(find "$ROOT/macos/Sources" "$ROOT/macos/Tests" -name '*.swift' ! -name tiny_ffi.swift -print0 |
  xargs -0 swift format lint --parallel --configuration "$ROOT/macos/.swift-format" 2>&1)" ||
  { echo "$SWIFT_LINT" >&2; echo "FAIL: swift format lint did not run cleanly" >&2; exit 1; }
SWIFT_FINDINGS="$(grep -vE '\[(Indentation|LineLength|AddLines|RemoveLine|Spacing|TrailingComma|EndOfLineComment)\]' \
  <<<"$SWIFT_LINT" | sort -u || true)"
[ -z "$SWIFT_FINDINGS" ] || { echo "$SWIFT_FINDINGS" >&2; echo "FAIL: swift format lint findings" >&2; exit 1; }
echo "PASS: swift format lint on macos/Sources and macos/Tests"
# A system button style loses the hand the design language asks for; HandCursor.swift has the `.hand*` versions.
NO_HAND="$(grep -rnE '\.buttonStyle\(\.(plain|bordered|borderedProminent|borderless|automatic)\)' "$ROOT/macos/Sources/Tiny" --include='*.swift' |
  grep -vE '/HandCursor\.swift:|func moreMenuStyle' || true)"
[ -z "$NO_HAND" ] || { echo "$NO_HAND" >&2; echo "FAIL: use .handPlain and the other .hand* button styles" >&2; exit 1; }
echo "PASS: system button styles carry the hand cursor"
# Smart Clean's Review only ticks: the toolbar's Clean is the only Clean. The modal's one `Done` only closes it (RM7).
PANEL_CLEAN="$(grep -nE '"(Done|Clean[^"]*)"|requestClean|onClean|cleanRoundButton' "$ROOT"/macos/Sources/Tiny/CleanReviewPanel.swift "$ROOT"/macos/Sources/Tiny/CleanReviewPanelRows.swift |
  grep -vE 'title: "Done",.*action: close\)$' || true)"
[ -z "$PANEL_CLEAN" ] || { echo "$PANEL_CLEAN" >&2; echo "FAIL: the Review panel has a Clean control or a Done that does more than close" >&2; exit 1; }
echo "PASS: the Review panel has no Clean control and its Done only closes"
# Agent worktrees ask core, which runs git inspect-only: the app never starts git itself.
SWIFT_GIT="$(grep -rnE '"/usr/bin/git"|(launchPath|executableURL)[^/]*\bgit\b' "$ROOT/macos/Sources" --include='*.swift' || true)"
[ -z "$SWIFT_GIT" ] || { echo "$SWIFT_GIT" >&2; echo "FAIL: the app starts git; worktrees go through core (UG-W7)" >&2; exit 1; }
echo "PASS: the app never starts git"
# Storage in the new look only reads (NL-F53, NL-F54, AC-S3): nothing on the page moves or deletes, and opening it starts no scan; every
# scan is a button's action.
STORAGE_WRITES="$(grep -nE 'largeFilesMove|requestMove|moveToTrash|recycle|removeItem|requestClean|emptyTrash|\.task *[({]|onAppear' "$ROOT"/macos/Sources/Tiny/LookStorage*.swift || true)"
[ -z "$STORAGE_WRITES" ] || { echo "$STORAGE_WRITES" >&2; echo "FAIL: the new Storage page moves, deletes or scans on its own" >&2; exit 1; }
echo "PASS: the new Storage page only reads and never scans on opening"
# The new look's live dots breathe on one Core Animation layer each (LookLineChart.swift, NL-U33, NL-U67): a per-frame SwiftUI loop on
# a page re-evaluated each dot 30 times a second, about 2.4% of a core for Overview's four (scratch probe, 2026-11-16).
LOOK_FRAME_LOOP="$(grep -nE 'TimelineView\(\.animation|TimelineView\(\.periodic' "$ROOT"/macos/Sources/Tiny/Look*.swift "$ROOT"/macos/Sources/Tiny/NewLook*.swift || true)"
[ -z "$LOOK_FRAME_LOOP" ] || { echo "$LOOK_FRAME_LOOP" >&2; echo "FAIL: a new-look view redraws on a frame loop; animate a layer instead" >&2; exit 1; }
echo "PASS: no new-look view redraws on a frame loop"
# A covered window moves nothing and scans nothing by itself: every view asks `windowVisible`, and only the window's root sets it. It was
# lost once with an old root view and nothing failed, since its default is true (found 2026-12-25).
grep -qE '^ *\.environment\(\\\.windowVisible, state\.visible\)' "$ROOT/macos/Sources/Tiny/ProcessesView.swift" ||
  { echo "FAIL: ProcessesView no longer sets \`windowVisible\`, so a covered window keeps moving and scanning" >&2; exit 1; }
echo "PASS: the window's root says whether it is on screen"
# A new-look `⋯` is `LookMenuButton` (NL-U50, NL-U51): a `statsActivatable` control, in the Tab loop without Full Keyboard Access and
# tinted, never ringed, when focused, that tells its table when its menu opens. A plain SwiftUI `Menu` is none of these.
LOOK_PLAIN_MENU="$(grep -nE '(^|[^A-Za-z])Menu *\{' "$ROOT"/macos/Sources/Tiny/Look*.swift "$ROOT"/macos/Sources/Tiny/NewLook*.swift || true)"
[ -z "$LOOK_PLAIN_MENU" ] || { echo "$LOOK_PLAIN_MENU" >&2; echo "FAIL: a new-look menu is a plain SwiftUI Menu; use LookMenuButton" >&2; exit 1; }
echo "PASS: every new-look menu is a LookMenuButton"
# Every font is a token of the app's type scale (TypeScale.swift, 2026-11-15): a bare system size or text style would draw at 100%,
# and a number would bring back a size no other view shares.
FONT_SOURCES=("$ROOT/macos/Sources/Tiny" "$ROOT/macos/Sources/TinyEngine" "$ROOT/macos/Tests")
FONT_FIX="name a token: .scaled(.micro | .caption | .body | .label | .lead | .heading | .subfigure | .title | .figure | .total | .hero | .display) for text, .icon(.micro | .small | .medium | .large)
  for an SF Symbol, TypeScale.size(.caption) to measure with AppKit (macos/Sources/Tiny/TypeScale.swift; DESIGN.md has the table)."
BARE_FONT="$(grep -rnE '\.system\(size:|Font\.system\(|\.font\(\.system\(|\.custom\(|\.font\(\.(largeTitle|title[23]?|headline|subheadline|body|callout|footnote|caption2?)\b|Font\.(largeTitle|title[23]?|headline|subheadline|body|callout|footnote|caption2?)\b' "${FONT_SOURCES[@]}" --include='*.swift' |
  grep -vE '/TypeScale\.swift:' || true)"
[ -z "$BARE_FONT" ] || { echo "$BARE_FONT" >&2; echo "FAIL: a bare system font does not follow TypeScale; $FONT_FIX" >&2; exit 1; }
echo "PASS: every font goes through the type scale"
# A size written as a number: the retired `.scaled(size:)`, a number or a sum handed to a helper that takes a token, a token made
# from a raw value, an AppKit font that is not measured through TypeScale.size (`lookV2: false` on a surface look v2 leaves alone;
# `fitted:` with the frame's named constant, which the fitted checks below hold to their listed files).
NUMERIC_FONT="$({ grep -rnE '\.scaled\(size:|\.(scaled|icon)\([^.A-Za-z_]|Theme\.(number|stat)\([^.A-Za-z_]|(Step|Icon)\(rawValue:|TypeScale\.size\([0-9]' "${FONT_SOURCES[@]}" --include='*.swift'
  grep -rnE 'NSFont\.[A-Za-z]+\(|ofSize:' "${FONT_SOURCES[@]}" --include='*.swift' | grep -vE 'ofSize: TypeScale\.size\((\.[a-z]+(, lookV2: false)?|fitted: [A-Za-z]+)\)'; } |
  grep -vE '/TypeScale\.swift:' || true)"
[ -z "$NUMERIC_FONT" ] || { echo "$NUMERIC_FONT" >&2; echo "FAIL: a font size is written as a number; $FONT_FIX" >&2; exit 1; }
# Three weights by role (DESIGN.md typography): Semibold for titles and key figures,
# Medium for a value standing alone and a control's label, Regular for the rest. No code names a fourth weight (bold, heavy, black,
# light, thin, ultra-light).
WEIGHT_WORDS='bold|heavy|black|light|thin|ultraLight'
OFF_WEIGHT="$(grep -rnE "[Ww]eight|\.bold\(\)" "$ROOT/macos/Sources/Tiny" "$ROOT/macos/Sources/TinyEngine" --include='*.swift' |
  sed -E 's/today: *\.[A-Za-z]+//g' | grep -E "\.($WEIGHT_WORDS)\b|\.bold\(\)" || true)"
[ -z "$OFF_WEIGHT" ] || { echo "$OFF_WEIGHT" >&2; echo "FAIL: a weight outside the three of LV-T2; name a role: .scaled(step, .title | .value | .text) (TypeScale.Weight)" >&2; exit 1; }
# In the new look's files a text weight is its role, never a weight typed at the site:
# `.scaled(.lead, .title)`, `Theme.number(step, .value)`, `.fontWeight(.value)`. A symbol's weight (`.icon(`) follows the text beside
# it.
TYPED_WEIGHT="$(grep -nE 'weight: |fontWeight\(' "$ROOT"/macos/Sources/Tiny/Look*.swift "$ROOT"/macos/Sources/Tiny/NewLook*.swift |
  sed -E 's/today: *\.[A-Za-z]+//g' | grep -vE '\.icon\(' |
  grep -E 'weight: [^,)]*\.(semibold|medium|regular|bold|heavy|black|light|thin|ultraLight)\b|fontWeight\(\.(semibold|medium|regular|bold|heavy|black|light|thin|ultraLight)\)' || true)"
[ -z "$TYPED_WEIGHT" ] || { echo "$TYPED_WEIGHT" >&2; echo "FAIL: the new look types a text weight; name its role (TypeScale.Weight: .title, .value, .text)" >&2; exit 1; }
echo "PASS: three weights only, and the new look names each text weight by role"
# Smart Clean's symbol is the broom in look v2 (LV-I3, A4), drawn from `Screen.glyph` (SymbolGlyph.swift). No source names the
# `sparkles` symbol at all (owner rulebook: no AI-sparkle icon); `BroomGlyphTests` holds the glyph values.
SPARKLES_SITES="$(grep -rnE '"sparkles"' "$ROOT"/macos/Sources/Tiny || true)"
[ -z "$SPARKLES_SITES" ] || { echo "$SPARKLES_SITES" >&2; echo "FAIL: a source names the sparkles symbol; pick a symbol for the action, and take AppState.Screen.glyph for Smart Clean (LV-I3)" >&2; exit 1; }
echo "PASS: no source names the sparkles symbol"
# A warning is the line triangle and critical the filled octagon (DESIGN.md, App colour): the board, its sheets, the menu bar's board and
# toasts, and the floating notice take them from `Severity.symbol`. Smart Clean's symbol there is the broom (`BoardTileContent.Glyph.broom`,
# `MenuBarToast.Icon.broom`), never the paintbrush that stood in for it (owner, 2026-12-17). The Agents sheet's small filled triangle
# (widget-board D137) is the one exception; AgentsSheetWarning in AgentsSheet.swift owns it.
BOARD_SYMBOLS="$(grep -nE '"exclamationmark\.(triangle\.fill|circle)"|"paintbrush|Screen\.smartClean\.icon' "$ROOT"/macos/Sources/Tiny/Board*.swift \
  "$ROOT"/macos/Sources/Tiny/MenuBar*.swift "$ROOT"/macos/Sources/Tiny/LookFloatingNotice.swift || true)"
[ -z "$BOARD_SYMBOLS" ] || { echo "$BOARD_SYMBOLS" >&2; echo "FAIL: a board surface names a warning symbol or the paintbrush itself; take Severity.symbol (the line triangle, the filled octagon) and the broom" >&2; exit 1; }
echo "PASS: board surfaces take the severity symbols and Smart Clean's broom"
# `Font.fitted` is the one door for a size that follows a frame (a glyph inside a ring or an icon tile, a key that shrinks to fit).
# Each file that uses it is listed here and in DESIGN.md; a new one needs a frame to follow, not a number it prefers.
FITTED_FONT_FILES='CaskIcon|ItemIcon|StorageStage'
# Look v2 blocks B: the mark inside look v2's ring (`LookRingMark`: Smart Clean's hub, Large Files' summary strip).
FITTED_FONT_FILES+='|LookRingHub'
# The Browsers page's profile avatar: the letter inside its circle (`LookProfileAvatar`).
FITTED_FONT_FILES+='|LookProfileAvatar'
# The menu bar item's value and label: two lines that share the menu bar's 22 pt.
FITTED_FONT_FILES+='|MenuBarItemImage'
FITTED_FONT="$(grep -rnE '\.fitted\(|TypeScale\.size\(fitted:' "${FONT_SOURCES[@]}" --include='*.swift' |
  grep -vE "/(TypeScale|$FITTED_FONT_FILES)\.swift:" || true)"
[ -z "$FITTED_FONT" ] || { echo "$FITTED_FONT" >&2; echo "FAIL: .fitted(…) outside the files listed in test-native.sh (FITTED_FONT_FILES); $FONT_FIX" >&2; exit 1; }
# Inside those files too, a fitted size is a name that comes from the frame, never a number typed at the call.
FITTED_NUMBER="$(grep -rnE '\.fitted\( *[0-9]|TypeScale\.size\(fitted: *[0-9]' "${FONT_SOURCES[@]}" --include='*.swift' | grep -vE '/TypeScale\.swift:' || true)"
[ -z "$FITTED_NUMBER" ] || { echo "$FITTED_NUMBER" >&2; echo "FAIL: .fitted(…) takes the frame's own constant, not a number; $FONT_FIX" >&2; exit 1; }
echo "PASS: every font size is a type token; only the listed frame-fitted sizes are numbers"
# Spacing goes through Theme.Space (SS2, SS3); the count of bare literals only goes down.
python3 "$ROOT/scripts/check-spacing.py"
# Colours, radii and opacities come from tokens (WL-U05); the count of typed values only goes down.
python3 "$ROOT/scripts/check-token-values.py"
# Every list of rows scrolls on LookTable's shared scroll: a literal `scrolls:` at each LookTable call, `false` only where listed with a
# reason, and a scene per table in scripts/table-scenes.txt (the render below holds each to 60 rows).
python3 "$ROOT/scripts/check-scroll-views.py" --self-test
python3 "$ROOT/scripts/check-scroll-views.py"
# A control whose VoiceOver element is made anew keeps its press: `.accessibilityPress`, never a bare `children: .ignore` after the click.
python3 "$ROOT/scripts/check-voiceover-press.py" --self-test
python3 "$ROOT/scripts/check-voiceover-press.py"
# Each scene's `.view`/`.specimen` type is one the app reaches outside snapshot code (R3 of spec 2026-12-05-snapshot-scenes-follow-app);
# its pages, the popover and Settings sections are `SceneSurfaceTests` in native-checks.
python3 "$ROOT/scripts/check-scene-views.py" --self-test
python3 "$ROOT/scripts/check-scene-views.py"
# Every SnapshotScene is rendered (listed in scripts/scenes.sh), and SceneSurfaces.swift names each scene once.
python3 "$ROOT/scripts/check-scene-list.py" --self-test
python3 "$ROOT/scripts/check-scene-list.py"
# The cut-text check's own rules; the pictures are read after the scene renders.
python3 "$ROOT/scripts/check-scene-text.py" --self-test
# Which pictures are read again and which reuse an earlier reading.
python3 "$ROOT/scripts/read-scene-text.py" --self-test
# The parallel scene runner's own rules (timeout, overflow, table row floor).
python3 "$ROOT/scripts/render-scenes.py" --self-test
# A surface names its role: a page, card, control or floating fill painted
# with a surface token instead of `lookSurface` (LookSurface.swift) is one the Liquid Glass look cannot switch. The count only goes down.
# It counts a surface token right after the call, and a `Theme.Look`, `Soft`, `Selection` or `Track` surface token anywhere on a
# background, fill or presentation background line (`.background(hovered ? Theme.Look.quietHover : …, in: shape)`).
SURFACE_CEILING=51
SURFACE_TOKEN='Theme\.(Look|Soft|Selection|Track)\.(page|sidebar|cardTop|cardBottom|field|quiet|quietHover|sunk)\b'
SURFACE_FILLS="$( { grep -nE '(\.background|\.fill|presentationBackground)\(Theme\.(Look\.(page|sidebar|cardTop|cardBottom|field|quiet|quietHover|sunk)|tile|tileRaised|panel|Soft\.(sunk|quiet|field))\b|LinearGradient\(colors: \[Theme\.Look\.cardTop' \
  "$ROOT"/macos/Sources/Tiny/*.swift; grep -nE '(\.background|\.fill|presentationBackground)\(' "$ROOT"/macos/Sources/Tiny/*.swift | grep -E "$SURFACE_TOKEN"; } |
  sort -u | grep -vE '/(LookSurface|Palette)\.swift:|/[^/]*(Snapshot|Fixture)[^/]*\.swift:' || true)"
SURFACE_COUNT="$(printf '%s' "$SURFACE_FILLS" | grep -c . || true)"
[ "$SURFACE_COUNT" -le "$SURFACE_CEILING" ] ||
  { echo "$SURFACE_FILLS" >&2; echo "FAIL: $SURFACE_COUNT surface fills bypass lookSurface, ceiling $SURFACE_CEILING; name a role in LookSurface.swift" >&2; exit 1; }
[ "$SURFACE_COUNT" -eq "$SURFACE_CEILING" ] && echo "PASS: $SURFACE_COUNT surface fills bypass lookSurface, at the ceiling" ||
  echo "PASS: $SURFACE_COUNT surface fills bypass lookSurface; lower SURFACE_CEILING to $SURFACE_COUNT"
# The system's glass is called in one file: a surface names its role and
# LookSurface.swift decides how the role draws in each look, so Default never draws glass and Liquid Glass changes in one place.
# A glass button style counts too (`.buttonStyle(.glass)`, `.glassProminent`); a bare `.glass` is also `LookMaterial.glass`, so only
# the style is matched.
GLASS_CALLS="$(grep -nE '\bglassEffect|NSGlassEffect(Container)?View|GlassEffectContainer|buttonStyle\(\.glass\b|glassProminent|Glass(Prominent)?ButtonStyle' "$ROOT"/macos/Sources/Tiny/*.swift |
  grep -v '/LookSurface\.swift:' || true)"
[ -z "$GLASS_CALLS" ] ||
  { echo "$GLASS_CALLS" >&2; echo "FAIL: the system's glass is called outside LookSurface.swift; name a surface role instead" >&2; exit 1; }
echo "PASS: the system's glass is called only in LookSurface.swift"
# Get apps stays off until its rows have their icons (2026-10-28): the install-count request is compiled in, so only this keeps it unreachable.
if grep -E 'static let shown' "$ROOT/macos/Sources/Tiny/AppsTabs.swift" | grep -q 'getApps'; then
  echo "FAIL: AppsTab.shown offers Get apps, whose Homebrew install-count request must not run in a release" >&2; exit 1
fi
echo "PASS: Get apps is not offered, so its install-count request cannot run"
# The Battery screen's energy reads start, tick and stop from view modifiers the native checks cannot drive (criteria 11, 17).
for call in syncBatteryWindow refreshBatteryWindow stopBatteryWindow leaveBatteryIfUnlisted; do
  grep -q "state\.$call()" "$ROOT/macos/Sources/Tiny/ProcessesView.swift" || { echo "FAIL: ProcessesView.swift no longer calls $call" >&2; exit 1; }
done
echo "PASS: the Battery screen's energy reads are wired to the window"
# The notification centre is touched in exactly one file: asked from a process
# without a bundle it aborts, so the checks and the scenes reach it only through `FakeNotifier`, and only the app makes a `SystemNotifier`.
NOTIFY_FILES="$(grep -rlE 'UNUserNotificationCenter' "$ROOT/macos/Sources" "$ROOT/macos/Tests" --include='*.swift' || true)"
[ "$NOTIFY_FILES" = "$ROOT/macos/Sources/Tiny/SystemNotifier.swift" ] ||
  { echo "${NOTIFY_FILES:-no file}" >&2; echo "FAIL: UNUserNotificationCenter must appear in SystemNotifier.swift and nowhere else" >&2; exit 1; }
NOTIFY_MAKERS="$(grep -rnE 'SystemNotifier\.make|SystemNotifier\(' "$ROOT/macos/Sources" "$ROOT/macos/Tests" --include='*.swift' |
  grep -vE '/(SystemNotifier|AppUpdater)\.swift:' || true)"
[ -z "$NOTIFY_MAKERS" ] || { echo "$NOTIFY_MAKERS" >&2; echo "FAIL: only the app delegate makes a SystemNotifier; checks and scenes use FakeNotifier" >&2; exit 1; }
echo "PASS: the notification centre is touched in SystemNotifier.swift only, and only the app makes one"
# The popover's limit rows name the reset only: no run-out time in its files.
OUT_IN_POPOVER="$(grep -l 'Out ~' "$ROOT"/macos/Sources/Tiny/MenuBarPopover*.swift || true)"
[ -z "$OUT_IN_POPOVER" ] || { echo "$OUT_IN_POPOVER" >&2; echo "FAIL: the popover shows a run-out time; its limit rows say Resets … only" >&2; exit 1; }
echo "PASS: the popover's limit rows name the reset only"
# Run the real build validator with a tripwire at the build boundary, outside the checkout.
python3 - "$ROOT" <<'PY'
import os, pathlib, shutil, subprocess, sys, tempfile
root = pathlib.Path(sys.argv[1])
base = {key: value for key, value in os.environ.items() if not key.startswith("TINY_")}
key = "BwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwcHBwc="
cases = [
    ([], {"TINY_UPDATE_FEED_URL": "https://example.com/feed"}, "both"),
    ([], {"TINY_UPDATE_FEED_URL": "http://example.com/feed", "TINY_UPDATE_PUBLIC_KEY": key}, "HTTPS"),
    ([], {"TINY_UPDATE_FEED_URL": "https://user:pass@example.com/feed", "TINY_UPDATE_PUBLIC_KEY": key}, "HTTPS"),
    ([], {"TINY_UPDATE_FEED_URL": "https://example.com/feed", "TINY_UPDATE_PUBLIC_KEY": "invalid"}, "32-byte"),
    ([], {"TINY_VERSION": "1.0-beta"}, "numeric"),
    ([], {"TINY_BUILD_NUMBER": "-1"}, "numeric"),
    (["--distribution"], {}, "TINY_VERSION is required"),
    (["--distribution"], {"TINY_VERSION": "0.1.0"}, "TINY_BUILD_NUMBER is required"),
    (["--distribution"], {"TINY_VERSION": "0.1.0", "TINY_BUILD_NUMBER": "1"}, "Developer ID"),
    (["--distribution", "--smoke-hooks"], {}, "one build mode"),
    (["--distribution"], {"TINY_BUILD_CONFIG": "debug"}, "development builds only"),
    (["--canary"], {"TINY_BUILD_CONFIG": "debug"}, "development builds only"),
    ([], {"TINY_BUILD_CONFIG": "fast"}, "release or debug"),
]
with tempfile.TemporaryDirectory(prefix="tinysift-build-check-") as directory:
    checkout = pathlib.Path(directory)
    (checkout / "scripts").mkdir()
    (checkout / "macos/Resources").mkdir(parents=True)
    script = checkout / "scripts/build-native-app.sh"
    shutil.copy2(root / "scripts/build-native-app.sh", script)
    shutil.copy2(root / "macos/Resources/Updates.plist", checkout / "macos/Resources/Updates.plist")
    tripwire = checkout / "scripts/build-tiny-ffi.sh"
    tripwire.write_text('#!/bin/bash\n[ "${TINY_DISTRIBUTION:-}" = 1 ] || exit 98\n'
                        'touch "$(dirname "$0")/build-started"\nexit 99\n')
    tripwire.chmod(0o755)
    for arguments, settings, expected in cases:
        result = subprocess.run([str(script), *arguments], env={**base, **settings}, capture_output=True, text=True)
        assert result.returncode != 0 and expected in result.stderr, (arguments, result.stderr)
        assert not (checkout / "scripts/build-started").exists(), "Invalid config started a build"
        assert not (checkout / "macos/.build").exists(), "Invalid config touched a bundle"
    valid = dict(base, TINY_VERSION="0.1.0", TINY_BUILD_NUMBER="1", TINY_SIGN_IDENTITY="Developer ID Application: Fixture")
    result = subprocess.run([str(script), "--distribution"], env=valid, capture_output=True, text=True)
    assert result.returncode == 99 and (checkout / "scripts/build-started").exists(), result.stderr
    assert not (checkout / "macos/.build").exists(), "Tripwire failed to stop before bundle creation"
    # A canary drops any feed it is handed, so the released app can never replace it: even a bad feed reaches the build.
    canary = dict(base, TINY_UPDATE_FEED_URL="http://example.com/feed")
    result = subprocess.run([str(script), "--canary"], env=canary, capture_output=True, text=True)
    assert result.returncode == 98, result.stderr
print(f"PASS: {len(cases)} build configuration rejections, distribution-mode handoff before compilation, canary without a feed")
PY
# CLT-only installations do not ship XCTest/Swift Testing. Compile executable
# checks against the very same AppState source and built bridge, using stdlib.
"$ROOT/scripts/build-tiny-ffi.sh"
# The checks below link TinyEngine from `$BIN/Modules` and `$BIN/TinyEngine.build`, the native build system's layout. Since
# Xcode 27.2, SwiftPM builds with swiftbuild by default, which puts the module and one `TinyEngine.o` straight in the products
# folder, so the compile below failed with "no such module 'TinyEngine'" (2026-11-30). Native is deprecated: moving these checks
# to `swift test` targets removes this pin.
BUILD_TARGET=()
[ "$NO_APP" = 0 ] || BUILD_TARGET=(--target TinyEngine)
# The flag of build-native-app.sh's development build.
[ "$DEV_APP" = 0 ] || BUILD_TARGET=(-Xswiftc -DTINY_SNAPSHOTS)
swift build --build-system native --package-path "$ROOT/macos" ${BUILD_TARGET[@]+"${BUILD_TARGET[@]}"}
BIN="$(swift build --build-system native --package-path "$ROOT/macos" --show-bin-path)"
SPARKLE="$ROOT/macos/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64"
# TINY_LOGIC_CHECKS leaves out the delegate's menu bar, whose popover is screens the checks do not compile.
# One whole-module compile, still unoptimized, type-checks every file once: about 20 s instead of 90 s in batch mode.
SWIFTC=(swiftc -swift-version 6 -parse-as-library -DTINY_LOGIC_CHECKS -wmo -num-threads "$(sysctl -n hw.ncpu)"
  -I "$BIN/Modules" -I "$ROOT/macos/Generated"
  -F "$SPARKLE" -framework Sparkle -Xlinker -rpath -Xlinker "$SPARKLE"
  -L "$ROOT/macos/Generated" -ltiny_ffi
  -framework CoreFoundation -framework CoreServices -framework IOKit -lobjc -liconv -lSystem -lc -lm)
# App sources the checks compile directly: logic only, no screens. The confirmation card and its tokens come along
# because `ConfirmDialog` builds the card it shows.
SOURCES=(
  "$ROOT/macos/Sources/Tiny/AppState.swift"
  "$ROOT/macos/Sources/Tiny/FolderScope.swift"
  "$ROOT/macos/Sources/Tiny/CleanPageEngine.swift"
  "$ROOT/macos/Sources/Tiny/AppStateFolderScope.swift"
  "$ROOT/macos/Sources/Tiny/RunningScans.swift"
  "$ROOT/macos/Sources/Tiny/WaitingStates.swift"
  "$ROOT/macos/Sources/Tiny/SidebarJobs.swift"
  "$ROOT/macos/Sources/Tiny/AppStateJobs.swift"
  "$ROOT/macos/Sources/Tiny/CaskModels.swift"
  "$ROOT/macos/Sources/Tiny/AppReleases.swift"
  "$ROOT/macos/Sources/Tiny/ElectronFeed.swift"
  "$ROOT/macos/Sources/Tiny/ElectronAppUpdate.swift"
  "$ROOT/macos/Sources/Tiny/AppReleasesState.swift"
  "$ROOT/macos/Sources/Tiny/CaskEngine.swift"
  "$ROOT/macos/Sources/Tiny/CaskState.swift"
  "$ROOT/macos/Sources/Tiny/CaskStateCopy.swift"
  "$ROOT/macos/Sources/Tiny/UpdateCheckSchedule.swift"
  "$ROOT/macos/Sources/Tiny/AppUpdatesJob.swift"
  "$ROOT/macos/Sources/Tiny/CaskMapping.swift"
  "$ROOT/macos/Sources/Tiny/CaskEngineAdapter.swift"
  "$ROOT/macos/Sources/Tiny/AppUpdater.swift"
  "$ROOT/macos/Sources/Tiny/DevBuildLabel.swift"
  "$ROOT/macos/Sources/Tiny/UpdateMark.swift"
  "$ROOT/macos/Sources/Tiny/CleanStatsReporter.swift"
  "$ROOT/macos/Sources/Tiny/UsageSharing.swift"
  "$ROOT/macos/Sources/Tiny/GitHubStar.swift"
  "$ROOT/macos/Sources/Tiny/AppGroups.swift"
  "$ROOT/macos/Sources/Tiny/IconArtwork.swift"
  "$ROOT/macos/Sources/Tiny/OverviewRanking.swift"
  "$ROOT/macos/Sources/Tiny/ResourceFormat.swift"
  "$ROOT/macos/Sources/Tiny/Severity.swift"
  "$ROOT/macos/Sources/Tiny/ResourceHistory.swift"
  "$ROOT/macos/Sources/Tiny/MachineRecord.swift"
  "$ROOT/macos/Sources/Tiny/AgentSessions.swift"
  "$ROOT/macos/Sources/Tiny/UnseenClaudeCheck.swift"
  "$ROOT/macos/Sources/Tiny/AgentSessionCost.swift"
  "$ROOT/macos/Sources/Tiny/AgentLimits.swift"
  "$ROOT/macos/Sources/Tiny/ClaudeLimitsTap.swift"
  "$ROOT/macos/Sources/Tiny/ClaudeUsage.swift"
  "$ROOT/macos/Sources/Tiny/ClaudeLimitsSetup.swift"
  "$ROOT/macos/Sources/Tiny/ClaudeLimitsSwitch.swift"
  "$ROOT/macos/Sources/Tiny/BatteryReading.swift"
  "$ROOT/macos/Sources/Tiny/PowerHolds.swift"
  "$ROOT/macos/Sources/Tiny/KeptAwake.swift"
  "$ROOT/macos/Sources/Tiny/ProcessEnergy.swift"
  "$ROOT/macos/Sources/Tiny/ProcessEnergyReader.swift"
  "$ROOT/macos/Sources/Tiny/BatteryPage.swift"
  "$ROOT/macos/Sources/Tiny/BatteryAppRows.swift"
  "$ROOT/macos/Sources/Tiny/BatteryEnergy.swift"
  "$ROOT/macos/Sources/Tiny/MachineRecorder.swift"
  "$ROOT/macos/Sources/Tiny/LaunchAtLogin.swift"
  "$ROOT/macos/Sources/Tiny/AppSettings.swift"
  "$ROOT/macos/Sources/Tiny/GlobalShortcut.swift"
  "$ROOT/macos/Sources/Tiny/ScheduledScan.swift"
  "$ROOT/macos/Sources/Tiny/ScheduledClean.swift"
  "$ROOT/macos/Sources/Tiny/ScheduledCleanSwitch.swift"
  "$ROOT/macos/Sources/Tiny/LowSpace.swift"
  "$ROOT/macos/Sources/Tiny/LowSpaceCleanSwitch.swift"
  "$ROOT/macos/Sources/Tiny/LowSpaceInvite.swift"
  "$ROOT/macos/Sources/Tiny/LowSpaceWatch.swift"
  "$ROOT/macos/Sources/Tiny/KeepAwake.swift"
  "$ROOT/macos/Sources/Tiny/SettingsSections.swift"
  "$ROOT/macos/Sources/Tiny/SceneSurfaces.swift"
  "$ROOT/macos/Sources/Tiny/DockPresence.swift"
  "$ROOT/macos/Sources/Tiny/LaunchPresentation.swift"
  "$ROOT/macos/Sources/Tiny/WindowAppearance.swift"
  "$ROOT/macos/Sources/Tiny/MenuBarCloseNotice.swift"
  "$ROOT/macos/Sources/Tiny/AppStateResources.swift"
  "$ROOT/macos/Sources/Tiny/AppStateSidebar.swift"
  "$ROOT/macos/Sources/Tiny/SidebarFound.swift"
  "$ROOT/macos/Sources/Tiny/KeptList.swift"
  "$ROOT/macos/Sources/Tiny/FilesMoved.swift"
  "$ROOT/macos/Sources/Tiny/LastScanLook.swift"
  "$ROOT/macos/Sources/Tiny/AppStateBattery.swift"
  "$ROOT/macos/Sources/Tiny/MenuBarPopoverModel.swift"
  "$ROOT/macos/Sources/Tiny/MenuBarReadingsModel.swift"
  "$ROOT/macos/Sources/Tiny/MenuBarReadingValue.swift"
  "$ROOT/macos/Sources/Tiny/MenuBarReadingsSource.swift"
  "$ROOT/macos/Sources/Tiny/MenuBarReorderModel.swift"
  "$ROOT/macos/Sources/Tiny/MenuBarPopoverFrameModel.swift"
  "$ROOT/macos/Sources/Tiny/MenuBarPopoverPickModel.swift"
  "$ROOT/macos/Sources/Tiny/MenuBarPopoverSearchModel.swift"
  "$ROOT/macos/Sources/Tiny/MenuBarMenu.swift"
  "$ROOT/macos/Sources/Tiny/MenuBarGlyph.swift"
  "$ROOT/macos/Sources/Tiny/MenuBarItemState.swift"
  "$ROOT/macos/Sources/Tiny/MenuBarItemImage.swift"
  "$ROOT/macos/Sources/Tiny/LookLinePaths.swift"
  "$ROOT/macos/Sources/Tiny/StatsGlyphs.swift"
  "$ROOT/macos/Sources/Tiny/LogoMark.swift"
  "$ROOT/macos/Sources/Tiny/AgentsPageModel.swift"
  "$ROOT/macos/Sources/Tiny/AppCatalog.swift"
  "$ROOT/macos/Sources/Tiny/ProcessActions.swift"
  "$ROOT/macos/Sources/Tiny/AppQuit.swift"
  "$ROOT/macos/Sources/Tiny/AppQuitControl.swift"
  "$ROOT/macos/Sources/Tiny/SmartCleanHeldQuit.swift"
  "$ROOT/macos/Sources/Tiny/SmartCleanHeldCaches.swift"
  "$ROOT/macos/Sources/Tiny/FoundMore.swift"
  "$ROOT/macos/Sources/Tiny/CleanHighlight.swift"
  "$ROOT/macos/Sources/Tiny/FoundFill.swift"
  "$ROOT/macos/Sources/Tiny/SmartCleanNextStep.swift"
  "$ROOT/macos/Sources/Tiny/TrashTile.swift"
  "$ROOT/macos/Sources/Tiny/BoardFlight.swift"
  "$ROOT/macos/Sources/Tiny/SmartCleanScanList.swift"
  "$ROOT/macos/Sources/Tiny/SmartCleanRunList.swift"
  "$ROOT/macos/Sources/Tiny/SandboxAndWebCaches.swift"
  "$ROOT/macos/Sources/Tiny/SmartCleanLockedCaches.swift"
  "$ROOT/macos/Sources/Tiny/AlertLevelEntry.swift"
  "$ROOT/macos/Sources/Tiny/PortsModel.swift"
  "$ROOT/macos/Sources/Tiny/PermissionCopy.swift"
  "$ROOT/macos/Sources/Tiny/PermissionState.swift"
  "$ROOT/macos/Sources/Tiny/AppRelaunch.swift"
  "$ROOT/macos/Sources/Tiny/ProblemReport.swift"
  "$ROOT/macos/Sources/Tiny/SettingsSupport.swift"
  "$ROOT/macos/Sources/Tiny/ConfirmDialog.swift"
  "$ROOT/macos/Sources/Tiny/BoardFinderButton.swift"
  "$ROOT/macos/Sources/Tiny/ConfirmDialogCard.swift"
  "$ROOT/macos/Sources/Tiny/CutText.swift"
  "$ROOT/macos/Sources/Tiny/HandCursor.swift"
  "$ROOT/macos/Sources/Tiny/Theme.swift"
  "$ROOT/macos/Sources/Tiny/WindowPolicy.swift"
  "$ROOT/macos/Sources/Tiny/OverviewDashboardModel.swift"
  "$ROOT/macos/Sources/Tiny/LookSurface.swift"
  "$ROOT/macos/Sources/Tiny/LookMaterial.swift"
  "$ROOT/macos/Sources/Tiny/TypeScale.swift"
  "$ROOT/macos/Sources/Tiny/Palette.swift"
  "$ROOT/macos/Sources/Tiny/SeverityViews.swift"
  "$ROOT/macos/Sources/Tiny/InFlightMarker.swift"
  "$ROOT/macos/Sources/Tiny/CleanState.swift"
  "$ROOT/macos/Sources/Tiny/CleanScanQueue.swift"
  "$ROOT/macos/Sources/Tiny/CleanCategoryRules.swift"
  "$ROOT/macos/Sources/Tiny/CleanPreviewReadings.swift"
  "$ROOT/macos/Sources/Tiny/CleanLastScan.swift"
  "$ROOT/macos/Sources/Tiny/CleanProtectionState.swift"
  "$ROOT/macos/Sources/Tiny/CleanCopy.swift"
  "$ROOT/macos/Sources/Tiny/CleanStageCopy.swift"
  "$ROOT/macos/Sources/Tiny/CleanOutcome.swift"
  "$ROOT/macos/Sources/Tiny/CleanReviewPresentation.swift"
  "$ROOT/macos/Sources/Tiny/CleanHeroCopy.swift"
  "$ROOT/macos/Sources/Tiny/CleanRunOutcome.swift"
  "$ROOT/macos/Sources/Tiny/CleanRunFailures.swift"
  "$ROOT/macos/Sources/Tiny/CleanRunReport.swift"
  "$ROOT/macos/Sources/Tiny/CleanSectionSelection.swift"
  "$ROOT/macos/Sources/Tiny/CleanCatalog.swift"
  "$ROOT/macos/Sources/Tiny/CleanModelNames.swift"
  "$ROOT/macos/Sources/Tiny/CleanCardModel.swift"
  "$ROOT/macos/Sources/Tiny/CleanRowModel.swift"
  "$ROOT/macos/Sources/Tiny/SmartCleanModel.swift"
  "$ROOT/macos/Sources/Tiny/SmartCleanRefreshModel.swift"
  "$ROOT/macos/Sources/Tiny/SmartCleanCards.swift"
  "$ROOT/macos/Sources/Tiny/SmartCleanManual.swift"
  "$ROOT/macos/Sources/Tiny/CleanReviewPanesModel.swift"
  "$ROOT/macos/Sources/Tiny/CleanReviewPanelModel.swift"
  "$ROOT/macos/Sources/Tiny/CleanReviewPanelCopy.swift"
  "$ROOT/macos/Sources/Tiny/CleanReviewPanelKeep.swift"
  "$ROOT/macos/Sources/Tiny/CleanReviewIcon.swift"
  "$ROOT/macos/Sources/Tiny/FilePicture.swift"
  "$ROOT/macos/Sources/Tiny/SmartCleanReviewFlow.swift"
  "$ROOT/macos/Sources/Tiny/StatsDetailPanelLayout.swift"
  "$ROOT/macos/Sources/Tiny/DetailPanelOutsideClick.swift"
  "$ROOT/macos/Sources/Tiny/BackgroundMouseMoves.swift"
  "$ROOT/macos/Sources/Tiny/CleanDoneModel.swift"
  "$ROOT/macos/Sources/Tiny/CleanRoundRing.swift"
  "$ROOT/macos/Sources/Tiny/CleanRunMeter.swift"
  "$ROOT/macos/Sources/Tiny/SmartCleanRefreshRunModel.swift"
  "$ROOT/macos/Sources/Tiny/CleanScopeReading.swift"
  "$ROOT/macos/Sources/Tiny/CleanScopeScan.swift"
  "$ROOT/macos/Sources/Tiny/CleanScopeSelection.swift"
  "$ROOT/macos/Sources/Tiny/CleanConsentGuard.swift"
  "$ROOT/macos/Sources/Tiny/CleanHeadroom.swift"
  "$ROOT/macos/Sources/Tiny/LeftoversModel.swift"
  "$ROOT/macos/Sources/Tiny/CleanXcodePresence.swift"
  "$ROOT/macos/Sources/Tiny/CleanOpenAppName.swift"
  "$ROOT/macos/Sources/Tiny/CleanCardsNavigation.swift"
  "$ROOT/macos/Sources/Tiny/NavigationSections.swift"
  "$ROOT/macos/Sources/Tiny/StatsPagesSwitch.swift"
  # Look v2 blocks A
  "$ROOT/macos/Sources/Tiny/LookToolbarModel.swift"
  "$ROOT/macos/Sources/Tiny/NewLookPage.swift"
  "$ROOT/macos/Sources/Tiny/LookRange.swift"
  "$ROOT/macos/Sources/Tiny/LookLine.swift"
  "$ROOT/macos/Sources/Tiny/LookBreakdown.swift"
  "$ROOT/macos/Sources/Tiny/LookRowOrder.swift"
  "$ROOT/macos/Sources/Tiny/LookOverviewModel.swift"
  "$ROOT/macos/Sources/Tiny/LookTableRows.swift"
  "$ROOT/macos/Sources/Tiny/LookProcessTableWords.swift"
  "$ROOT/macos/Sources/Tiny/LookKeyboard.swift"
  "$ROOT/macos/Sources/Tiny/LookDayRecord.swift"
  "$ROOT/macos/Sources/Tiny/LookStorageSplit.swift"
  "$ROOT/macos/Sources/Tiny/LookToolRun.swift"
  "$ROOT/macos/Sources/Tiny/LookMemoryModel.swift"
  "$ROOT/macos/Sources/Tiny/LookCPUModel.swift"
  "$ROOT/macos/Sources/Tiny/LookAppsModel.swift"
  "$ROOT/macos/Sources/Tiny/AppHistory.swift"
  "$ROOT/macos/Sources/Tiny/AppHistoryDetail.swift"
  "$ROOT/macos/Sources/Tiny/AppHistoryKeeper.swift"
  "$ROOT/macos/Sources/Tiny/CulpritRecord.swift"
  "$ROOT/macos/Sources/Tiny/DiskRecord.swift"
  "$ROOT/macos/Sources/Tiny/AppStateStatsRecording.swift"
  "$ROOT/macos/Sources/Tiny/BatteryHealth.swift"
  "$ROOT/macos/Sources/Tiny/ThermalState.swift"
  "$ROOT/macos/Sources/Tiny/SessionBranch.swift"
  "$ROOT/macos/Sources/Tiny/OverCoreStreaks.swift"
  "$ROOT/macos/Sources/Tiny/EndedSessions.swift"
  "$ROOT/macos/Sources/Tiny/LimitHistory.swift"
  "$ROOT/macos/Sources/Tiny/LimitHistoryRecorder.swift"
  "$ROOT/macos/Sources/Tiny/StatsFacts.swift"
  "$ROOT/macos/Sources/Tiny/AppStateStatsFacts.swift"
  "$ROOT/macos/Sources/Tiny/Alerts.swift"
  "$ROOT/macos/Sources/Tiny/MenuBarToast.swift"
  "$ROOT/macos/Sources/Tiny/MenuBarToastPopover.swift"
  "$ROOT/macos/Sources/Tiny/AlertEpisodes.swift"
  "$ROOT/macos/Sources/Tiny/RunOutRule.swift"
  "$ROOT/macos/Sources/Tiny/Notifier.swift"
  "$ROOT/macos/Sources/Tiny/AlertMonitor.swift"
  "$ROOT/macos/Sources/Tiny/AppStateAlerts.swift"
  "$ROOT/macos/Sources/Tiny/ChangeArrow.swift"
  "$ROOT/macos/Sources/Tiny/VerdictContent.swift"
  "$ROOT/macos/Sources/Tiny/StatsCategories.swift"
  "$ROOT/macos/Sources/Tiny/PopoverContentModel.swift"
  "$ROOT/macos/Sources/Tiny/AttentionRules.swift"
  "$ROOT/macos/Sources/Tiny/ActiveWarnings.swift"
  "$ROOT/macos/Sources/Tiny/CoreClusters.swift"
  "$ROOT/macos/Sources/Tiny/OverviewReadings.swift"
  "$ROOT/macos/Sources/Tiny/OverviewNetworkBattery.swift"
  "$ROOT/macos/Sources/Tiny/OverviewAgentsModel.swift"
  "$ROOT/macos/Sources/Tiny/OverviewReadingPopover.swift"
  "$ROOT/macos/Sources/Tiny/OverviewBoardModel.swift"
  "$ROOT/macos/Sources/Tiny/AppStateOverview.swift"
  "$ROOT/macos/Sources/Tiny/StatsOpenRequest.swift"
  "$ROOT/macos/Sources/Tiny/SearchIndex.swift"
  "$ROOT/macos/Sources/Tiny/SearchWords.swift"
  "$ROOT/macos/Sources/Tiny/SearchCommands.swift"
  "$ROOT/macos/Sources/Tiny/SearchGoal.swift"
  "$ROOT/macos/Sources/Tiny/SpaceGoal.swift"
  "$ROOT/macos/Sources/Tiny/AppStateSearchCommands.swift"
  "$ROOT/macos/Sources/Tiny/SearchSelection.swift"
  "$ROOT/macos/Sources/Tiny/AppStateSearch.swift"
  "$ROOT/macos/Sources/Tiny/SearchSampleData.swift"
  "$ROOT/macos/Sources/Tiny/RAMCardsModel.swift"
  "$ROOT/macos/Sources/Tiny/StatsDetailPanelModel.swift"
  "$ROOT/macos/Sources/Tiny/ProcessKind.swift"
  "$ROOT/macos/Sources/Tiny/ProcessKindGroups.swift"
  "$ROOT/macos/Sources/Tiny/CPUScale.swift"
  "$ROOT/macos/Sources/Tiny/ProcessDetailClustersModel.swift"
  "$ROOT/macos/Sources/Tiny/DropToQuitModel.swift"
  "$ROOT/macos/Sources/Tiny/AppStateDetailPanel.swift"
  "$ROOT/macos/Sources/Tiny/Finder.swift"
  "$ROOT/macos/Sources/Tiny/ResourceActions.swift"
  "$ROOT/macos/Sources/Tiny/RAMGroupActions.swift"
  "$ROOT/macos/Sources/Tiny/AppStateCPUSuspects.swift"
  "$ROOT/macos/Sources/Tiny/AgentIdleTracker.swift"
  "$ROOT/macos/Sources/Tiny/AgentsEnd.swift"
  "$ROOT/macos/Sources/Tiny/AgentsLimitModel.swift"
  "$ROOT/macos/Sources/Tiny/AgentsBoardModel.swift"
  "$ROOT/macos/Sources/Tiny/AgentsDetailPanelModel.swift"
  "$ROOT/macos/Sources/Tiny/AppStateAgentsBoard.swift"
  "$ROOT/macos/Sources/Tiny/AgentWorktreesModel.swift"
  "$ROOT/macos/Sources/Tiny/AgentWorktreesState.swift"
  "$ROOT/macos/Sources/Tiny/AgentWorktreesMoveCopy.swift"
  "$ROOT/macos/Sources/Tiny/CleanCardsAdapter.swift"
  "$ROOT/macos/Sources/Tiny/CleanCardsConfirmation.swift"
  "$ROOT/macos/Sources/Tiny/CleanCardsOperations.swift"
  "$ROOT/macos/Sources/Tiny/StorageState.swift"
  "$ROOT/macos/Sources/Tiny/LargeFilesModel.swift"
  "$ROOT/macos/Sources/Tiny/LargeFilesState.swift"
  "$ROOT/macos/Sources/Tiny/LargeFilesRunReport.swift"
  "$ROOT/macos/Sources/Tiny/LargeFilesDetailsModel.swift"
  "$ROOT/macos/Sources/Tiny/LargeFilesElsewhere.swift"
  "$ROOT/macos/Sources/Tiny/LargeFilesCopies.swift"
  "$ROOT/macos/Sources/Tiny/StorageDial.swift"
  "$ROOT/macos/Sources/Tiny/StorageRows.swift"
  "$ROOT/macos/Sources/Tiny/LookStorageModel.swift"
  "$ROOT/macos/Sources/Tiny/DiskBreakdownState.swift"
  "$ROOT/macos/Sources/Tiny/DiskBreakdownStore.swift"
  "$ROOT/macos/Sources/Tiny/BoardDiskBar.swift"
  "$ROOT/macos/Sources/Tiny/DiskGrowth.swift"
  "$ROOT/macos/Sources/Tiny/DiskGrowthHistory.swift"
  "$ROOT/macos/Sources/Tiny/DiskMeasureSchedule.swift"
  "$ROOT/macos/Sources/Tiny/LookDiskBreakdown.swift"
  "$ROOT/macos/Sources/Tiny/StorageLevels.swift"
  "$ROOT/macos/Sources/Tiny/AppStateStorageLevels.swift"
  "$ROOT/macos/Sources/Tiny/ListKitModel.swift"
  "$ROOT/macos/Sources/Tiny/StatsTableModel.swift"
  "$ROOT/macos/Sources/Tiny/ResourceTable.swift"
  "$ROOT/macos/Sources/Tiny/BatteryStatsScreenModel.swift"
  "$ROOT/macos/Sources/Tiny/MachineChartModel.swift"
  "$ROOT/macos/Sources/Tiny/UninstallCopy.swift"
  "$ROOT/macos/Sources/Tiny/UninstallState.swift"
  "$ROOT/macos/Sources/Tiny/LeftoversState.swift"
  "$ROOT/macos/Sources/Tiny/AppsTableModel.swift"
  "$ROOT/macos/Sources/Tiny/HeroFigures.swift"
  # Look v2 blocks B: the stepped bar's parts, the ring hub's states, and the arc that
  # turns for work that measures nothing
  "$ROOT/macos/Sources/Tiny/LookSteps.swift"
  "$ROOT/macos/Sources/Tiny/LookRingHub.swift"
  "$ROOT/macos/Sources/Tiny/LookTurningArc.swift"
  # End of look v2 blocks B
  # Look v2 broom shape and screen symbol glyph
  "$ROOT/macos/Sources/Tiny/BroomGlyph.swift"
  "$ROOT/macos/Sources/Tiny/SymbolGlyph.swift"
  # End of look v2 broom
  # Look v2 region agents
  "$ROOT/macos/Sources/Tiny/LookAgentsModel.swift"
  # End of look v2 region agents
  # Look v2 region cpu-memory-network: the toolbar status, Network's figures and the lane axis
  "$ROOT/macos/Sources/Tiny/LookRegionStatus.swift"
  # End of look v2 region cpu-memory-network
  # Look v2 region smartClean: the hero's one ticked set, the sort, the status, the run's card, Done's before/after
  "$ROOT/macos/Sources/Tiny/LookSmartCleanModel.swift"
  # End of look v2 region smartClean
  # Look v2 region overview
  "$ROOT/macos/Sources/Tiny/LookOverviewStatus.swift"
  # Look v2 region pages: each Smart Clean group's symbol, Cleanup's rows read it
  "$ROOT/macos/Sources/Tiny/SmartCleanGroupSymbol.swift"
  # End of look v2 region pages
  # End of look v2 region overview
  # Look v2 region storage: the folder hues, the capacity bar's parts, the column order and the status
  "$ROOT/macos/Sources/Tiny/LookStorageFolders.swift"
  # End of look v2 region storage
  # Look v2 region settings: the sections' arrow keys
  "$ROOT/macos/Sources/Tiny/LookSettingsPanes.swift"
  # End of look v2 region settings
  # Look v2 region large-files: the filters, the toolbar status and the floating notice's words
  "$ROOT/macos/Sources/Tiny/LargeFilesFilter.swift"
  "$ROOT/macos/Sources/Tiny/LargeFilesWider.swift"
  "$ROOT/macos/Sources/Tiny/LargeFilesPageStatus.swift"
  # Large Files' hub while the page has no list: each state's ring, words, actions and foot
  "$ROOT/macos/Sources/Tiny/LookLargeFilesHubModel.swift"
  "$ROOT/macos/Sources/Tiny/BoardToolSheetModel.swift"
  "$ROOT/macos/Sources/Tiny/BoardLargeFilesSheet.swift"
  "$ROOT/macos/Sources/Tiny/BoardDuplicatesSheet.swift"
  "$ROOT/macos/Sources/Tiny/BoardProjectsSheet.swift"
  "$ROOT/macos/Sources/Tiny/BoardDockerSheet.swift"
  "$ROOT/macos/Sources/Tiny/BoardBrowsersSheet.swift"
  "$ROOT/macos/Sources/Tiny/BoardApplicationsSheet.swift"
  "$ROOT/macos/Sources/Tiny/BoardLoginItemsSheet.swift"
  "$ROOT/macos/Sources/Tiny/BoardProcessesSheet.swift"
  "$ROOT/macos/Sources/Tiny/LookKindChipsRows.swift"
  # End of look v2 region large-files
  # Look v2 region browsers: the page's model, ticks, words and Clean
  "$ROOT/macos/Sources/Tiny/BrowsersEngine.swift"
  "$ROOT/macos/Sources/Tiny/BrowsersModel.swift"
  "$ROOT/macos/Sources/Tiny/BrowsersTableModel.swift"
  "$ROOT/macos/Sources/Tiny/BrowsersCopy.swift"
  "$ROOT/macos/Sources/Tiny/PageCleanRun.swift"
  "$ROOT/macos/Sources/Tiny/BrowsersState.swift"
  # Look v2 region projects: the page's switch, model and state
  "$ROOT/macos/Sources/Tiny/DockerPageSwitch.swift"
  "$ROOT/macos/Sources/Tiny/CleanChoices.swift"
  "$ROOT/macos/Sources/Tiny/AlertTuning.swift"
  "$ROOT/macos/Sources/Tiny/ProcessOrder.swift"
  "$ROOT/macos/Sources/Tiny/SizeUnit.swift"
  "$ROOT/macos/Sources/Tiny/ProjectFolders.swift"
  "$ROOT/macos/Sources/Tiny/SettingsSearch.swift"
  "$ROOT/macos/Sources/Tiny/SettingsFile.swift"
  "$ROOT/macos/Sources/Tiny/SmartCleanBuildOutput.swift"
  # The unreleased features' switches the Develop menu turns off and on
  "$ROOT/macos/Sources/Tiny/DevFlags.swift"
  "$ROOT/macos/Sources/Tiny/EmptyTrashStep.swift"
  "$ROOT/macos/Sources/Tiny/SmartCleanPutBack.swift"
  "$ROOT/macos/Sources/Tiny/DeleteForGood.swift"
  "$ROOT/macos/Sources/Tiny/MainWindowTab.swift"
  "$ROOT/macos/Sources/Tiny/SettingsRoute.swift"
  "$ROOT/macos/Sources/Tiny/GuidedClean.swift"
  "$ROOT/macos/Sources/Tiny/WhatsNew.swift"
  # The widget board: its switch, geometry and tiles' content (spec 2026-12-13-widget-board)
  "$ROOT/macos/Sources/Tiny/BoardLayout.swift"
  "$ROOT/macos/Sources/Tiny/BoardTileModel.swift"
  "$ROOT/macos/Sources/Tiny/BoardTileMarks.swift"
  "$ROOT/macos/Sources/Tiny/AgentsSheetModel.swift"
  "$ROOT/macos/Sources/Tiny/BoardStrips.swift"
  "$ROOT/macos/Sources/Tiny/BoardPages.swift"
  "$ROOT/macos/Sources/Tiny/BoardMonitor.swift"
  "$ROOT/macos/Sources/Tiny/GrainLayout.swift"
  "$ROOT/macos/Sources/Tiny/BoardMonitorDetails.swift"
  "$ROOT/macos/Sources/Tiny/BoardGrid.swift"
  "$ROOT/macos/Sources/Tiny/LoadingShapes.swift"
  "$ROOT/macos/Sources/Tiny/BoardRunning.swift"
  "$ROOT/macos/Sources/Tiny/BoardArrangement.swift"
  "$ROOT/macos/Sources/Tiny/BoardFocusMove.swift"
  "$ROOT/macos/Sources/Tiny/ClickFocus.swift"
  "$ROOT/macos/Sources/Tiny/BoardPopoverModel.swift"
  "$ROOT/macos/Sources/Tiny/BoardSessionPopoverModel.swift"
  "$ROOT/macos/Sources/Tiny/BoardDiskSheetModel.swift"
  "$ROOT/macos/Sources/Tiny/BoardReviewSummary.swift"
  "$ROOT/macos/Sources/Tiny/BoardReviewModel.swift"
  "$ROOT/macos/Sources/Tiny/BoardReviewItems.swift"
  "$ROOT/macos/Sources/Tiny/BoardReviewColumns.swift"
  "$ROOT/macos/Sources/Tiny/BoardResultDisk.swift"
  "$ROOT/macos/Sources/Tiny/BoardToolScan.swift"
  "$ROOT/macos/Sources/Tiny/BoardResultModel.swift"
  "$ROOT/macos/Sources/Tiny/AppStateBoard.swift"
  "$ROOT/macos/Sources/Tiny/AppStateEmptyTrash.swift"
  "$ROOT/macos/Sources/Tiny/ScanEverything.swift"
  "$ROOT/macos/Sources/Tiny/AppStateEverything.swift"
  "$ROOT/macos/Sources/Tiny/BoardReason.swift"
  # The menu bar popover as a small board (spec 2026-12-14-menubar-board)
  "$ROOT/macos/Sources/Tiny/MenuBarBoardModel.swift"
  "$ROOT/macos/Sources/Tiny/DockerModel.swift"
  "$ROOT/macos/Sources/Tiny/DockerState.swift"
  "$ROOT/macos/Sources/Tiny/DockerFixture.swift"
  "$ROOT/macos/Sources/Tiny/ProjectsPageSwitch.swift"
  "$ROOT/macos/Sources/Tiny/ProjectsModel.swift"
  "$ROOT/macos/Sources/Tiny/ProjectsState.swift"
  "$ROOT/macos/Sources/Tiny/ProjectsCleanCopy.swift"
  "$ROOT/macos/Sources/Tiny/CleanHistory.swift"
  "$ROOT/macos/Sources/Tiny/InterruptedRuns.swift"
  # End of look v2 region projects
  # Open tabs and whole-browser usage
  "$ROOT/macos/Sources/Tiny/BrowserTabSource.swift"
  "$ROOT/macos/Sources/Tiny/BrowserTabScripts.swift"
  "$ROOT/macos/Sources/Tiny/BrowserTabsState.swift"
  "$ROOT/macos/Sources/Tiny/BrowserInstallPaths.swift"
  # End of look v2 region browsers
  # Login Items: the switch, the rows and groups, the page's words and state
  "$ROOT/macos/Sources/Tiny/LoginItemsCopy.swift"
  "$ROOT/macos/Sources/Tiny/ReadableName.swift"
  "$ROOT/macos/Sources/Tiny/LoginItemsModel.swift"
  "$ROOT/macos/Sources/Tiny/LoginItemsState.swift"
  # End of Login Items
  # Duplicates: the switch, the kinds, the figures and words, the page's state
  "$ROOT/macos/Sources/Tiny/DuplicatesModel.swift"
  "$ROOT/macos/Sources/Tiny/DuplicatesState.swift"
  # End of Duplicates
  # Scan-prep heroes: what each hub draws before and during a scan, the hero's ring and Browsers' hub
  "$ROOT/macos/Sources/Tiny/ScanHeroModel.swift"
  "$ROOT/macos/Sources/Tiny/LookScanHero.swift"
  "$ROOT/macos/Sources/Tiny/LookBrowsersHubModel.swift"
  # End of scan-prep heroes
)
"${SWIFTC[@]}" "$BIN"/TinyEngine.build/*.o "${SOURCES[@]}" \
  "$ROOT/macos/Tests/TinyEngineTests/EngineTests.swift" \
  "$ROOT/macos/Tests/TinyTests/FakeCaskEngine.swift" \
  "$ROOT/macos/Tests/TinyTests/CaskTests.swift" \
  "$ROOT/macos/Tests/TinyTests/AppReleasesTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ElectronAppUpdateTests.swift" \
  "$ROOT/macos/Tests/TinyTests/AppUpdatesTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CaskAdapterTests.swift" \
  "$ROOT/macos/Tests/TinyTests/AppsTabsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ProcessStateTests.swift" \
  "$ROOT/macos/Tests/TinyTests/AppGroupTests.swift" \
  "$ROOT/macos/Tests/TinyTests/IconArtworkTests.swift" \
  "$ROOT/macos/Tests/TinyTests/OverviewRankingTests.swift" \
  "$ROOT/macos/Tests/TinyTests/WindowPolicyTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ResourceFormatTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ResourceHistoryTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SamplingReaderTests.swift" \
  "$ROOT/macos/Tests/TinyTests/MenuBarPopoverTests.swift" \
  "$ROOT/macos/Tests/TinyTests/MenuBarPopoverFrameTests.swift" \
  "$ROOT/macos/Tests/TinyTests/MenuBarPopoverActTests.swift" \
  "$ROOT/macos/Tests/TinyTests/MenuBarPopoverSearchTests.swift" \
  "$ROOT/macos/Tests/TinyTests/MachineRecordTests.swift" \
  "$ROOT/macos/Tests/TinyTests/AgentSessionTests.swift" \
  "$ROOT/macos/Tests/TinyTests/AgentLimitTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ClaudeUsageTests.swift" \
  "$ROOT/macos/Tests/TinyTests/AgentsPageTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BatteryTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BatteryPageTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SeverityTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ActionTests.swift" \
  "$ROOT/macos/Tests/TinyTests/UpdaterTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanRemovalTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanOneButtonTests.swift" \
  "$ROOT/macos/Tests/TinyTests/FakeCleanEngine.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanReviewTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanProtectionTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanLastScanTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanStageTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanHeroCopyTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanRunOutcomeTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SmartCleanRefreshRunTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanSectionSelectionTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanCatalogTests.swift" \
  "$ROOT/macos/Tests/TinyTests/DefaultTicksTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanModelTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanCardModelTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanScopeTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanHeadroomTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanCardsAdapterTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanNavigationTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SidebarFoundTests.swift" \
  "$ROOT/macos/Tests/TinyTests/KeptListTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SmartCleanTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SmartCleanRefreshTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SmartCleanCardsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SmartCleanFigureRuleTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SmartCleanManualTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SmartCleanPhase2Tests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanReviewPanesTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanReviewPanelTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SmartCleanReviewFlowTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanIdleDaysTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanChoicesTests.swift" \
  "$ROOT/macos/Tests/TinyTests/DeeperSettingsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SettingsFileTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SettingsSearchTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanDoneTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanRunReportTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanRoundButtonTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ReadingHueTests.swift" \
  "$ROOT/macos/Tests/TinyTests/StorageTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LookStorageTests.swift" \
  "$ROOT/macos/Tests/TinyTests/DiskBreakdownTests.swift" \
  "$ROOT/macos/Tests/TinyTests/StorageMergeTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LargeFilesTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LargeFilesDetailsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LargeFilesElsewhereTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LargeFilesCopiesTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ParallelScansTests.swift" \
  "$ROOT/macos/Tests/TinyTests/WaitingStatesTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LargeFilesPageTests.swift" \
  "$ROOT/macos/Tests/TinyTests/FolderScopeTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BrowsersPageTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BrowsersTableHeroTests.swift" \
  "$ROOT/macos/Tests/TinyTests/DockerPageTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardTests.swift" \
  "$ROOT/macos/Tests/TinyTests/DevFlagsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardStripsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardPagesTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardGridTests.swift" \
  "$ROOT/macos/Tests/TinyTests/MonitorGrainsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LoadingShapesTests.swift" \
  "$ROOT/macos/Tests/TinyTests/AgentsSheetTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardEditTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardKeysTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardPopoverTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardSessionPopoverTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardDiskSheetTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardScanTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ScanEverythingTests.swift" \
  "$ROOT/macos/Tests/TinyTests/FilesMovedTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SmartCleanScanListTests.swift" \
  "$ROOT/macos/Tests/TinyTests/GuidedCleanTests.swift" \
  "$ROOT/macos/Tests/TinyTests/WhatsNewTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardReviewSummaryTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardReviewTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardReviewItemsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardResultTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardDesignTests.swift" \
  "$ROOT/macos/Tests/TinyTests/EmptyTrashStepTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SmartCleanPutBackTests.swift" \
  "$ROOT/macos/Tests/TinyTests/DeleteForGoodTests.swift" \
  "$ROOT/macos/Tests/TinyTests/TrashTileTests.swift" \
  "$ROOT/macos/Tests/TinyTests/EmptyTrashToolsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardReasonTests.swift" \
  "$ROOT/macos/Tests/TinyTests/MenuBarBoardTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ProjectsPageTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SmartCleanBuildOutputTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ProjectsWorktreeTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanHistoryTests.swift" \
  "$ROOT/macos/Tests/TinyTests/InterruptedRunsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ProjectsCleanCopyTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BrowserTabsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LoginItemsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/DuplicatesTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LookLargeFilesHubTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ScanHeroTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LargeFilesFilterTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LargeFilesWiderTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardLargeFilesSheetTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardDuplicatesSheetTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardProjectsSheetTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardDockerSheetTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardBrowsersSheetTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardApplicationsSheetTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LeftoversTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardLoginItemsSheetTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardProcessesSheetTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SidebarJobsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ListKitTests.swift" \
  "$ROOT/macos/Tests/TinyTests/StatsBlocksTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ResourceScreenTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BatteryScreenTests.swift" \
  "$ROOT/macos/Tests/TinyTests/StatsPagesSwitchTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LookBlocksTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LookV2BlocksTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BroomGlyphTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LookAgentsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LookRegionCPUMemoryNetworkTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LookSmartCleanTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LookOverviewStatusTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LookSettingsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/MainWindowTabTests.swift" \
  "$ROOT/macos/Tests/TinyTests/TypeScaleTests.swift" \
  "$ROOT/macos/Tests/TinyTests/NewLookTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LookOverviewTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LookRangeTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LookPagesTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LookProcessTableTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LookAppsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LookRealDataTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LookInteractionTests.swift" \
  "$ROOT/macos/Tests/TinyTests/AppHistoryTests.swift" \
  "$ROOT/macos/Tests/TinyTests/KeptAwakeTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CulpritRecordTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardDiskBarTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LastScanLookTests.swift" \
  "$ROOT/macos/Tests/TinyTests/DiskGrowthTests.swift" \
  "$ROOT/macos/Tests/TinyTests/DiskRecordTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ChangeArrowTests.swift" \
  "$ROOT/macos/Tests/TinyTests/PopoverContentTests.swift" \
  "$ROOT/macos/Tests/TinyTests/AttentionRulesTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ActiveWarningsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BatteryHealthTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SessionBranchTests.swift" \
  "$ROOT/macos/Tests/TinyTests/OverCoreStreaksTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LimitHistoryTests.swift" \
  "$ROOT/macos/Tests/TinyTests/OverviewBoardTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SearchIndexTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SearchCommandsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SpaceGoalTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CPUSuspectsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/StatsCategoriesTests.swift" \
  "$ROOT/macos/Tests/TinyTests/RAMCardsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/StatsDetailPanelTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ProcessKindGroupsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/DropToQuitTests.swift" \
  "$ROOT/macos/Tests/TinyTests/AppRelaunchTests.swift" \
  "$ROOT/macos/Tests/TinyTests/DetailPanelOutsideClickTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BackgroundMouseMovesTests.swift" \
  "$ROOT/macos/Tests/TinyTests/AgentsBoardTests.swift" \
  "$ROOT/macos/Tests/TinyTests/AgentWorktreesTests.swift" \
  "$ROOT/macos/Tests/TinyTests/AgentWorktreesMoveTests.swift" \
  "$ROOT/macos/Tests/TinyTests/StatsLandingTests.swift" \
  "$ROOT/macos/Tests/TinyTests/StatsPanelRulesTests.swift" \
  "$ROOT/macos/Tests/TinyTests/PermissionTests.swift" \
  "$ROOT/macos/Tests/TinyTests/PermissionWarningsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/AppSettingsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/CleanStatsReporterTests.swift" \
  "$ROOT/macos/Tests/TinyTests/UsageSharingTests.swift" \
  "$ROOT/macos/Tests/TinyTests/GitHubStarTests.swift" \
  "$ROOT/macos/Tests/TinyTests/AgentToolSwitchTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SettingsSectionsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/MonitorSettingsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/MenuBarReadingsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/MenuBarReorderTests.swift" \
  "$ROOT/macos/Tests/TinyTests/MenuBarItemImageTests.swift" \
  "$ROOT/macos/Tests/TinyTests/AlertsTests.swift" \
  "$ROOT/macos/Tests/TinyTests/MenuBarToastTests.swift" \
  "$ROOT/macos/Tests/TinyTests/MenuBarToastPopoverTests.swift" \
  "$ROOT/macos/Tests/TinyTests/GlobalShortcutTests.swift" \
  "$ROOT/macos/Tests/TinyTests/AlertLevelEntryTests.swift" \
  "$ROOT/macos/Tests/TinyTests/AppQuitControlTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SmartCleanHeldQuitTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SmartCleanHeldCachesTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SandboxAndWebCachesTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SmartCleanLockedCachesTests.swift" \
  "$ROOT/macos/Tests/TinyTests/FoundMoreTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ScheduledScanTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ScheduledCleanTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LowSpaceTests.swift" \
  "$ROOT/macos/Tests/TinyTests/KeepAwakeTests.swift" \
  "$ROOT/macos/Tests/TinyTests/RunOutAlertTests.swift" \
  "$ROOT/macos/Tests/TinyTests/LaunchPresentationTests.swift" \
  "$ROOT/macos/Tests/TinyTests/BoardGlassTests.swift" \
  "$ROOT/macos/Tests/TinyTests/ProblemReportTests.swift" \
  "$ROOT/macos/Tests/TinyTests/UninstallTests.swift" \
  "$ROOT/macos/Tests/TinyTests/AppsTableTests.swift" \
  "$ROOT/macos/Tests/TinyTests/SceneSurfaceTests.swift" \
  -o "$BIN/native-checks"
# The figures a check expects are written as "5.0 GB"; on a Mac set to Vietnam's region the app rightly writes "5,0 GB". CI's region, everywhere.
"$BIN/native-checks" -AppleLocale en_US
# Exercise real Sparkle startup with a bundle, without checking a feed or touching the dev app.
CHECK_APP="$UPDATER_CHECK_DIR/Updater Check.app"
mkdir -p "$CHECK_APP/Contents/MacOS" "$CHECK_APP/Contents/Frameworks"
cp "$BIN/native-checks" "$CHECK_APP/Contents/MacOS/native-checks"
ditto "$SPARKLE/Sparkle.framework" "$CHECK_APP/Contents/Frameworks/Sparkle.framework"
python3 - "$ROOT/macos/Resources/Updates.plist" "$CHECK_APP/Contents/Info.plist" <<'PY'
import plistlib, sys, uuid
with open(sys.argv[1], "rb") as file:
    config = plistlib.load(file)
info = dict(config, CFBundleIdentifier="com.mxrsv.tinysift.updater-check." + uuid.uuid4().hex,
            CFBundleName="Updater Check", CFBundleExecutable="native-checks", CFBundlePackageType="APPL",
            CFBundleVersion="1", CFBundleShortVersionString="0.1.0", LSMinimumSystemVersion="14.0",
            SUEnableAutomaticChecks=False, SUAllowsAutomaticUpdates=False, SUSendProfileInfo=False)
with open(sys.argv[2], "wb") as file:
    plistlib.dump(info, file)
PY
codesign --force --sign - "$CHECK_APP"
"$CHECK_APP/Contents/MacOS/native-checks" --updater-startup-check
if [ "$QUICK" = 1 ]; then
  [ "$NO_APP" = 0 ] || echo "NOTE: --no-app: the app itself was not compiled here"
  [ "$DEV_APP" = 0 ] || echo "PASS: the development build compiles, scenes included"
  echo "PASS: quick run; the packaged app and scene renders were skipped, run without --quick before the merge"
  exit 0
fi
fi
# Exercise the actual app's bundle layout and linker paths, not the native-checks binary.
TINY_UPDATE_FEED_URL= TINY_UPDATE_PUBLIC_KEY= TINY_VERSION=0.1.0 TINY_BUILD_NUMBER=1 \
  "$ROOT/scripts/build-native-app.sh"
PACKAGED_APP="$UPDATER_CHECK_DIR/TinySift Dev.app"
ditto "$ROOT/macos/.build/TinySift Dev.app" "$PACKAGED_APP"
codesign --verify --deep --strict "$PACKAGED_APP"
python3 - "$PACKAGED_APP/Contents/MacOS/Tiny" <<'PY'
import os, pathlib, subprocess, sys
binary = pathlib.Path(sys.argv[1])
environment = {key: value for key, value in os.environ.items() if not key.startswith("DYLD_")}
environment["DYLD_PRINT_LIBRARIES"] = "1"
result = subprocess.run([str(binary), "--smoke-test"], cwd=binary.parent,
                        env=environment, text=True, capture_output=True)
if result.returncode:
    sys.exit(result.stderr or result.stdout or "Packaged app failed to start")
framework = str(binary.parents[1] / "Frameworks/Sparkle.framework")
assert any(framework in line for line in result.stderr.splitlines()), "Sparkle was not loaded from the copied app bundle"
print(result.stdout.strip())
print("PASS: packaged app loads its own Sparkle framework outside the checkout")
PY
# Before any render, the scene check: every scene draws a surface the app reaches (a listed screen, the popover, a listed Settings
# section). Why: scenes of retired screens kept rendering green and were read as the app (spec 2026-12-05-snapshot-scenes-follow-app).
"$PACKAGED_APP/Contents/MacOS/Tiny" --check-scenes || { echo "FAIL: a scene draws a surface the app does not reach" >&2; exit 1; }
if [ "$NO_SCENES" = 1 ]; then echo "PASS: packaged app; the scene renders were skipped"; exit 0; fi
# Render every scene group off-screen: a scene that fails or overflows sideways fails the run.
# Each scene is its own process, so they render side by side, one per performance core unless TINY_SCENE_JOBS says otherwise.
source "$ROOT/scripts/scenes.sh"
SCENES=("${ALL_SCENES[@]}")
# A scene listed in two groups renders once: two renders of one name would write the same PNG at the same time.
UNIQUE_SCENES=()
while IFS= read -r scene; do UNIQUE_SCENES+=("$scene"); done < <(printf '%s\n' "${SCENES[@]}" | awk '!seen[$0]++')
SCENES=("${UNIQUE_SCENES[@]}")
if [ -n "$SCENE_FILTER" ]; then
  PICKED=()
  for scene in "${SCENES[@]}"; do [[ $scene =~ $SCENE_FILTER ]] && PICKED+=("$scene"); done
  [ "${#PICKED[@]}" -gt 0 ] || { echo "FAIL: no scene matches --scenes '$SCENE_FILTER'" >&2; exit 1; }
  SCENES=("${PICKED[@]}")
fi
SCENE_JOBS="${TINY_SCENE_JOBS:-$(sysctl -n hw.perflevel0.physicalcpu 2>/dev/null || sysctl -n hw.ncpu)}"
SCENE_TIMEOUT="${TINY_SCENE_TIMEOUT:-120}"
# The scene of each table (scripts/table-scenes.txt) draws it scrolling, with at least the rows that file lists (60 unless it says
# why not) and taller than its card: a list that fits renders green whether it can scroll or not.
python3 "$ROOT/scripts/render-scenes.py" \
  --binary "$PACKAGED_APP/Contents/MacOS/Tiny" \
  --out-dir "$UPDATER_CHECK_DIR" \
  --table-scenes "$ROOT/scripts/table-scenes.txt" \
  --jobs "$SCENE_JOBS" \
  --timeout "$SCENE_TIMEOUT" \
  "${SCENES[@]}" || RENDERS_FAILED=1
# TINY_SCENE_KEEP_DIR keeps a copy of the pictures, a failed run's included, before the temporary folder goes: CI uploads them so a
# reviewer can look at every scene without rendering locally. Each is a render, not the running app.
if [ -n "${TINY_SCENE_KEEP_DIR:-}" ]; then
  mkdir -p "$TINY_SCENE_KEEP_DIR"
  find "$UPDATER_CHECK_DIR" -maxdepth 1 -name '*.png' -exec cp {} "$TINY_SCENE_KEEP_DIR"/ \;
fi
[ -z "${RENDERS_FAILED:-}" ] || { echo "FAIL: scene renders (see the FAIL lines above)" >&2; exit 1; }
# No scene's picture shows a text cut off with "…", beyond the texts marked `mayCutOff()`, the app's own copy and the debt in
# scripts/scene-cut-text.txt. One process reads every picture back: renders that each started text recognition at once hung
# setting up its model cache (2026-12-12).
# TINY_SCENE_TEXT_CACHE, set by CI, reuses what it read in a byte-identical picture before; unset, every picture is read.
python3 "$ROOT/scripts/read-scene-text.py" --binary "$PACKAGED_APP/Contents/MacOS/Tiny" --folder "$UPDATER_CHECK_DIR" \
  --out "$UPDATER_CHECK_DIR/scene-text.txt" ${TINY_SCENE_TEXT_CACHE:+--cache "$TINY_SCENE_TEXT_CACHE"} ||
  { echo "FAIL: the scene pictures could not be read back for cut-off text" >&2; exit 1; }
python3 "$ROOT/scripts/check-scene-text.py" "$UPDATER_CHECK_DIR/scene-text.txt"
[ -z "$SCENE_FILTER" ] || { echo "PASS: ${#SCENES[@]} scenes matching '$SCENE_FILTER' render"; exit 0; }
echo "PASS: ${#SCENES[@]} scenes in ${#SCENE_GROUPS[@]} screen groups render (${SCENE_GROUPS[*]})"
