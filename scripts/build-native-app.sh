#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# --smoke-hooks compiles development-only checks (SmokeHooks.swift); the default build excludes them.
# Development builds also compile the --snapshot scenes and fixtures; --distribution and --canary leave them out.
# --canary is the maintainer's own everyday copy of the current checkout: `TinySift Canary.app` (com.mxrsv.tinysift.canary), beside the
# released app, with the switches of unreleased features on (TINY_UNRELEASED), no scenes or hooks, and no update feed.
SMOKE_FLAGS=()
DISTRIBUTION=0
CANARY=0
if [ "$#" -gt 1 ]; then printf 'Pass only one build mode.\n' >&2; exit 2; fi
case "${1:-}" in
  "") ;;
  --smoke-hooks) SMOKE_FLAGS=(-Xswiftc -DTINY_SMOKE_HOOKS) ;;
  --distribution) DISTRIBUTION=1 ;;
  --canary) CANARY=1 ;;
  *) printf 'Usage: %s [--smoke-hooks|--distribution|--canary]\n' "$0" >&2; exit 2 ;;
esac
# TINY_BUILD_CONFIG=debug compiles in about 2 minutes instead of 6 on a hosted runner: CI's branch runs draw the scenes from it (ci.yml).
CONFIG="${TINY_BUILD_CONFIG:-release}"
case "$CONFIG" in
  release) ;;
  debug) [ "$DISTRIBUTION$CANARY" = 00 ] || { printf 'TINY_BUILD_CONFIG=debug is for development builds only.\n' >&2; exit 2; } ;;
  *) printf 'TINY_BUILD_CONFIG must be release or debug.\n' >&2; exit 2 ;;
esac
# A distribution app is universal: Apple silicon and Intel in one bundle. Other builds are for this Mac alone, which halves the wait;
# TINY_UNIVERSAL=1 makes one universal too, as CI does where the build itself could have changed (ci.yml).
if [ "$DISTRIBUTION" -eq 1 ]; then TINY_UNIVERSAL=1; fi
export TINY_UNIVERSAL="${TINY_UNIVERSAL:-0}"
BUILD_FLAGS=(-Xswiftc -DTINY_SNAPSHOTS)
if [ "$DISTRIBUTION" -eq 1 ]; then BUILD_FLAGS=(); fi
if [ "$CANARY" -eq 1 ]; then
  BUILD_FLAGS=(-Xswiftc -DTINY_UNRELEASED)
  # A canary that read a feed would be replaced by the released app at the first update.
  unset TINY_UPDATE_FEED_URL TINY_UPDATE_PUBLIC_KEY
  # The last app release's version and the commit count, so About tells which release the canary is ahead of.
  LAST_TAG="$(git -C "$ROOT" describe --tags --match 'app-v*' --abbrev=0 2>/dev/null || true)"
  export TINY_VERSION="${TINY_VERSION:-${LAST_TAG#app-v}}"
  export TINY_BUILD_NUMBER="${TINY_BUILD_NUMBER:-$(git -C "$ROOT" rev-list --count HEAD 2>/dev/null || true)}"
  [ -n "$TINY_VERSION" ] || unset TINY_VERSION
  [ -n "$TINY_BUILD_NUMBER" ] || unset TINY_BUILD_NUMBER
fi
if [ "$DISTRIBUTION" -eq 1 ]; then
  UPDATE_CONFIG="$ROOT/macos/Resources/Updates.plist"
  export TINY_UPDATE_FEED_URL="${TINY_UPDATE_FEED_URL-$(/usr/libexec/PlistBuddy -c 'Print :SUFeedURL' "$UPDATE_CONFIG")}"
  export TINY_UPDATE_PUBLIC_KEY="${TINY_UPDATE_PUBLIC_KEY-$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$UPDATE_CONFIG")}"
fi
# Validate before building or touching an existing bundle. Only the public EdDSA key is embedded.
export TINY_DISTRIBUTION="$DISTRIBUTION"
python3 - <<'PY'
import base64, binascii, os, re, sys
from urllib.parse import urlsplit

def fail(message):
    sys.exit("Build configuration: " + message)

def plain_https(raw):
    url = urlsplit(raw)
    return (url.scheme == "https" and url.hostname and url.username is None
            and url.password is None and not url.fragment and not any(c.isspace() for c in raw))

