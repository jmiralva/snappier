#!/usr/bin/env bash
# Builds Snappier, replaces /Applications/Snappier.app with the new build, and
# launches it. Always test this installed copy, never the binary in .build.
set -euo pipefail

cd "$(dirname "$0")/.."

scripts/build.sh

pkill -x Snappier || true
for _ in $(seq 1 50); do
    pgrep -x Snappier >/dev/null || break
    sleep 0.1
done
if pgrep -x Snappier >/dev/null; then
    echo "Snappier is still running after 5 seconds. Quit it and try again." >&2
    exit 1
fi

rm -rf /Applications/Snappier.app
ditto build/Snappier.app /Applications/Snappier.app

# Forget the build copy so the login item can only start the installed app.
# Not fatal: it fails harmlessly when the build copy was never registered.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
    -u build/Snappier.app || true

open /Applications/Snappier.app
echo "Installed and launched /Applications/Snappier.app"
