#!/usr/bin/env bash
# Builds Snappier in release mode, assembles build/Snappier.app, and signs it
# with the "Snappier Local Signing" identity from scripts/setup-signing.sh.
set -euo pipefail

cd "$(dirname "$0")/.."

IDENTITY="Snappier Local Signing"
APP="build/Snappier.app"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/Snappier"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Snappier"
cp Resources/Info.plist "$APP/Contents/Info.plist"

SHA1="$(security find-identity -p codesigning | awk "/$IDENTITY/{print \$2; exit}")"
if [[ -z "$SHA1" ]]; then
    echo "No \"$IDENTITY\" identity found. Run scripts/setup-signing.sh first." >&2
    exit 1
fi

if ! output="$(codesign --force --timestamp=none -s "$SHA1" -i dev.snappier.app "$APP" 2>&1)"; then
    echo "$output" >&2
    if grep -qE 'CSSMERR_TP_NOT_TRUSTED|errSecInternalComponent' <<<"$output"; then
        # Export the public certificate (no private key) outside the repo so the
        # printed command works as-is.
        CER="${TMPDIR:-/tmp}"
        CER="${CER%/}/snappier-local-signing.cer"
        security find-certificate -c "$IDENTITY" -p >"$CER"
        echo >&2
        echo "macOS does not trust \"$IDENTITY\" for code signing yet. One-time fix" >&2
        echo "(asks for your password), then run the script again:" >&2
        echo >&2
        echo "    security add-trusted-cert -p codeSign \"$CER\"" >&2
        echo >&2
    fi
    exit 1
fi

[[ -n "$output" ]] && echo "$output"
echo "Built and signed $APP"