feed = os.environ.get("TINY_UPDATE_FEED_URL", "")
key = os.environ.get("TINY_UPDATE_PUBLIC_KEY", "")
if bool(feed) != bool(key):
    fail("provide both TINY_UPDATE_FEED_URL and TINY_UPDATE_PUBLIC_KEY, or neither")
if feed:
    if not plain_https(feed):
        fail("TINY_UPDATE_FEED_URL must be an HTTPS URL without credentials or a fragment")
    try:
        valid_key = len(base64.b64decode(key, validate=True)) == 32
    except (ValueError, binascii.Error):
        valid_key = False
    if not valid_key:
        fail("TINY_UPDATE_PUBLIC_KEY must be a base64-encoded 32-byte EdDSA public key")
for name, default in [("TINY_VERSION", "0.1.0"), ("TINY_BUILD_NUMBER", "1")]:
    if not re.fullmatch(r"[0-9]+(?:\.[0-9]+){0,2}", os.environ.get(name, default)):
        fail(name + " must contain one to three numeric components")
if os.environ["TINY_DISTRIBUTION"] == "1":
    for name in ["TINY_UPDATE_FEED_URL", "TINY_UPDATE_PUBLIC_KEY", "TINY_VERSION", "TINY_BUILD_NUMBER"]:
        if not os.environ.get(name):
            fail(name + " is required for --distribution")
    if not os.environ.get("TINY_SIGN_IDENTITY", "").startswith("Developer ID Application:"):
        fail("TINY_SIGN_IDENTITY must name a Developer ID Application certificate")
PY
"$ROOT/scripts/build-tiny-ffi.sh"
build_swift() { # [swift build options]
  swift build --package-path "$ROOT/macos" -c "$CONFIG" ${SMOKE_FLAGS[@]+"${SMOKE_FLAGS[@]}"} ${BUILD_FLAGS[@]+"${BUILD_FLAGS[@]}"} "$@"
}
EXECUTABLES="$(mktemp -d)"
INTEL_BUILD=""
# A background job ignores Ctrl-C, so a build that stops takes the Intel half with it.
trap '[ -z "$INTEL_BUILD" ] || { pkill -P "$INTEL_BUILD" || true; kill "$INTEL_BUILD" 2>/dev/null || true; }; rm -rf "$EXECUTABLES"' EXIT
if [ "$TINY_UNIVERSAL" = 1 ]; then
  # Side by side on a Mac with the cores and memory for two (a release build of one takes about 2.5 min), one after the other on
  # GitHub's small runners. Intel has a scratch folder of its own: both builds may otherwise use the same products folder.
  # The debug symbols go to macos/.build/symbols/<processor>: a crash report of a release cannot be read without them.
  SYMBOLS="$ROOT/macos/.build/symbols"
  rm -rf "$SYMBOLS"
  build_processor() { # <processor> <scratch folder>
    local products
    products="$(build_swift --arch "$1" --scratch-path "$2" --show-bin-path)" || return 1
    # Always linked again: Package.swift hands libtiny_ffi.a to the linker as a flag, which SwiftPM does not watch, and a kept folder
    # could otherwise ship the last version's Rust.
    rm -rf "$products/Tiny" "$products/Tiny.dSYM"
    build_swift --arch "$1" --scratch-path "$2" || return 1
    cp "$products/Tiny" "$EXECUTABLES/$1" || return 1
    if [ -d "$products/Tiny.dSYM" ]; then mkdir -p "$SYMBOLS/$1" && ditto "$products/Tiny.dSYM" "$SYMBOLS/$1/Tiny.dSYM"; fi
  }
  INTEL_SCRATCH="$ROOT/macos/.build/intel"
  if [ "$(sysctl -n hw.ncpu)" -ge 8 ] && [ "$(sysctl -n hw.memsize)" -ge 17179869184 ]; then
    build_processor x86_64 "$INTEL_SCRATCH" > "$EXECUTABLES/intel.log" 2>&1 &
    INTEL_BUILD=$!
    build_processor arm64 "$ROOT/macos/.build"
    INTEL_RESULT=0
    wait "$INTEL_BUILD" || INTEL_RESULT=$?
    INTEL_BUILD=""
    cat "$EXECUTABLES/intel.log"
    [ "$INTEL_RESULT" = 0 ] || { printf 'The Intel build failed (above).\n' >&2; exit 1; }
  else
    build_processor x86_64 "$INTEL_SCRATCH"
    build_processor arm64 "$ROOT/macos/.build"
  fi
  lipo -create "$EXECUTABLES/arm64" "$EXECUTABLES/x86_64" -output "$EXECUTABLES/Tiny"
  # One processor per call: the lipo in Xcode 27.3 reads a second name as another input file and fails.
  lipo "$EXECUTABLES/Tiny" -verify_arch arm64
  lipo "$EXECUTABLES/Tiny" -verify_arch x86_64
