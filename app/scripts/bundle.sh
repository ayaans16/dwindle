#!/bin/sh
# Wraps a SwiftPM executable in a minimal, ad-hoc signed menu bar .app with the
# app icon. Usage: bundle.sh <product> <bundle id> <display name>
# Env: CODESIGN_IDENTITY (default: ad-hoc), CODESIGN_FLAGS (extra codesign
# options, e.g. "--options runtime --timestamp" for a release), VERSION (default
# 0.1.0), BUILD_NUMBER (default 1), UNIVERSAL=1 (build for Apple silicon and
# Intel; needs `rustup target add x86_64-apple-darwin` before build-core.sh).
set -eu
PRODUCT="$1"
BUNDLE_ID="$2"
NAME="$3"
VERSION="${VERSION:-0.1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
cd "$(dirname "$0")/.."

if [ "${UNIVERSAL:-0}" = 1 ]; then
    # One build per architecture, then lipo. Passing both --arch flags at once
    # fails to link the static core library with Xcode 26's SwiftPM. Each build
    # is copied out first, because Xcode 27 writes both to the same path.
    mkdir -p build
    for arch in arm64 x86_64; do
        swift build -c release --arch "$arch" --product "$PRODUCT"
        cp "$(swift build -c release --arch "$arch" --show-bin-path)/$PRODUCT" "build/$PRODUCT-$arch"
    done
    BIN="build/$PRODUCT-universal"
    lipo -create "build/$PRODUCT-arm64" "build/$PRODUCT-x86_64" -output "$BIN"
    rm -f "build/$PRODUCT-arm64" "build/$PRODUCT-x86_64"
else
    swift build -c release --product "$PRODUCT"
    BIN="$(swift build -c release --show-bin-path)/$PRODUCT"
fi

APP="build/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/$PRODUCT"

# App icon: Resources/AppIcon.png (1024x1024) -> AppIcon.icns with every size macOS asks for.
ICONSET="build/$NAME.iconset"
rm -rf "$ICONSET"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" Resources/AppIcon.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleName</key><string>$NAME</string>
    <key>CFBundleDisplayName</key><string>$NAME</string>
    <key>CFBundleExecutable</key><string>$PRODUCT</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
# Ad-hoc by default. macOS ties an ad-hoc app's Accessibility grant to that
# exact build, so the paste guard loses its permission on every rebuild. Set
# CODESIGN_IDENTITY (e.g. "Apple Development") to keep grants across rebuilds.
# shellcheck disable=SC2086 # CODESIGN_FLAGS is a list of options
codesign --force ${CODESIGN_FLAGS:-} --sign "${CODESIGN_IDENTITY:--}" "$APP"
echo "built $APP"
