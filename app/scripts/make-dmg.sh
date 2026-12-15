#!/bin/sh
# Builds a release Dwindle.app (hardened runtime, secure timestamp), wraps it in
# a signed DMG with an Applications shortcut, and notarizes it when it can.
#
#   CODESIGN_IDENTITY="Developer ID Application: <name> (<team>)" \
#   NOTARY_PROFILE=<profile> VERSION=0.1.0 app/scripts/make-dmg.sh
#
# Env:
#   CODESIGN_IDENTITY  required. A "Developer ID Application" identity for a
#                      release; "Apple Development" makes a DMG that only opens
#                      on Macs registered to your team (fine for a local test).
#   NOTARY_PROFILE     optional. A notarytool keychain profile, created once with
#                      `xcrun notarytool store-credentials <name>`. When set, the
#                      DMG is notarized and the ticket stapled to it.
#   VERSION, BUILD_NUMBER  passed to the Info.plist (defaults 0.1.0 and 1).
#
# The app is universal (Apple silicon and Intel). Needs the Intel Rust target
# once: `rustup target add x86_64-apple-darwin`.
set -eu
cd "$(dirname "$0")/.."

: "${CODESIGN_IDENTITY:?set CODESIGN_IDENTITY, e.g. \"Developer ID Application: Your Name (TEAMID)\"}"
VERSION="${VERSION:-0.1.0}"
export CODESIGN_IDENTITY VERSION
export CODESIGN_FLAGS="--options runtime --timestamp"
export UNIVERSAL=1
if ! rustup target list --installed | grep -qx x86_64-apple-darwin; then
    echo "error: run 'rustup target add x86_64-apple-darwin' first; release builds are universal" >&2
    exit 1
fi

scripts/bundle-app.sh
codesign --verify --strict --deep build/Dwindle.app

DMG="build/Dwindle-$VERSION.dmg"
STAGING="build/dmg"
rm -rf "$STAGING" "$DMG"
mkdir -p "$STAGING"
cp -R build/Dwindle.app "$STAGING/"
ln -s /Applications "$STAGING/Applications"
hdiutil create -quiet -volname "Dwindle" -srcfolder "$STAGING" -fs HFS+ -format UDZO -ov "$DMG"
rm -rf "$STAGING"
codesign --force --timestamp --sign "$CODESIGN_IDENTITY" "$DMG"
codesign --verify --strict "$DMG"

case "$CODESIGN_IDENTITY" in
    "Developer ID Application"*) ;;
    *)
        echo "built $DMG, signed with \"$CODESIGN_IDENTITY\": not notarizable."
        echo "Gatekeeper on other Macs will block it; use a Developer ID Application identity for a release."
        exit 0
        ;;
esac

if [ -z "${NOTARY_PROFILE:-}" ]; then
    echo "built $DMG, signed but not notarized (set NOTARY_PROFILE to notarize)."
    exit 0
fi
xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$DMG"
spctl --assess --type open --context context:primary-signature --verbose "$DMG"
echo "built, notarized and stapled $DMG"
