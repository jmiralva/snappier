#!/usr/bin/env bash
# Builds Snappier in release mode, assembles build/Snappier.app, and signs it
# with the "Snappier Local Signing" identity from scripts/setup-signing.sh.
set -euo pipefail

cd "$(dirname "$0")/.."

IDENTITY="Snappier Local Signing"
APP="build/Snappier.app"
BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' Resources/Info.plist)"

swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"
BIN="$BIN_DIR/Snappier"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Snappier"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# SwiftPM resource bundles (e.g. KeyboardShortcuts) must sit in Contents/Resources:
# the generated Bundle.module looks there first and has no .build fallback.
shopt -s nullglob
for bundle in "$BIN_DIR"/*.bundle; do
    ditto "$bundle" "$APP/Contents/Resources/$(basename "$bundle")"
done
shopt -u nullglob
if grep -qi keyboardshortcuts Package.resolved \
    && [[ ! -d "$APP/Contents/Resources/KeyboardShortcuts_KeyboardShortcuts.bundle" ]]; then
    echo "KeyboardShortcuts resource bundle was not copied" >&2
    exit 1
fi

if ! identities="$(security find-identity -p codesigning 2>&1)"; then
    echo "Could not list code-signing identities: $identities" >&2
    echo "If your login Keychain is locked, unlock it (Keychain Access) and try again." >&2
    exit 1
fi
SHA1="$(awk "/$IDENTITY/{print \$2; exit}" <<<"$identities")"
if [[ -z "$SHA1" ]]; then
    echo "No \"$IDENTITY\" identity found. Run scripts/setup-signing.sh first." >&2
    exit 1
fi

if ! output="$(codesign --force --timestamp=none -s "$SHA1" -i "$BUNDLE_ID" "$APP" 2>&1)"; then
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
        echo "The same error appears if the login Keychain is locked or a Keychain" >&2
        echo "prompt was answered with Deny: unlock the Keychain or choose Always Allow." >&2
    fi
    exit 1
fi

[[ -n "$output" ]] && echo "$output"
codesign --verify --strict --verbose=2 "$APP"
echo "Built and signed $APP"
