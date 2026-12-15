#!/bin/sh
# Builds the M0 spike as its own .app so macOS attributes pasteboard access to
# the spike itself, not to the terminal that launched it. Its separate bundle id
# keeps test privacy decisions away from the real app's.
set -eu
exec "$(dirname "$0")/bundle.sh" DwindleSpike dev.dwindle.spike DwindleSpike
