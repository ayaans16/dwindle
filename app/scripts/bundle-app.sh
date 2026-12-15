#!/bin/sh
# Builds dwindle-core, then the Dwindle menu bar app as app/build/Dwindle.app.
set -eu
DIR="$(dirname "$0")"
"$DIR/build-core.sh"
exec "$DIR/bundle.sh" Dwindle com.ayaanshaikh.dwindle Dwindle
