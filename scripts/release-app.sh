#!/bin/bash
# release-app.sh: release the TinySift app from the mxrsv/tinysift monorepo in two stages with one approval between them.
#   doctor               list every missing credential or precondition at once
#   check                run the native checks (test-native.sh --quick --dev-app) for origin/main on this Mac and record the result on that commit,
#                        where release.yml and prepare read it. No scene is rendered: the screens a release changed are tried in the app.
#   prepare <version> [--full | --skip-checks]
#                        notarized DMG of origin/main, built on this Mac in a clean detached worktree. The checks run beside the
#                        build in a worktree of their own, and there is no DMG unless they pass. The native checks are skipped when
#                        `check` passed on this commit or a green full CI run on main checked the same inputs, and run here (--quick)
#                        otherwise; --full runs them all, scenes included; --skip-checks skips them on the maintainer's word (the
#                        smoke test still runs).
#   ship <version>       prepare (skipped when origin/main is already prepared), then publish --dry-run; never publishes
#   publish <version> [--dry-run]
#                        ship that exact DMG from this Mac: full GitHub release in mxrsv/tinysift, Sparkle appcast and
#                        releases.json in TINY_SITE_PATH (default ../tiny-cli/site), Homebrew cask, optional Discord
# .github/workflows/release.yml runs prepare and publish on GitHub's Macs, which hold no keychain and, in prepare, no site checkout:
#   TINY_RELEASE_COMMIT       the commit of main to build, instead of its tip
#   TINY_LIVE_FEED=1          prepare reads the live feed at tinysift.app instead of a site checkout
#   TINY_NOTARY_KEY_FILE, TINY_NOTARY_KEY_ID, TINY_NOTARY_ISSUER_ID   App Store Connect API key instead of the notary profile
#   TINY_RUST_JOB=1           the workflow's own `rust` job runs the Rust checks, and `publish` waits for it
#   TINY_SPARKLE_KEY_FILE     Sparkle's private key instead of the keychain account
# Work files live outside the repository, in $WORK_ROOT/<version>; every version builds in $WORK_ROOT/src and is checked in
# $WORK_ROOT/checks/src, which keep what is already compiled. Never set -x: secrets pass through here.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SITE_DIR="${TINY_SITE_PATH:-$ROOT/../tiny-cli/site}"

RELEASES_REPO=mxrsv/tinysift
TAP_REPO=mxrsv/homebrew-tap
CASK_PATH=Casks/tinysift.rb
# 0.1.2 polls /appcast.xml, which site/next.config.ts rewrites to the feed; both must offer the new version.
FEED_URLS="https://tinysift.app/updates/appcast.xml https://tinysift.app/appcast.xml"
NOTARY_PROFILE="${TINY_NOTARY_PROFILE:-tinysift-notary}"
if [ -n "${TINY_NOTARY_KEY_FILE:-}" ]; then
  NOTARY_LOGIN=(--key "$TINY_NOTARY_KEY_FILE" --key-id "${TINY_NOTARY_KEY_ID:-}" --issuer "${TINY_NOTARY_ISSUER_ID:-}")
else NOTARY_LOGIN=(--keychain-profile "$NOTARY_PROFILE"); fi
SPARKLE_ACCOUNT=tinysift
if [ -n "${TINY_SPARKLE_KEY_FILE:-}" ]; then SPARKLE_LOGIN=(--ed-key-file "$TINY_SPARKLE_KEY_FILE")
else SPARKLE_LOGIN=(--account "$SPARKLE_ACCOUNT"); fi
KEYCHAIN_SERVICE=tinysift-release
DISCORD_ACCOUNT=discord-webhook
# Not in ~/Library/Caches: Smart Clean lists what is there, and one tick would take the build.
WORK_ROOT="$HOME/.tinysift-release"
# Feed, update key and core path come from the release worktree itself, never from a shell left over from testing.
SHELL_OVERRIDES=(TINY_UPDATE_FEED_URL TINY_UPDATE_PUBLIC_KEY TINY_CORE_PATH)

say() { printf '%s\n' "$@"; }
die() { printf 'STOP: %s\n' "$*" >&2; exit 1; }

