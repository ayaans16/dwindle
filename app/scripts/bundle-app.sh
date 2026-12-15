#!/bin/sh
# Builds clippy-core, then the Clippy menu bar app as app/build/Clippy.app.
set -eu
DIR="$(dirname "$0")"
"$DIR/build-core.sh"
exec "$DIR/bundle.sh" Clippy com.ayaanshaikh.clippy Clippy
