#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CORE="${TINY_CORE_PATH:-$ROOT}"
GENERATED="$ROOT/macos/Generated"
if [ ! -f "$CORE/Cargo.toml" ] || [ ! -x "$CORE/scripts/build-ffi.sh" ]; then
  printf 'Rust workspace missing at %s.\n' "$CORE" >&2
  exit 1
fi
CORE="$(cd "$CORE" && pwd -P)"
ACTUAL="$(git -C "$CORE" rev-parse --verify HEAD)"
TOP="$(git -C "$CORE" rev-parse --show-toplevel)"
if [ "$(cd "$TOP" && pwd -P)" != "$CORE" ]; then
  printf 'TINY_CORE_PATH must point to the repository root.\n' >&2
  exit 1
fi
DIRTY="$(git -C "$CORE" status --porcelain --untracked-files=all)"
require_clean_distribution() {
  if [ -n "$DIRTY" ]; then
    printf 'Distribution requires a clean working tree at %s.\n' "$ACTUAL" >&2
    exit 1
  fi
}
if [ "${TINY_DISTRIBUTION:-0}" = 1 ]; then require_clean_distribution; fi
printf 'Core revision: %s%s\n' "$ACTUAL" "${DIRTY:+ (local changes)}"
# Worktrees on one Mac share finished bridges, so one with unchanged Rust compiles none of it (about 1.7 GB in its target/).
# Off in a distribution build, which must come from the exact tree it names, and in CI, which has its own cache.
CACHE="${TINY_FFI_CACHE-$HOME/Library/Caches/tinysift-build}"
if [ "${TINY_DISTRIBUTION:-0}" = 1 ] || [ -n "${CI:-}" ]; then CACHE=""; fi
if [ -n "$CACHE" ] && [[ "$CACHE" != /* ]]; then
  printf 'TINY_FFI_CACHE must be an absolute path, or empty to turn the cache off.\n' >&2
  exit 1
fi
BRIDGE_FILES=(libtiny_ffi.a tiny_ffi.swift tiny_ffiFFI.h tiny_ffiFFI.modulemap module.modulemap)
# Everything the bridge is built from: the inputs ci.yml's key lists, as they are on disk (uncommitted and untracked files
# included), then the toolchain and the settings cargo reads from outside the checkout.
bridge_key() {
  (
    set -euo pipefail
    cd "$CORE"
    files="$(git -c core.quotePath=false ls-files --cached --others --exclude-standard -- crates/tiny-core crates/tiny-ffi Cargo.toml Cargo.lock .cargo \
      rust-toolchain rust-toolchain.toml scripts/build-ffi.sh scripts/build-tiny-ffi.sh | LC_ALL=C sort -u)"
    toolchain="$(rustc -vV)"
    {
      while IFS= read -r file; do
        # A deleted file is still in the index; leaving it out changes the key, as it should.
        if [ -f "$file" ]; then shasum -a 256 "$file"; fi
      done <<< "$files"
      printf '%s\n' "$toolchain"
      printf 'universal %s\n' "${TINY_UNIVERSAL:-0}"
      cc --version 2>/dev/null || true
      xcrun --show-sdk-version 2>/dev/null || true
      env | grep -E '^(RUSTC|RUSTFLAGS|CARGO_ENCODED_RUSTFLAGS|CARGO_(BUILD|PROFILE|TARGET)_|MACOSX_DEPLOYMENT_TARGET|SDKROOT|((HOST|TARGET)_)?(CC|CXX|CFLAGS|AR)|LIBSQLITE3_|SQLITE_)' |
        grep -vE '^CARGO_(BUILD_)?(TARGET|BUILD)_DIR=' | LC_ALL=C sort || true
      cargo_home="${CARGO_HOME:-$HOME/.cargo}"
      cat "$cargo_home/config.toml" "$cargo_home/config" 2>/dev/null || true
      # From the checkout itself up: its own config may be ignored by git and so missing from the list above.
      dir="$CORE"
      while :; do
        cat "${dir%/}/.cargo/config.toml" "${dir%/}/.cargo/config" 2>/dev/null || true
        if [ "$dir" = / ]; then break; fi
        dir="$(dirname "$dir")"
      done
    } | shasum -a 256 | cut -c1-32
  )
}
# On APFS `cp -c` clones: the copy takes no space until one side changes.
install_bridge() {
  local file
  mkdir -p "$GENERATED"
  for file in "${BRIDGE_FILES[@]}"; do
    if cmp -s "$1/$file" "$GENERATED/$file"; then continue; fi
    rm -f "$GENERATED/$file"
    cp -c "$1/$file" "$GENERATED/$file" 2>/dev/null || cp "$1/$file" "$GENERATED/$file" || return 1
    # A clone keeps the original's date; a build must see a new file.
    touch "$GENERATED/$file"
  done
}
restore_bridge() {
  local entry="$CACHE/bridge/$KEY" file
  [ -d "$entry" ] || return 1
  for file in "${BRIDGE_FILES[@]}"; do
    # Entries appear complete, so one with a file missing was damaged later: drop it, or it blocks its replacement.
    if [ ! -s "$entry/$file" ]; then rm -rf "$entry"; return 1; fi
  done
  touch -c "$entry" # Pruning drops the entries unused for longest; -c, as another worktree may have just dropped this one.
  install_bridge "$entry" || return 1
  printf 'Reusing the native bridge built from the same Rust inputs (%s)\n' "$KEY"
}
# Best effort: another worktree may prune the same entries, and that must not fail a build that worked.
prune_newest() { # <directory> <entries to keep>
  local name
  { ls -t "$1" 2>/dev/null || true; } | tail -n "+$(($2 + 1))" | while IFS= read -r name; do rm -rf "${1:?}/$name" || true; done
}
# CI restores macos/Generated from a cache keyed on the Rust inputs and sets TINY_FFI_REUSE=1 on a hit (ci.yml), so an unchanged core
# is not compiled again (~3 min a job). A distribution build always compiles: it must come from the exact tree it names.
# A bridge for one processor is never reused for a universal app.
# One processor per lipo call: the lipo in Xcode 27.3 reads a second name as another input file and fails.
holds_every_arch() {
  [ "${TINY_UNIVERSAL:-0}" != 1 ] ||
    { lipo "$GENERATED/libtiny_ffi.a" -verify_arch arm64 && lipo "$GENERATED/libtiny_ffi.a" -verify_arch x86_64; }
}
if [ "${TINY_FFI_REUSE:-0}" = 1 ] && [ "${TINY_DISTRIBUTION:-0}" != 1 ] && holds_every_arch &&
  [ -s "$GENERATED/libtiny_ffi.a" ] && [ -s "$GENERATED/tiny_ffi.swift" ] && [ -s "$GENERATED/module.modulemap" ]; then
  printf 'Reusing the cached native bridge in %s\n' "$GENERATED"
elif [ -n "$CACHE" ]; then
  KEY="$(bridge_key)"
  if ! restore_bridge; then
    mkdir -p "$CACHE/bridge"
    # A killed build leaves its folder behind; a day is far longer than any build takes.
    find "$CACHE" -mindepth 1 -maxdepth 1 -name 'tmp.*' -mtime +1 -exec rm -rf {} + 2>/dev/null || true
    STAGE="$(mktemp -d "$CACHE/tmp.XXXXXX")"
    trap 'rm -rf "$STAGE"' EXIT
    TINY_FFI_CACHE_DIR="$CACHE" "$CORE/scripts/build-ffi.sh" "$STAGE"
    install_bridge "$STAGE"
    # An edit made while cargo ran may or may not be in the archive, so only a build whose inputs held still is kept.
    if [ "$(bridge_key)" = "$KEY" ]; then
      # rename(2), not mv: mv would put the folder inside one that another worktree published meanwhile.
      python3 -c 'import os, sys; os.rename(sys.argv[1], sys.argv[2])' "$STAGE" "$CACHE/bridge/$KEY" 2>/dev/null || true
      prune_newest "$CACHE/bridge" 12
      prune_newest "$CACHE/bindgen" 3
    fi
    rm -rf "$STAGE"
  fi
else
  "$CORE/scripts/build-ffi.sh" "$GENERATED"
fi
# A distribution build must also fail if a writer changes the tree while FFI compiles.
if [ "${TINY_DISTRIBUTION:-0}" = 1 ]; then
  AFTER_HEAD="$(git -C "$CORE" rev-parse --verify HEAD)"
  DIRTY="$(git -C "$CORE" status --porcelain --untracked-files=all)"
  if [ "$AFTER_HEAD" != "$ACTUAL" ]; then
    printf 'Distribution HEAD moved during build (%s -> %s).\n' "$ACTUAL" "$AFTER_HEAD" >&2
    exit 1
  fi
  require_clean_distribution
fi
cp "$GENERATED/tiny_ffi.swift" "$ROOT/macos/Sources/TinyEngine/tiny_ffi.swift"
# A development bundle built from local changes must not name a clean commit.
printf '%s%s\n' "$ACTUAL" "${DIRTY:+-dirty}" > "$GENERATED/core-revision"
printf 'Generated native bridge: %s\n' "$GENERATED"
