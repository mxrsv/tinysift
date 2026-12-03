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
"$CORE/scripts/build-ffi.sh" "$GENERATED"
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
