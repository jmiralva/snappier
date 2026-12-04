#!/usr/bin/env bash
# Builds and signs Snappier, then packages it as build/Snappier.dmg: a disk
# image whose window shows Snappier.app, an arrow, and a shortcut to
# /Applications, so installing is a drag. The window layout is in
# scripts/dmg-settings.py and the background in Resources/dmg/.
#
# Signing follows scripts/build.sh: the self-signed "Snappier Local Signing"
# identity by default, or SNAPPIER_SIGN_IDENTITY. Keep releases on one identity:
# macOS ties the Screen Recording permission to it, so changing it makes every
# user grant the permission again.
#
# Notarization runs only when SNAPPIER_NOTARY_PROFILE names a notarytool
# Keychain profile (create one with `xcrun notarytool store-credentials`), and
# needs a Developer ID identity. Without it the DMG is not notarized and macOS
# asks users to approve Snappier once in System Settings.
#
# It also writes build/appcast.xml (scripts/make-appcast.sh), the auto-update
# feed. Publish a release with both files:
#
#     gh release create vX.Y.Z build/Snappier.dmg build/appcast.xml
#
# SNAPPIER_RELEASE_NOTES can name an HTML fragment for the update window.
set -euo pipefail

cd "$(dirname "$0")/.."

IDENTITY="${SNAPPIER_SIGN_IDENTITY:-Snappier Local Signing}"
NOTARY_PROFILE="${SNAPPIER_NOTARY_PROFILE:-}"
DEVELOPER_ID=false
[[ "$IDENTITY" == "Developer ID Application"* ]] && DEVELOPER_ID=true

if [[ -n "$NOTARY_PROFILE" && "$DEVELOPER_ID" == false ]]; then
    echo "SNAPPIER_NOTARY_PROFILE is set, but Apple only notarizes apps signed with a" >&2
    echo "Developer ID. Set SNAPPIER_SIGN_IDENTITY to your \"Developer ID Application: ...\" identity." >&2
    exit 1
fi

scripts/build.sh

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' build/Snappier.app/Contents/Info.plist)"
# A fixed name keeps the download link stable across releases:
# https://github.com/jmiralva/snappier/releases/latest/download/Snappier.dmg
DMG="build/Snappier.dmg"

# dmgbuild lays out the window (background, icon positions) without scripting
# Finder. It lives in a private virtualenv under build/, created on first use.
DMGBUILD_VERSION="2.0.0"
VENV="build/.dmgbuild-venv"
if ! "$VENV/bin/dmgbuild" --help >/dev/null 2>&1 \
    || [[ "$("$VENV/bin/pip" show dmgbuild 2>/dev/null | awk '/^Version:/{print $2}')" != "$DMGBUILD_VERSION" ]]; then
    rm -rf "$VENV"
    python3 -m venv "$VENV"
    "$VENV/bin/pip" install --quiet --disable-pip-version-check "dmgbuild==$DMGBUILD_VERSION"
fi

rm -f "$DMG"
"$VENV/bin/dmgbuild" -s scripts/dmg-settings.py \
    -D app="$PWD/build/Snappier.app" -D root="$PWD" \
    "Snappier" "$DMG"

if [[ "$DEVELOPER_ID" == true ]]; then
    SHA1="$(security find-identity -p codesigning | awk -v id="$IDENTITY" 'index($0, id) {print $2; exit}')"
    codesign --force --timestamp -s "$SHA1" "$DMG"
fi

if [[ -n "$NOTARY_PROFILE" ]]; then
    echo "Submitting $DMG for notarization (this usually takes a few minutes)..."
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"
else
    echo "Not notarized: set SNAPPIER_NOTARY_PROFILE to notarize."
fi

hdiutil verify -quiet "$DMG"
echo "Packaged $DMG (Snappier $VERSION)"
shasum -a 256 "$DMG"

# The update feed signs the DMG as it is now, so it comes last: anything that
# changes the DMG afterwards (signing, stapling) would break the signature.
scripts/make-appcast.sh "${SNAPPIER_RELEASE_NOTES:-}"