usage() { awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$0"; exit 2; }

check_version() {
  [[ "${1:-}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "version must look like 0.2.0, got '${1:-}'"
}

site_repo_root() {
  [ -d "$SITE_DIR" ] || die "site checkout missing at $SITE_DIR (set TINY_SITE_PATH)"
  git -C "$SITE_DIR" rev-parse --show-toplevel 2>/dev/null || die "$SITE_DIR is not inside a git checkout"
}
site_prefix() { git -C "$SITE_DIR" rev-parse --show-prefix; }
site_feed_path() { printf '%spublic/updates/appcast.xml' "$(site_prefix)"; }
site_releases_path() { printf '%ssrc/data/releases.json' "$(site_prefix)"; }

# The feed in the site repo decides the build number and the lowest allowed version.
LIVE_FEED_FILE=""
fetch_live_feed() {
  LIVE_FEED_FILE="$1"
  curl -fsS "${FEED_URLS%% *}" -o "$LIVE_FEED_FILE" || die "could not read the live feed at ${FEED_URLS%% *}"
  [ -n "$(feed_build)" ] && [ -n "$(feed_version)" ] || die "the live feed at ${FEED_URLS%% *} names no version or build"
}
feed_on_main() { if [ -n "$LIVE_FEED_FILE" ]; then cat "$LIVE_FEED_FILE"; return; fi; git -C "$SITE_DIR" show "origin/main:$(site_feed_path)"; }
feed_build() { feed_on_main | sed -n 's|.*<sparkle:version>\([0-9][0-9]*\)</sparkle:version>.*|\1|p' | sort -n | tail -1; }
feed_version() { feed_on_main | sed -n 's|.*<sparkle:shortVersionString>\([0-9.]*\)</sparkle:shortVersionString>.*|\1|p' | sort -V | tail -1; }
is_newer() { [ -z "$2" ] || { [ "$1" != "$2" ] && [ "$(printf '%s\n' "$1" "$2" | sort -V | tail -1)" = "$1" ]; }; }

ACTIVE_MOUNT=""
cleanup_mount() {
  if [ -n "${ACTIVE_MOUNT:-}" ] && [ -d "$ACTIVE_MOUNT" ]; then
    hdiutil detach -quiet "$ACTIVE_MOUNT" 2>/dev/null || true
    rmdir "$ACTIVE_MOUNT" 2>/dev/null || true
    ACTIVE_MOUNT=""
  fi
}
# The checks that run beside a build. They are a process group of their own, which Ctrl-C does not reach, so they are stopped here.
CHECKS_JOB=""
stop_checks() { [ -z "$CHECKS_JOB" ] || kill -TERM -- "-$CHECKS_JOB" 2>/dev/null || true; CHECKS_JOB=""; }
trap 'cleanup_mount; stop_checks' EXIT

# One prepare, check or publish at a time: they share the worktrees, and a build left over from another run could put its app into this
# one's DMG. The lock is on an open file, so whatever a killed run left running still holds it.
take_lock() {
  [ -z "${LOCK_TAKEN:-}" ] || return 0 # `ship` prepares, then publishes.
  mkdir -p "$WORK_ROOT"
  exec 9>>"$WORK_ROOT/lock"
  python3 -c 'import fcntl; fcntl.flock(9, fcntl.LOCK_EX | fcntl.LOCK_NB)' 2>/dev/null ||
    die "another release-app.sh, or something one left running, is using $WORK_ROOT; wait for it, or find it with: lsof $WORK_ROOT/lock"
  LOCK_TAKEN=1
  # A fetch would leave git's own cleanup running behind it, holding the lock.
  export GIT_CONFIG_COUNT=2 GIT_CONFIG_KEY_0=gc.auto GIT_CONFIG_VALUE_0=0 GIT_CONFIG_KEY_1=maintenance.auto GIT_CONFIG_VALUE_1=false
}

# Every policy call sees this Mac's local Rust-check records (require_core_ci).
release_policy() { TINY_RELEASE_WORK_ROOT="$WORK_ROOT" python3 "$ROOT/scripts/release-policy.py" "$@"; }

worktree_clean_at() {
  local worktree="$1" commit="$2"
  [ -d "$worktree" ] \
    && [ "$(git -C "$worktree" rev-parse HEAD 2>/dev/null)" = "$commit" ] \
    && [ -z "$(git -C "$worktree" status --porcelain --untracked-files=all 2>/dev/null)" ]
}

# Without a green CI push run on the commit, run the Rust gates (fmt, clippy, test) on the clean detached worktree
# and record the result so release-policy.py accepts it.
require_core_ci() {
  local commit="$1" src="$2" record="$WORK_ROOT/core-checks/$1"
  if [ "${GITHUB_ACTIONS:-}" = true ]; then
    # Never the fallback below: it would run the crates' tests beside the release secrets. A failed request gets two more tries.
    release_policy core-ci "$commit" || { sleep 20; release_policy core-ci "$commit"; } || { sleep 60; release_policy core-ci "$commit"; } \
      || die "no green CI run on main could be confirmed for ${commit:0:7}"
    return
  fi
  release_policy core-ci "$commit" 2>/dev/null && return
  worktree_clean_at "$src" "$commit" || die "no green CI on ${commit:0:7}, and detached worktree $src is not clean at it"
  say "No green CI on ${commit:0:7}; running the Rust checks on this Mac (fmt, clippy, test). Log: $record.log"
  mkdir -p "$WORK_ROOT/core-checks"
  ( cd "$src" && cargo fmt --all --check && cargo clippy --workspace --all-targets --locked -- -D warnings &&
    cargo test --workspace --all-targets --locked ) > "$record.log" 2>&1 || die "the Rust checks failed on ${commit:0:7}; see $record.log"
  worktree_clean_at "$src" "$commit" || die "release worktree $src changed while Rust checks ran"
  : > "$record"
  release_policy core-ci "$commit"
}

publication_state() {
  release_policy publication "$SITE_DIR" "$1" "$DMG_BUILD" "$DMG_SHA" "$DMG_COMMIT" "$DMG_BYTES" "$DMG_SIG"
}

# Prints $1 when `check` passed on it, or the main commit whose green CI run checked the same native-check inputs; fails when neither did.
app_ci_covering() { release_policy app-ci "$ROOT" "$1" 2>/dev/null; }

sparkle_public_key() {
  if [ -n "${TINY_SPARKLE_KEY_FILE:-}" ]; then SPARKLE_ED_PRIVATE_KEY="$(cat "$TINY_SPARKLE_KEY_FILE")" swift "$ROOT/scripts/sparkle-public-key.swift"
  else "$(sparkle_bin "$1")/generate_keys" --account "$SPARKLE_ACCOUNT" -p; fi
}

sparkle_bin() { printf '%s/macos/.build/artifacts/sparkle/Sparkle/bin' "$1"; }

# Creates or reuses a clean detached git worktree at $commit so git rev-parse HEAD works inside the release build. A worktree of an
# earlier commit moves to this one and keeps what git ignores (target/, macos/.build), so only what changed compiles again.
export_commit() {
  local commit="$1" src="$2"
  # A worktree's .git is a file; without one, git -C would act on a repository around $src.
  if ! worktree_clean_at "$src" "$commit" && [ -f "$src/.git" ]; then
    git -C "$src" checkout --quiet --force --detach "$commit" 2>/dev/null && git -C "$src" clean --quiet -fd || true
  fi
  if ! worktree_clean_at "$src" "$commit"; then
    if [ -e "$src" ]; then
      git -C "$ROOT" worktree remove --force "$src" 2>/dev/null || rm -rf "$src"
    fi
    git -C "$ROOT" worktree prune
    mkdir -p "$(dirname "$src")"
    git -C "$ROOT" worktree add --detach "$src" "$commit" >/dev/null
  fi
  [ -x "$(sparkle_bin "$src")/generate_appcast" ] || swift package --package-path "$src/macos" resolve >/dev/null
}

rust_builds_for_intel() { [ -d "$(rustc --print sysroot 2>/dev/null)/lib/rustlib/x86_64-apple-darwin" ]; }

# doctor: every check runs, so one pass names everything the maintainer has to set up.
preflight() {
  local version="${1:-}" src="${2:-}" commit="${3:-}" missing=0
  gap() { say "  ✗ $*"; missing=$((missing + 1)); }
  ok() { say "  ✓ $*"; }
  say "Release preflight"
  # A build on GitHub holds neither the publishing token nor the Sparkle key; the publish job checks both.
  [ -n "${TINY_LIVE_FEED:-}" ] || for repo in "$RELEASES_REPO" "$TAP_REPO"; do
    if [ "$(gh api "repos/$repo" --jq .permissions.push 2>/dev/null)" = true ]; then ok "gh can write $repo"
    else gap "gh cannot write $repo (gh auth login with repo scope)"; fi
  done
  if [ -n "${TINY_LIVE_FEED:-}" ]; then ok "reading the live feed, no site checkout"
  elif [ -d "$SITE_DIR" ] && git -C "$SITE_DIR" rev-parse --show-toplevel >/dev/null 2>&1; then
    ok "site checkout found at $SITE_DIR"
  else
    gap "site checkout missing at $SITE_DIR (set TINY_SITE_PATH)"
  fi
  if command -v cargo-about >/dev/null; then ok "cargo-about installed (for DMG third-party notices)"
  else gap "cargo-about is missing: cargo install cargo-about --locked"; fi
  if rust_builds_for_intel; then ok "Rust can build for Intel"
  else gap "Rust cannot build for Intel: rustup target add x86_64-apple-darwin"; fi
  if security find-identity -v -p codesigning | grep -q '"Developer ID Application:'; then ok "Developer ID identity"
  else gap "no Developer ID Application identity in the keychain"; fi
  if xcrun notarytool history "${NOTARY_LOGIN[@]}" >/dev/null 2>&1; then ok "notary login"
  elif [ -n "${TINY_NOTARY_KEY_FILE:-}" ]; then gap "Apple refuses the App Store Connect API key, its key ID or the issuer ID"
  else gap "no notary profile $NOTARY_PROFILE: xcrun notarytool store-credentials $NOTARY_PROFILE --key ~/.private_keys/AuthKey_<KEY_ID>.p8 --key-id <KEY_ID> --issuer <ISSUER_ID>"; fi
  if security find-generic-password -s "$KEYCHAIN_SERVICE" -a "$DISCORD_ACCOUNT" >/dev/null 2>&1; then ok "Discord webhook"
  else say "  - no Discord webhook (optional, the announcement is skipped): security add-generic-password -s $KEYCHAIN_SERVICE -a $DISCORD_ACCOUNT -w '<webhook URL>'"; fi
  if [ -n "$commit" ]; then
    if [ "$(gh run list -R "$RELEASES_REPO" --workflow ci.yml --commit "$commit" -L 1 --json conclusion --jq '.[0].conclusion' 2>/dev/null)" = success ]; then
      ok "CI is green on ${commit:0:7}"
    elif [ -f "$WORK_ROOT/core-checks/$commit" ]; then ok "Rust checks passed on this Mac on ${commit:0:7}"
    elif [ "${GITHUB_ACTIONS:-}:${TINY_RUST_JOB:-}" = true:1 ]; then ok "the workflow's rust job runs the Rust checks"
    else say "  - CI is not green on ${commit:0:7}: prepare runs the Rust checks on this Mac"; fi
  fi
  if [ -n "$src" ] && [ -z "${TINY_LIVE_FEED:-}" ]; then
    local expected actual
    expected="$(/usr/libexec/PlistBuddy -c 'Print :SUPublicEDKey' "$src/macos/Resources/Updates.plist")"
    actual="$(sparkle_public_key "$src" 2>/dev/null || true)"
    if [ "$actual" = "$expected" ]; then ok "Sparkle key '$SPARKLE_ACCOUNT' signs for SUPublicEDKey"
    else gap "the Sparkle key '$SPARKLE_ACCOUNT' in the keychain does not sign for SUPublicEDKey"; fi
  fi
  if [ -n "$version" ]; then
    if is_newer "$version" "$(feed_version)"; then ok "$version is newer than the feed's $(feed_version)"
    else gap "$version is not newer than $(feed_version), the latest version in the feed"; fi
    if gh release view "app-v$version" -R "$RELEASES_REPO" >/dev/null 2>&1; then gap "app-v$version is already released"
    else ok "app-v$version is not released yet"; fi
  fi
  MISSING="$missing"
}

prepare_on_mac() {
  local version="$1" build="$2" src="$3" dir="$4" commit="$5" identity intel_smoke=(true) built=0
  worktree_clean_at "$src" "$commit" || die "release worktree $src is not clean at ${commit:0:7}"
  identity="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application:.*\)"/\1/p' | head -1)"
  [ -n "$identity" ] || die "no Developer ID Application identity"
  rust_builds_for_intel || die "Rust cannot build for Intel; run: rustup target add x86_64-apple-darwin"
  xcrun notarytool history "${NOTARY_LOGIN[@]}" >/dev/null 2>&1 || die "the notary login fails (profile $NOTARY_PROFILE, or the API key on GitHub); see: $0 doctor"
  # The Intel half starts under Rosetta, where this Mac has it. That is not a check on an Intel Mac.
  if arch -x86_64 /usr/bin/true 2>/dev/null; then intel_smoke=(arch -x86_64 macos/.build/TinySift.app/Contents/MacOS/Tiny --smoke-test)
  else say "NOT CHECKED: this Mac has no Rosetta, so the app's Intel half was built but never started."; fi
  rm -rf "$dir/symbols" "$src/macos/.build/symbols"
  # Chained with &&: set -e does not apply inside a subshell whose status is tested.
  (
    cd "$src" &&
    unset "${SHELL_OVERRIDES[@]}" &&
    export TINY_DISTRIBUTION=1 TINY_VERSION="$version" TINY_BUILD_NUMBER="$build" \
      TINY_SIGN_IDENTITY="$identity" TINY_NOTARY_PROFILE="$NOTARY_PROFILE" &&
    scripts/build-native-app.sh --distribution &&
    # The shipped bundle runs under hardened runtime and library validation, unlike the checked dev bundle.
    macos/.build/TinySift.app/Contents/MacOS/Tiny --smoke-test &&
    "${intel_smoke[@]}" &&
    scripts/package-dmg.sh
  ) > "$dir/build.log" 2>&1 || built=$?
  # The next version builds in the same worktree. A crash report of this one needs these, and so does a failed smoke test.
  [ ! -d "$src/macos/.build/symbols" ] || ditto "$src/macos/.build/symbols" "$dir/symbols" || say "NOT KEPT: the debug symbols could not be copied to $dir/symbols"
  [ "$built" = 0 ] || die "the Mac build failed; see $dir/build.log"
  worktree_clean_at "$src" "$commit" || die "release worktree $src became dirty during the build"
}

# The newest status on the commit counts (release-policy.py).
record_check() {
  gh api -X POST "repos/$RELEASES_REPO/statuses/$1" -f state="$2" -f context=mac-checks \
    -f description="test-native.sh --quick on the maintainer's Mac" >/dev/null || die "GitHub did not take the record '$2' for ${1:0:7}; run again: $0 check"
}

native_checks() { # <commit> [--full]
  local commit="$1" src="$WORK_ROOT/checks/src" log="$WORK_ROOT/checks/check.log" state=success result=0 quick=(--quick --dev-app)
  [ "${2:-}" != --full ] || quick=()
  # `pending` first: a run that is interrupted or cannot record its end then leaves no earlier success standing.
  record_check "$commit" pending
  export_commit "$commit" "$src"
  say "Running the native checks on ${commit:0:7}, in $src. Log: $log"
  (
    cd "$src" &&
    unset "${SHELL_OVERRIDES[@]}" &&
    node scripts/export-site-metadata.mjs --check &&
    scripts/test-native.sh ${quick[@]+"${quick[@]}"}
  ) > "$log" 2>&1 || result=$?
  # gate-lock.sh turns HUP, INT and TERM into these exits, so Ctrl-C lands here: no finding. A crashed check (133, 139) is a failure.
  case "$result" in 129 | 130 | 143) die "the checks were interrupted, so no result was recorded; run: $0 check" ;; esac
  [ "$result" = 0 ] || state=failure
  worktree_clean_at "$src" "$commit" || die "$src changed while the checks ran, so nothing was recorded"
  record_check "$commit" "$state"
  [ "$state" = success ] || die "the native checks failed on ${commit:0:7}; see $log"
  release_policy app-ci "$ROOT" "$commit" >/dev/null || die "the checks passed, but a release would not accept the record; is gh signed in as the maintainer?"
  say "The native checks passed on ${commit:0:7}."
}

cmd_check() {
  local commit
  [ "${GITHUB_ACTIONS:-}" != true ] || die "check runs on the maintainer's Mac, not on GitHub"
  take_lock
  git -C "$ROOT" fetch --quiet origin main
  commit="$(git -C "$ROOT" rev-parse origin/main)"
  native_checks "$commit"
  say "A release of exactly this commit can start; keep main still until its tag."
}

# Whatever has not passed on the commit yet, beside the build.
checks_beside_build() { # <commit> <--full, --skip-checks or empty>
  local covered
  export_commit "$1" "$WORK_ROOT/checks/src"
  require_core_ci "$1" "$WORK_ROOT/checks/src"
  if [ "$2" = --skip-checks ]; then say "Skipping the native checks: --skip-checks (the maintainer's call). The smoke test still runs."
  elif [ "$2" != --full ] && covered="$(app_ci_covering "$1")"; then
    say "The native checks already passed for ${covered:0:7}, with the same inputs; not running them again (--full does)."
  else native_checks "$1" "$2"; fi
}

notes_template() {
  printf '%s\n' "<One sentence naming the release, e.g. TinySift <version> for Mac.>" "" \
    "- <User-visible change>" "" \
    "Requirements: macOS 14 or newer, Apple silicon or Intel. Signed with a Developer ID certificate and notarized by Apple." "" \
    "<Optional: **What the app sends:** paragraph whenever network behaviour changes.>"
}

cmd_prepare() {
  local version="$1" full="" commit build dir src flag began=$SECONDS
  shift
  for flag in "$@"; do
    case "$flag" in --full) full=--full ;; --skip-checks) full=--skip-checks ;; --local) ;; *) die "unknown option '$flag'" ;; esac
  done
  check_version "$version"
  take_lock
  dir="$WORK_ROOT/$version"; src="$WORK_ROOT/src"
  [ -n "${TINY_LIVE_FEED:-}" ] || site_repo_root >/dev/null
  git -C "$ROOT" fetch --quiet origin main
  commit="${TINY_RELEASE_COMMIT:-$(git -C "$ROOT" rev-parse origin/main)}"
  [[ "$commit" =~ ^[0-9a-f]{40}$ ]] || die "TINY_RELEASE_COMMIT must be a full commit SHA, got '$commit'"
  git -C "$ROOT" merge-base --is-ancestor "$commit" origin/main || die "$commit is not on origin/main"
  mkdir -p "$dir"
  if [ -n "${TINY_LIVE_FEED:-}" ]; then fetch_live_feed "$dir/live-feed.xml"
  else git -C "$SITE_DIR" fetch --quiet origin main; fi
  export_commit "$commit" "$src"
  if [ "${GITHUB_ACTIONS:-}" = true ]; then
    require_core_ci "$commit" "$src"
    if [ "$full" = --skip-checks ]; then say "Skipping the native checks: --skip-checks (the maintainer's call). The smoke test still runs."
    else app_ci_covering "$commit" >/dev/null || die "the native checks did not pass for ${commit:0:7}; run on the maintainer's Mac: $0 check"; fi
  fi
  preflight "$version" "$src" "$commit"
  is_newer "$version" "$(feed_version)" && ! gh release view "app-v$version" -R "$RELEASES_REPO" >/dev/null 2>&1 \
    || die "the version checks above failed"
  build=$(( $(feed_build) + 1 ))
  rm -f "$dir/TinySift-$version.dmg"
  printf '%s\n' "$commit" > "$dir/commit"
  if [ "${GITHUB_ACTIONS:-}" != true ]; then
    # set -m gives the job its own process group, so stop_checks reaches what it started. Without it a background job ignores SIGINT, and
    # so do the commands the Rust tests start and interrupt: three of them fail.
    set -m
    checks_beside_build "$commit" "$full" < /dev/null &
    CHECKS_JOB=$!
    set +m
  fi
  prepare_on_mac "$version" "$build" "$src" "$dir" "$commit"
  say "Built, signed and notarized after $((SECONDS - began)) s."
  if [ -n "$CHECKS_JOB" ]; then
    wait "$CHECKS_JOB" || { CHECKS_JOB=""; die "the checks beside the build failed (above), so there is no DMG to publish"; }
    CHECKS_JOB=""
    say "Checks done after $((SECONDS - began)) s."
  fi
  # Only now: publish takes whatever DMG is here.
  cp "$src/macos/.build/dmg/TinySift-$version.dmg" "$dir/"
  [ -f "$dir/notes.md" ] || notes_template > "$dir/notes.md"
  verify_dmg "$version" "$dir"
  say "" "Ready for approval: TinySift $version (build $DMG_BUILD) from ${commit:0:7}" \
    "DMG: $dir/TinySift-$version.dmg" "SHA-256: $DMG_SHA" "Notes to finish: $dir/notes.md" \
    "Next: $0 publish $version --dry-run, then $0 publish $version"
}

