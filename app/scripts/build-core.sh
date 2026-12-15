#!/bin/sh
# Builds clippy-core as a static library, generates its Swift bindings with
# UniFFI, and packages both for SwiftPM:
#   app/Frameworks/ClippyCoreFFI.xcframework  (static lib + C header + modulemap)
#   app/Sources/ClippyCore/clippy_core.swift   (generated Swift API)
# Run it after any change to core/ and before `swift build --package-path app`.
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$ROOT"

PROFILE="${PROFILE:-release}"
OUT="app/build/core"
rm -rf "$OUT"
mkdir -p "$OUT/headers"

# Build for every installed macOS target, then merge into one universal lib.
LIBS=""
for target in aarch64-apple-darwin x86_64-apple-darwin; do
    if rustup target list --installed | grep -qx "$target"; then
        cargo build --profile "$PROFILE" -p clippy-core --target "$target"
        LIBS="$LIBS target/$target/$PROFILE/libclippy_core.a"
    else
        echo "note: Rust target $target not installed; skipping it" >&2
    fi
done
# shellcheck disable=SC2086
lipo -create $LIBS -output "$OUT/libclippy_core.a"
lipo -info "$OUT/libclippy_core.a"

# Bindings come from the metadata in the host-arch dylib.
HOST="$(rustc -vV | sed -n 's/^host: //p')"
cargo run -q -p uniffi-bindgen -- generate \
    --library "target/$HOST/$PROFILE/libclippy_core.dylib" \
    --language swift --out-dir "$OUT/bindings"

cp "$OUT/bindings/clippy_coreFFI.h" "$OUT/headers/"
cp "$OUT/bindings/clippy_coreFFI.modulemap" "$OUT/headers/module.modulemap"

rm -rf app/Frameworks/ClippyCoreFFI.xcframework
mkdir -p app/Frameworks
xcodebuild -create-xcframework \
    -library "$OUT/libclippy_core.a" -headers "$OUT/headers" \
    -output app/Frameworks/ClippyCoreFFI.xcframework >/dev/null

mkdir -p app/Sources/ClippyCore
cp "$OUT/bindings/clippy_core.swift" app/Sources/ClippyCore/clippy_core.swift
echo "built app/Frameworks/ClippyCoreFFI.xcframework and app/Sources/ClippyCore/clippy_core.swift"
