#!/bin/bash
# Packages the signed distribution app into a DMG. Run build-native-app.sh --distribution first.
# Notarizes and staples with the App Store Connect API key in TINY_NOTARY_KEY_FILE (with TINY_NOTARY_KEY_ID and
# TINY_NOTARY_ISSUER_ID), else with the notarytool keychain profile named by TINY_NOTARY_PROFILE.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/macos/.build/TinySift.app"
VERSION="${TINY_VERSION:?TINY_VERSION is required}"
: "${TINY_SIGN_IDENTITY:?TINY_SIGN_IDENTITY is required}"
if [ ! -d "$APP" ]; then printf 'Missing %s; run build-native-app.sh --distribution.\n' "$APP" >&2; exit 1; fi
codesign --verify --deep --strict "$APP"
# The DMG is named for TINY_VERSION, so the bundle inside must be that version and not an older build.
BUILT="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
if [ "$BUILT" != "$VERSION" ]; then
  printf '%s is version %s, not TINY_VERSION %s; rebuild it with build-native-app.sh --distribution.\n' "$APP" "$BUILT" "$VERSION" >&2
  exit 1
fi
OUT="$ROOT/macos/.build/dmg"
DMG="$OUT/TinySift-$VERSION.dmg"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$OUT"; rm -f "$DMG"
# ditto keeps the bundle's symlinks and permissions.
ditto "$APP" "$STAGE/TinySift.app"
ln -s /Applications "$STAGE/Applications"
cp "$ROOT/LICENSE" "$STAGE/LICENSE"
NOTICES="$STAGE/THIRD-PARTY-NOTICES.md"
command -v cargo-about >/dev/null || {
  printf 'cargo-about is missing (required to package TinySift.app): cargo install cargo-about --locked\n' >&2
  exit 1
}
( cd "$ROOT" && cargo about generate --locked -m crates/tiny-ffi/Cargo.toml scripts/third-party-notices.hbs -o "$NOTICES" )
SPARKLE_LICENSE=""
for candidate in \
  "$ROOT/macos/.build/artifacts/sparkle/Sparkle/LICENSE" \
  "$ROOT/macos/.build/checkouts/Sparkle/LICENSE"; do
  if [ -f "$candidate" ]; then
    SPARKLE_LICENSE="$candidate"
    break
  fi
done
[ -n "$SPARKLE_LICENSE" ] || {
  printf 'Sparkle LICENSE not found under macos/.build (required to package TinySift.app).\n' >&2
  exit 1
}
{
  printf '\n## Sparkle\n\n```text\n'
  cat "$SPARKLE_LICENSE"
  printf '\n```\n'
} >> "$NOTICES"
hdiutil create -volname "TinySift" -srcfolder "$STAGE" -fs HFS+ -format UDZO "$DMG" >/dev/null
codesign --force --sign "$TINY_SIGN_IDENTITY" --timestamp "$DMG"
NOTARY_LOGIN=()
if [ -n "${TINY_NOTARY_KEY_FILE:-}" ]; then
  NOTARY_LOGIN=(--key "$TINY_NOTARY_KEY_FILE" --key-id "${TINY_NOTARY_KEY_ID:?}" --issuer "${TINY_NOTARY_ISSUER_ID:?}")
elif [ -n "${TINY_NOTARY_PROFILE:-}" ]; then NOTARY_LOGIN=(--keychain-profile "$TINY_NOTARY_PROFILE"); fi
if [ "${#NOTARY_LOGIN[@]}" -gt 0 ]; then
  xcrun notarytool submit "$DMG" "${NOTARY_LOGIN[@]}" --wait
  xcrun stapler staple "$DMG"
  xcrun stapler validate "$DMG"
else
  printf 'No notary login: DMG is signed but NOT notarized.\n' >&2
fi
printf 'Packaged: %s\n' "$DMG"