plist_value() { /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null || true; }

# The feed and update key values a bundle carries, one `key=value` per line, empty when absent.
bundle_settings() {
  local key
  for key in SUFeedURL SUPublicEDKey; do
    printf '%s=%s\n' "$key" "$(plist_value "$1" "$key")"
  done
}

# The same values from the commit's Updates.plist.
commit_settings() {
  local updates="$1/macos/Resources/Updates.plist"
  printf 'SUFeedURL=%s\nSUPublicEDKey=%s\n' "$(plist_value "$updates" SUFeedURL)" "$(plist_value "$updates" SUPublicEDKey)"
}

# Checks the DMG that will ship, not the build that made it.
verify_dmg() {
  local version="$1" dir="$2" dmg mount plist has_license=0 has_notices=0
  dmg="$dir/TinySift-$version.dmg"
  [ -f "$dmg" ] || die "missing $dmg; run: $0 prepare $version"
  codesign --verify --strict "$dmg"
  xcrun stapler validate "$dmg" >/dev/null || die "$dmg is not notarized and stapled"
  spctl -a -t open --context context:primary-signature "$dmg" 2>/dev/null || die "Gatekeeper rejects $dmg"
  mount="$(mktemp -d)"
  ACTIVE_MOUNT="$mount"
  hdiutil attach -readonly -nobrowse -mountpoint "$mount" "$dmg" >/dev/null
  plist="$mount/TinySift.app/Contents/Info.plist"
  # One processor per call: the lipo in Xcode 27.3 reads a second name as another input file and fails.
  { lipo "$mount/TinySift.app/Contents/MacOS/Tiny" -verify_arch arm64 && lipo "$mount/TinySift.app/Contents/MacOS/Tiny" -verify_arch x86_64; } ||
    die "the DMG's app does not run on both Apple silicon and Intel; run: $0 prepare $version"
  DMG_VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")"
  DMG_BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")"
  DMG_COMMIT="$(cat "$mount/TinySift.app/Contents/Resources/core-revision")"
  DMG_SETTINGS="$(bundle_settings "$plist")"
  [ -s "$mount/LICENSE" ] && has_license=1
  [ -s "$mount/THIRD-PARTY-NOTICES.md" ] && has_notices=1
  cleanup_mount
  [ "$has_license" = 1 ] || die "the DMG is missing LICENSE"
  [ "$has_notices" = 1 ] || die "the DMG is missing THIRD-PARTY-NOTICES.md"
  [ "$DMG_SETTINGS" = "$(commit_settings "$WORK_ROOT/src")" ] \
    || die "the DMG's SUFeedURL or SUPublicEDKey differ from its commit's Updates.plist"
  [ "$DMG_VERSION" = "$version" ] || die "the DMG holds version $DMG_VERSION, not $version"
  [ "$DMG_COMMIT" = "$(cat "$dir/commit")" ] || die "the DMG's recorded commit ($DMG_COMMIT) differs from $(cat "$dir/commit")"
  DMG_SHA="$(shasum -a 256 "$dmg" | cut -d' ' -f1)"
}

