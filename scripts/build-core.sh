#!/bin/bash
# Build the Rust ring core and drop it in Vendor/, where project.yml expects it:
#   Vendor/RingCore.xcframework   one static lib (device + simulator slices)
#   Vendor/Generated/*.swift      UniFFI Swift bindings, one file per Rust crate
#
# The library is `core/` (sleepywear-core), which adds measurement control and
# re-exports open_health's `oura-core` (MIT): pairing, sync and summaries. Both are
# fetched by cargo at the revisions pinned in core/Cargo.toml; no sibling checkout needed.
set -euo pipefail
cd "$(dirname "$0")/.."
REPO="$PWD"
OUT="$REPO/Vendor"
HEADERS="$OUT/headers"
LIB="libsleepywear_core.a"

# Homebrew's rustup is keg-only; the iOS targets need it ahead of Homebrew's rust.
[ -d /opt/homebrew/opt/rustup/bin ] && PATH="/opt/homebrew/opt/rustup/bin:$PATH"
for target in aarch64-apple-ios aarch64-apple-ios-sim; do
  rustup target list --installed | grep -qx "$target" || rustup target add "$target"
done

cd "$REPO/core"
echo "==> Swift bindings"
cargo build
rm -rf "$OUT/Generated" "$HEADERS"
mkdir -p "$OUT/Generated" "$HEADERS"
cargo run --bin uniffi-bindgen -- generate \
  --library target/debug/libsleepywear_core.dylib --language swift --out-dir "$OUT/Generated"
# The C headers belong with the library; one module map covers both crates.
mv "$OUT"/Generated/*.h "$HEADERS/"
awk 1 "$OUT"/Generated/*.modulemap > "$HEADERS/module.modulemap"
rm -f "$OUT"/Generated/*.modulemap

echo "==> static library for device + simulator"
cargo build --release --target aarch64-apple-ios
cargo build --release --target aarch64-apple-ios-sim

rm -rf "$OUT/RingCore.xcframework" "$OUT/OuraCore.xcframework"
xcodebuild -create-xcframework \
  -library "target/aarch64-apple-ios/release/$LIB" -headers "$HEADERS" \
  -library "target/aarch64-apple-ios-sim/release/$LIB" -headers "$HEADERS" \
  -output "$OUT/RingCore.xcframework"
echo "✓ $OUT/RingCore.xcframework"
