#!/bin/bash
# Build the Rust ring core and drop it in Vendor/, where project.yml expects it:
#   Vendor/OuraCore.xcframework        static lib, device + simulator slices
#   Vendor/Generated/oura_core.swift   UniFFI Swift bindings
#
# The core is open_health's `oura-core` crate (MIT), which wraps the open_oura protocol,
# sync and analysis crates. Point OPEN_HEALTH_DIR at a checkout; it defaults to
# ../../open_health (a checkout beside the sleepywear folder).
set -euo pipefail
cd "$(dirname "$0")/.."
REPO="$PWD"
OPEN_HEALTH_DIR="${OPEN_HEALTH_DIR:-$REPO/../../open_health}"

[ -d "$OPEN_HEALTH_DIR/crates/oura-core" ] || {
  echo "open_health checkout not found at $OPEN_HEALTH_DIR (set OPEN_HEALTH_DIR)" >&2
  exit 1
}
# Homebrew's rustup is keg-only; the iOS targets need it ahead of Homebrew's rust.
[ -d /opt/homebrew/opt/rustup/bin ] && PATH="/opt/homebrew/opt/rustup/bin:$PATH"

"$OPEN_HEALTH_DIR/apps/ios/build-xcframework.sh"

rm -rf "$REPO/Vendor/OuraCore.xcframework"
mkdir -p "$REPO/Vendor/Generated"
cp -Rf "$OPEN_HEALTH_DIR/apps/ios/OuraCore.xcframework" "$REPO/Vendor/"
cp -f "$OPEN_HEALTH_DIR/apps/ios/generated/oura_core.swift" "$REPO/Vendor/Generated/"
echo "✓ core at $(git -C "$OPEN_HEALTH_DIR" rev-parse --short HEAD) → $REPO/Vendor"