cmd_ship() {
  local version="$1" dir
  check_version "$version"
  dir="$WORK_ROOT/$version"
  git -C "$ROOT" fetch --quiet origin main
  if [ -f "$dir/TinySift-$version.dmg" ] && [ "$(cat "$dir/commit" 2>/dev/null)" = "$(git -C "$ROOT" rev-parse origin/main)" ]; then
    say "TinySift $version is already prepared from origin/main."
  else cmd_prepare "$version"; fi
  if grep -q '<' "$dir/notes.md"; then
    say "" "Finish the placeholders in $dir/notes.md, then run: $0 ship $version"; return
  fi
  cmd_publish "$version" --dry-run
  say "" "Nothing is published yet. To ship exactly this: $0 publish $version"
}

cmd_publish() {
  local version="$1" dry="${2:-}" dir src dmg notes feed_dir url webhook message cask cask_sha new_cask commit feed_path releases_path dmg_bytes
  if [ "$#" -gt 2 ] || { [ -n "$dry" ] && [ "$dry" != --dry-run ]; }; then
    die "usage: $0 publish <version> [--dry-run]"
  fi
  check_version "$version"
  take_lock
  dir="$WORK_ROOT/$version"; src="$WORK_ROOT/src"; dmg="$dir/TinySift-$version.dmg"
  [ -f "$dir/commit" ] || die "nothing prepared for $version; run: $0 prepare $version"
  site_repo_root >/dev/null
  commit="$(cat "$dir/commit")"
  git -C "$ROOT" fetch --quiet origin main
  git -C "$ROOT" merge-base --is-ancestor "$commit" origin/main || die "$commit is not on origin/main"
  git -C "$SITE_DIR" fetch --quiet origin main
  export_commit "$commit" "$src"
  require_core_ci "$commit" "$src"
  verify_dmg "$version" "$dir"
  grep -q '<' "$dir/notes.md" && die "finish the placeholders in $dir/notes.md first"
  notes="$dir/notes-final.md"
  {
    cat "$dir/notes.md"
    printf '\nCorresponding source (GPL-3.0-only): https://github.com/%s/tree/app-v%s (commit `%s`)\n' "$RELEASES_REPO" "$version" "$DMG_COMMIT"
    printf 'SHA-256: `%s`\n' "$DMG_SHA"
  } > "$notes"
  url="https://github.com/$RELEASES_REPO/releases/download/app-v$version/"
  # A feed signed with another key would leave every installed copy refusing the update.
  if [ -n "${TINY_SPARKLE_KEY_FILE:-}" ]; then
    [ "$(sparkle_public_key "$src")" = "$(plist_value "$src/macos/Resources/Updates.plist" SUPublicEDKey)" ] \
      || die "the Sparkle key in TINY_SPARKLE_KEY_FILE does not sign for SUPublicEDKey"
  fi
  message="**TinySift $version** is out. Open TinySift and choose *Check for Updates*, or download it here: https://github.com/$RELEASES_REPO/releases/tag/app-v$version"

  # Update feed, signed with the keychain's Sparkle key; built before anything is published.
  feed_dir="$dir/feed"; rm -rf "$feed_dir"; mkdir -p "$feed_dir"; cp "$dmg" "$feed_dir/"
  # generate_appcast pairs notes with an archive by file name. The update window shows them; the source link and hash stay on GitHub.
  cp "$dir/notes.md" "$feed_dir/TinySift-$version.md"
  "$(sparkle_bin "$src")/generate_appcast" "${SPARKLE_LOGIN[@]}" --download-url-prefix "$url" \
    --phased-rollout-interval "$(release_policy rollout-interval)" --embed-release-notes \
    -o "$feed_dir/appcast.xml" "$feed_dir" > "$dir/appcast.log" 2>&1 || die "generate_appcast failed; see $dir/appcast.log"
  DMG_BYTES="$(wc -c < "$dmg" | tr -d ' ')"
  DMG_SIG="$(release_policy verify-feed "$feed_dir/appcast.xml" "$version" "$DMG_BUILD" "${url}TinySift-${version}.dmg" "$DMG_BYTES" "$dir/notes.md")"

  cask="$(gh api "repos/$TAP_REPO/contents/$CASK_PATH" --jq .content | base64 -d)"
  cask_sha="$(gh api "repos/$TAP_REPO/contents/$CASK_PATH" --jq .sha)"
  new_cask="$(printf '%s\n' "$cask" | sed -E "s/^  version \".*\"/  version \"$version\"/; s/^  sha256 \".*\"/  sha256 \"$DMG_SHA\"/; /^  depends_on arch: :arm64$/d")"

  if [ "$dry" = --dry-run ]; then
    say "== Release notes ($RELEASES_REPO app-v$version, target $DMG_COMMIT)"; cat "$notes"
    say "" "== Feed change ($SITE_DIR)"; diff <(feed_on_main) "$feed_dir/appcast.xml" || true
    say "" "== Cask change"; diff <(printf '%s\n' "$cask") <(printf '%s\n' "$new_cask") || true
    say "" "== Discord"; say "$message"
    return
  fi

  publication_state "$version" >/dev/null
  # A publish killed during the upload leaves its draft, which hides the missing release from `gh release view`. Only this commit's goes.
  if [ "$(gh release view "app-v$version" -R "$RELEASES_REPO" --json isDraft,targetCommitish --jq '"\(.isDraft) \(.targetCommitish)"' 2>/dev/null)" = "true $DMG_COMMIT" ]; then
    say "removing the unfinished draft an earlier publish of app-v$version left"
    gh release delete "app-v$version" -R "$RELEASES_REPO" --yes
  fi
  if gh release view "app-v$version" -R "$RELEASES_REPO" >/dev/null 2>&1; then
    say "release app-v$version already exists; verifying provenance and /releases/latest"
  else
    # Full release (never prerelease) so GitHub's Latest badge and download links pick it up.
    gh release create "app-v$version" "$dmg" -R "$RELEASES_REPO" --target "$DMG_COMMIT" \
      --title "TinySift app $version" --notes-file "$notes"
  fi
  release_policy verify-release "$version" "$DMG_SHA" "$DMG_COMMIT"

  # The site's changelog data rides in the same commit as the feed; Vercel tests require releases.json and appcast.xml to match.
  local releases_json="$dir/releases.json"
  [ -f "$SITE_DIR/scripts/sync-releases.mjs" ] || die "missing $SITE_DIR/scripts/sync-releases.mjs; cannot refresh changelog"
  RELEASES_OUT="$releases_json" node "$SITE_DIR/scripts/sync-releases.mjs" >/dev/null \
    || die "failed to refresh releases.json from GitHub Releases; aborting before site push"
  python3 -c 'import json,sys; rows=json.load(open(sys.argv[1])); assert isinstance(rows,list) and rows and rows[0].get("version")==sys.argv[2]' \
    "$releases_json" "$version" \
    || die "refreshed releases.json does not list $version first; aborting before site push"

  feed_path="$(site_feed_path)"
  releases_path="$(site_releases_path)"

  # Each attempt rechecks the fetched feed and changelog in the site repo and commits with that exact main as its parent.
  # A competing publisher makes the push fail; its new feed must pass policy before any retry.
  local attempt index blob tree new state base policy
  for attempt in 1 2 3; do
    policy="$(publication_state "$version")"
    state="${policy%% *}"; base="${policy#* }"
    if [ "$state" = current ]; then say "the exact release is already in the feed and changelog"; break; fi
    index="$(mktemp)"
    GIT_INDEX_FILE="$index" git -C "$SITE_DIR" read-tree "$base"
    blob="$(git -C "$SITE_DIR" hash-object -w "$feed_dir/appcast.xml")"
    GIT_INDEX_FILE="$index" git -C "$SITE_DIR" update-index --cacheinfo "100644,$blob,$feed_path"
    if [ -n "$releases_json" ]; then
      GIT_INDEX_FILE="$index" git -C "$SITE_DIR" update-index --cacheinfo \
        "100644,$(git -C "$SITE_DIR" hash-object -w "$releases_json"),$releases_path"
    fi
    tree="$(GIT_INDEX_FILE="$index" git -C "$SITE_DIR" write-tree)"; rm -f "$index"
    new="$(git -C "$SITE_DIR" commit-tree "$tree" -p "$base" -m "feat(site): publish the $version update feed and changelog")"
    if git -C "$SITE_DIR" push --quiet origin "$new:refs/heads/main"; then say "feed published in ${new:0:7}"; break; fi
    [ "$attempt" = 3 ] && die "the feed push lost three races with main; rerun publish"
  done

  # Reload feed and cask together immediately before the CAS update, never use the preview's SHA.
  release_policy cask "$SITE_DIR" "$version" "$DMG_BUILD" "$DMG_SHA" "$DMG_COMMIT" "$DMG_BYTES" "$DMG_SIG" > "$dir/cask-update.json"
  if [ -s "$dir/cask-update.json" ]; then
    gh api -X PUT "repos/$TAP_REPO/contents/$CASK_PATH" --input "$dir/cask-update.json" >/dev/null
    say "cask updated to $version"
  else say "the exact release is already in the cask"; fi

  if [ -f "$dir/discord-posted" ]; then say "Discord already announced $version"
  elif webhook="$(security find-generic-password -s "$KEYCHAIN_SERVICE" -a "$DISCORD_ACCOUNT" -w 2>/dev/null)"; then
    jq -n --arg content "$message" '{content: $content, allowed_mentions: {parse: []}}' |
      curl -fsS -H "Content-Type: application/json" -d @- "$webhook" >/dev/null \
      && touch "$dir/discord-posted" && say "announced on Discord" || say "the Discord post failed; the release stands"
  else say "no Discord webhook in the keychain; announcement skipped"; fi
  local feed tries
  for feed in $FEED_URLS; do
    for tries in $(seq 120); do
      curl -fsS "$feed" | grep -q "<sparkle:shortVersionString>$version</sparkle:shortVersionString>" && break
      [ "$tries" = 120 ] && die "$feed still does not offer $version after 10 minutes; check the Vercel deploy"
      sleep 5
    done
    say "$feed offers $version"
  done
  say "Published TinySift $version: https://github.com/$RELEASES_REPO/releases/tag/app-v$version"
}

case "${1:-}" in
  doctor) git -C "$ROOT" fetch --quiet origin main; preflight "" "" "$(git -C "$ROOT" rev-parse origin/main)"; [ "$MISSING" = 0 ] ;;
  check) [ "$#" = 1 ] || usage; cmd_check ;;
  prepare) [ -n "${2:-}" ] || usage; cmd_prepare "${@:2}" ;;
  ship) [ -n "${2:-}" ] || usage; cmd_ship "$2" ;;
  publish) [ -n "${2:-}" ] || usage; cmd_publish "${@:2}" ;;
  *) usage ;;
esac
