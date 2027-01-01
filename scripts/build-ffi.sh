#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [ "$#" -ne 1 ] || [[ "$1" != /* ]] || [ "$1" = / ]; then
  printf 'Usage: %s /absolute/generated-output-directory\n' "$0" >&2
  exit 2
fi
GENERATED="$1"
RUSTC_VERSION="$(rustc -vV)"
NATIVE_TARGET="$(printf '%s\n' "$RUSTC_VERSION" | sed -n 's/^host: //p')"
cd "$ROOT"
mkdir -p "$GENERATED"
# The C code inside the archive (SQLite, BLAKE3) otherwise targets the build Mac's own macOS, newer than the oldest one the app supports
# (`platforms` in macos/Package.swift).
export MACOSX_DEPLOYMENT_TARGET=14.0
# TINY_UNIVERSAL=1 adds the other processor's code, so one app runs on Apple silicon and Intel. One cargo run builds both side by side.
TARGETS=(--target "$NATIVE_TARGET")
if [ "${TINY_UNIVERSAL:-0}" = 1 ]; then
  case "$NATIVE_TARGET" in
    aarch64-apple-darwin) OTHER_TARGET=x86_64-apple-darwin ;;
    x86_64-apple-darwin) OTHER_TARGET=aarch64-apple-darwin ;;
    *) printf 'TINY_UNIVERSAL needs a Mac, not %s.\n' "$NATIVE_TARGET" >&2; exit 1 ;;
  esac
  TARGETS+=(--target "$OTHER_TARGET")
fi
cargo build -p tiny-ffi --release --locked --target-dir "$ROOT/target" "${TARGETS[@]}" || {
  if [ "${TINY_UNIVERSAL:-0}" = 1 ]; then
    printf 'If the %s standard library is missing: rustup target add %s\n' "$OTHER_TARGET" "$OTHER_TARGET" >&2
  fi
  exit 1
}
# Keep bindgen and test-hooks out of the archive consumed by a native client.
cp "$ROOT/target/$NATIVE_TARGET/release/libtiny_ffi.a" "$GENERATED/libtiny_ffi.a"

bindgen_in() { # <target directory> <cargo command...>
  local target_dir="$1"
  shift
  cargo "$@" -p tiny-ffi --features bindgen --bin uniffi-bindgen --locked --target-dir "$target_dir" --target "$NATIVE_TARGET"
}
GENERATE=(generate --library "$GENERATED/libtiny_ffi.a" --language swift --out-dir "$GENERATED")
if [ -n "${TINY_FFI_CACHE_DIR:-}" ]; then
  # The generator's debug build takes about 1 GB, and what it writes depends on the archive it reads and on its own crates, not on
  # TinySift's code. So build-tiny-ffi.sh's cache keeps the one binary, and the build that made it is thrown away.
  # cargo tree is assigned first: a failure inside a pipe into a hash would still give a key.
  CRATES="$(cargo tree -p tiny-ffi --features bindgen -e normal,build --prefix none --locked --target "$NATIVE_TARGET")"
  BINDGEN_KEY="$(printf '%s\n' "$RUSTC_VERSION" "$CRATES" | sed 's| (/.*||' | cat - crates/tiny-ffi/src/bin/uniffi-bindgen.rs |
    shasum -a 256 | cut -c1-32)"
  BINDGEN="$TINY_FFI_CACHE_DIR/bindgen/$BINDGEN_KEY"
  WORK="$(mktemp -d "$TINY_FFI_CACHE_DIR/tmp.XXXXXX")"
  trap 'rm -rf "$WORK"' EXIT
  # Run a copy: another worktree may prune the cached one at any moment.
  if ! cp "$BINDGEN" "$WORK/uniffi-bindgen" 2>/dev/null; then
    bindgen_in "$WORK/target" build
    cp "$WORK/target/$NATIVE_TARGET/debug/uniffi-bindgen" "$WORK/uniffi-bindgen"
    # Renamed into place, so a second worktree never copies a half-written binary.
    mkdir -p "$TINY_FFI_CACHE_DIR/bindgen"
    cp "$WORK/uniffi-bindgen" "$WORK/publish"
    mv -f "$WORK/publish" "$BINDGEN"
  fi
  touch -c "$BINDGEN"
  "$WORK/uniffi-bindgen" "${GENERATE[@]}"
else
  bindgen_in "$ROOT/target" build
  "$ROOT/target/$NATIVE_TARGET/debug/uniffi-bindgen" "${GENERATE[@]}"
fi
cp "$GENERATED/tiny_ffiFFI.modulemap" "$GENERATED/module.modulemap"
# After the bindings, which are the same for both processors and are read from an archive of one.
if [ "${TINY_UNIVERSAL:-0}" = 1 ]; then
  lipo -create "$ROOT/target/$NATIVE_TARGET/release/libtiny_ffi.a" "$ROOT/target/$OTHER_TARGET/release/libtiny_ffi.a" \
    -output "$GENERATED/libtiny_ffi.a"
fi
printf 'Generated core bridge: %s\n' "$GENERATED"
