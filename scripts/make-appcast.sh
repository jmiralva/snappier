#!/usr/bin/env bash
# Writes build/appcast.xml, the feed Sparkle reads to find updates, for the
# Snappier.dmg that scripts/package-dmg.sh just built. Attach both files to the
# GitHub release: installed copies read
# https://github.com/jmiralva/snappier/releases/latest/download/appcast.xml
# (SUFeedURL in Info.plist), so the newest release's appcast.xml is the feed.
#
# The DMG is signed with Sparkle's EdDSA private key, which lives only in the
# login Keychain of the Mac that makes releases (account "dev.snappier.app",
# created once with Sparkle's generate_keys). Snappier rejects any update whose
# signature doesn't match SUPublicEDKey in Info.plist. Losing the private key
# means installed copies can never auto-update again, so keep a backup:
#
#     .build/artifacts/sparkle/Sparkle/bin/generate_keys --account dev.snappier.app -x <file>
#
# Usage: scripts/make-appcast.sh [release-notes.html]
#   The optional file is an HTML fragment shown in the update window. Without
#   it the window shows a link to the release on GitHub.
#   SNAPPIER_DOWNLOAD_URL overrides where the feed says the DMG is (for testing
#   against a local server).
set -euo pipefail

cd "$(dirname "$0")/.."

APP="build/Snappier.app"
DMG="build/Snappier.dmg"
FEED="build/appcast.xml"
ACCOUNT="dev.snappier.app"
SIGN_UPDATE=".build/artifacts/sparkle/Sparkle/bin/sign_update"
NOTES="${1:-}"

for file in "$APP" "$DMG" "$SIGN_UPDATE"; do
    if [[ ! -e "$file" ]]; then
        echo "$file is missing: run scripts/package-dmg.sh first." >&2
        exit 1
    fi
done

plist() { /usr/libexec/PlistBuddy -c "Print :$1" "$APP/Contents/Info.plist"; }
VERSION="$(plist CFBundleShortVersionString)"
BUILD="$(plist CFBundleVersion)"
MIN_SYSTEM="$(plist LSMinimumSystemVersion)"
RELEASE_URL="https://github.com/jmiralva/snappier/releases/tag/v$VERSION"
DOWNLOAD_URL="${SNAPPIER_DOWNLOAD_URL:-https://github.com/jmiralva/snappier/releases/download/v$VERSION/Snappier.dmg}"

# Prints: sparkle:edSignature="..." length="..."
if ! SIGNATURE="$("$SIGN_UPDATE" --account "$ACCOUNT" "$DMG")"; then
    echo "Could not sign $DMG with the \"$ACCOUNT\" key from the Keychain." >&2
    exit 1
fi

if [[ -n "$NOTES" ]]; then
    DESCRIPTION="$(cat "$NOTES")"
else
    DESCRIPTION="<p>See what's new in <a href=\"$RELEASE_URL\">Snappier $VERSION</a>.</p>"
fi
if [[ "$DESCRIPTION" == *"]]>"* ]]; then
    echo "Release notes can't contain ]]>." >&2
    exit 1
fi

PUB_DATE="$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')"

cat >"$FEED" <<EOF
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
    <channel>
        <title>Snappier</title>
        <link>https://jmiralva.github.io/snappier/</link>
        <item>
            <title>Snappier $VERSION</title>
            <pubDate>$PUB_DATE</pubDate>
            <sparkle:version>$BUILD</sparkle:version>
            <sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
            <sparkle:minimumSystemVersion>$MIN_SYSTEM</sparkle:minimumSystemVersion>
            <sparkle:fullReleaseNotesLink>$RELEASE_URL</sparkle:fullReleaseNotesLink>
            <description><![CDATA[$DESCRIPTION]]></description>
            <enclosure url="$DOWNLOAD_URL" type="application/octet-stream" $SIGNATURE/>
        </item>
    </channel>
</rss>
EOF

xmllint --noout "$FEED"
echo "Wrote $FEED (Snappier $VERSION, build $BUILD)"