else
  build_swift
  cp "$(build_swift --show-bin-path)/Tiny" "$EXECUTABLES/Tiny"
fi
BIN="$EXECUTABLES"
APP="$ROOT/macos/.build/TinySift Dev.app"
if [ "$DISTRIBUTION" -eq 1 ]; then APP="$ROOT/macos/.build/TinySift.app"; fi
if [ "$CANARY" -eq 1 ]; then APP="$ROOT/macos/.build/TinySift Canary.app"; fi
# Test hooks must never reach the app (T5d). Check the binary before any bundle is signed.
if grep -qi 'debugpanic' "$ROOT/macos/Sources/TinyEngine/tiny_ffi.swift" || LC_ALL=C grep -aqi 'debug_panic' "$BIN/Tiny"; then
  printf 'Debug test hooks found in the bridge or binary: %s\n' "$BIN/Tiny" >&2
  exit 1
fi
# The flag name is a short inline Swift string, so check a long hook-only message instead.
if [ ${#SMOKE_FLAGS[@]} -eq 0 ] && LC_ALL=C grep -aq 'only an instance launched here may be quit' "$BIN/Tiny"; then
  printf 'Default build must not contain smoke hooks: %s\n' "$BIN/Tiny" >&2
  exit 1
fi
# A shipped app renders no snapshot scenes (a long scene-only message stands in for the flag).
if [ "$DISTRIBUTION" -eq 1 ] || [ "$CANARY" -eq 1 ]; then
  if LC_ALL=C grep -aq 'Rendered Clean before scanning to' "$BIN/Tiny"; then
    printf 'Distribution and canary builds must not contain snapshot scenes: %s\n' "$BIN/Tiny" >&2
    exit 1
  fi
fi
# Updates is in every build since its cut-over (2026-11-08); Get apps stays hidden, and with it the install-count request, which is
# why the address is in the binary but never reached. scripts/test-native.sh checks that `AppsTab.shown` leaves Get apps out.
# Start from an empty bundle: files left by an earlier build (or a failed one) must not ship.
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN/Tiny" "$APP/Contents/MacOS/Tiny"
cp "$ROOT/macos/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$ROOT/macos/Generated/core-revision" "$APP/Contents/Resources/core-revision"
SPARKLE="$ROOT/macos/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"
# ditto preserves the framework's symlinks, helpers and executable permissions.
ditto "$SPARKLE" "$APP/Contents/Frameworks/Sparkle.framework"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.mxrsv.tiny.dev</string>
<key>CFBundleName</key><string>TinySift Dev</string>
<key>CFBundleDisplayName</key><string>TinySift Dev</string>
<key>CFBundleExecutable</key><string>Tiny</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSAppleEventsUsageDescription</key><string>TinySift asks Finder to empty the Trash when you choose that, and to move an uninstalled app’s files to the Trash. TinySift lists and closes browser tabs only when you ask on the Browsers page.</string>
</dict></plist>
PLIST
# Development builds carry a label (worktree slug, else branch, plus short commit) so several dev copies open at once
# can be told apart: it goes into the Dock and Cmd-Tab name and the Dock badge (DevBuildLabel.swift). TINY_DEV_LABEL overrides it.
DEV_NAME=""
DEV_COMMIT=""
if [ "$DISTRIBUTION" -eq 0 ]; then
  case "$ROOT" in
    */.claude/worktrees/*) DEV_NAME="${ROOT##*/.claude/worktrees/}"; DEV_NAME="${DEV_NAME%%/*}" ;;
    *) DEV_NAME="$(git -C "$ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null || true)" ;;
  esac
  [ "$DEV_NAME" = "HEAD" ] && DEV_NAME="detached"
  DEV_NAME="${TINY_DEV_LABEL:-$DEV_NAME}"
  if [ "$CANARY" -eq 1 ]; then DEV_NAME="canary"; fi
  DEV_COMMIT="$(git -C "$ROOT" rev-parse --short=7 HEAD 2>/dev/null || true)"
fi
export TINY_DEV_NAME="$DEV_NAME" TINY_DEV_COMMIT="$DEV_COMMIT" TINY_CANARY="$CANARY"
python3 - "$APP/Contents/Info.plist" <<'PY'
import os, plistlib, sys
path = sys.argv[1]
with open(path, "rb") as file:
    info = plistlib.load(file)
info.update(CFBundleShortVersionString=os.environ.get("TINY_VERSION", "0.1.0"),
            CFBundleVersion=os.environ.get("TINY_BUILD_NUMBER", "1"))
if os.environ["TINY_DISTRIBUTION"] == "1":
    info.update(CFBundleIdentifier="com.mxrsv.tinysift", CFBundleName="TinySift",
                CFBundleDisplayName="TinySift")
elif os.environ["TINY_CANARY"] == "1":
    info.update(CFBundleIdentifier="com.mxrsv.tinysift.canary", CFBundleName="TinySift Canary",
                CFBundleDisplayName="TinySift Canary", TinyDevLabel="canary",
                TinyDevCommit=os.environ.get("TINY_DEV_COMMIT", ""))
elif os.environ.get("TINY_DEV_NAME"):
    name = os.environ["TINY_DEV_NAME"]
    title = "TinySift Dev · " + name
    info.update(CFBundleName=title, CFBundleDisplayName=title, TinyDevLabel=name,
                TinyDevCommit=os.environ.get("TINY_DEV_COMMIT", ""))
if os.environ.get("TINY_UPDATE_FEED_URL"):
    info.update(SUFeedURL=os.environ["TINY_UPDATE_FEED_URL"],
                SUPublicEDKey=os.environ["TINY_UPDATE_PUBLIC_KEY"],
                SUAllowsAutomaticUpdates=False, SUSendProfileInfo=False,
                SUVerifyUpdateBeforeExtraction=True)
with open(path, "wb") as file:
    plistlib.dump(info, file)
PY
# The app's own icon (NSApp.applicationIconImage) is cached by the bundle's modification date,
# which rewriting files inside Contents never changes; without this a rebuilt app keeps the
# generic icon cached before AppIcon.icns existed.
touch "$APP"
if [ "$DISTRIBUTION" -eq 1 ]; then
  SIGN=(codesign --force --sign "$TINY_SIGN_IDENTITY" --timestamp --options runtime)
  FRAMEWORK="$APP/Contents/Frameworks/Sparkle.framework"
  # Sign nested code from the inside out; never use --deep to sign.
  for COMPONENT in Autoupdate Updater.app XPCServices/Downloader.xpc XPCServices/Installer.xpc; do
    "${SIGN[@]}" --preserve-metadata=entitlements "$FRAMEWORK/Versions/B/$COMPONENT"
  done
  "${SIGN[@]}" "$FRAMEWORK"
  "${SIGN[@]}" --entitlements "$ROOT/macos/Resources/Tiny.entitlements" "$APP"
else
  # A development build signed with the local identity keeps its macOS permission grants across rebuilds;
  # an ad-hoc signature's requirement is the cdhash, which changes with every build.
  DEV_IDENTITY="$(security find-identity -p codesigning | awk -v name="\"${TINY_DEV_SIGN_IDENTITY:-TinySift Dev Signing}\"" 'index($0, name) {print $2; exit}')"
  if [ -n "$DEV_IDENTITY" ]; then
    codesign --force --sign "$DEV_IDENTITY" "$APP"
  else
    printf 'Signed ad-hoc: permission grants will not survive a rebuild. Run scripts/create-dev-signing-identity.sh once.\n' >&2
    codesign --force --sign - "$APP"
  fi
fi
codesign --verify --deep --strict "$APP"
# Finder and browser-tab consent are required in both development and distribution bundles.
/usr/libexec/PlistBuddy -c 'Print :NSAppleEventsUsageDescription' "$APP/Contents/Info.plist" >/dev/null
printf 'Built and verified: %s\n' "$APP"
