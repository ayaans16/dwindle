#!/bin/sh
# Builds dwindle-core as a static library, generates its Swift bindings with
# UniFFI, and packages both for SwiftPM:
#   app/Frameworks/DwindleCoreFFI.xcframework  (static lib + C header + modulemap)
#   app/Sources/DwindleCore/dwindle_core.swift   (generated Swift API)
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
        cargo build --profile "$PROFILE" -p dwindle-core --target "$target"
        LIBS="$LIBS target/$target/$PROFILE/libdwindle_core.a"
    else
        echo "note: Rust target $target not installed; skipping it" >&2
    fi
done
# shellcheck disable=SC2086
lipo -create $LIBS -output "$OUT/libdwindle_core.a"
lipo -info "$OUT/libdwindle_core.a"

# Bindings come from the metadata in the host-arch dylib.
HOST="$(rustc -vV | sed -n 's/^host: //p')"
cargo run -q -p uniffi-bindgen -- generate \
    --library "target/$HOST/$PROFILE/libdwindle_core.dylib" \
    --language swift --out-dir "$OUT/bindings"

cp "$OUT/bindings/dwindle_coreFFI.h" "$OUT/headers/"
cp "$OUT/bindings/dwindle_coreFFI.modulemap" "$OUT/headers/module.modulemap"

rm -rf app/Frameworks/DwindleCoreFFI.xcframework
mkdir -p app/Frameworks
xcodebuild -create-xcframework \
    -library "$OUT/libdwindle_core.a" -headers "$OUT/headers" \
    -output app/Frameworks/DwindleCoreFFI.xcframework >/dev/null

mkdir -p app/Sources/DwindleCore
cp "$OUT/bindings/dwindle_core.swift" app/Sources/DwindleCore/dwindle_core.swift
echo "built app/Frameworks/DwindleCoreFFI.xcframework and app/Sources/DwindleCore/dwindle_core.swift"
