#!/usr/bin/env bash
# Creates the self-signed "Snappier Local Signing" code-signing identity in the
# login Keychain. Safe to run more than once: it does nothing if the identity
# already exists. The certificate and key never touch the repo.
set -euo pipefail

cd "$(dirname "$0")/.."

IDENTITY="Snappier Local Signing"
OPENSSL="$(brew --prefix)/bin/openssl"

if ! "$OPENSSL" version 2>/dev/null | grep -q '^OpenSSL 3'; then
    echo "Homebrew OpenSSL 3 is required at $OPENSSL (run: brew install openssl@3)." >&2
    exit 1
fi

# No -v: an untrusted self-signed identity counts as invalid but still exists.
identities="$(security find-identity -p codesigning)"
if grep -q "$IDENTITY" <<<"$identities"; then
    echo "Already set up: \"$IDENTITY\" is in the Keychain."
    exit 0
fi

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

"$OPENSSL" req -x509 -newkey rsa:2048 -days 3650 -noenc \
    -subj "/CN=$IDENTITY" \
    -addext basicConstraints=critical,CA:false \
    -addext keyUsage=critical,digitalSignature \
    -addext extendedKeyUsage=critical,codeSigning \
    -keyout "$workdir/key.pem" -out "$workdir/cert.pem"

"$OPENSSL" pkcs12 -export -legacy -passout pass:snappier \
    -inkey "$workdir/key.pem" -in "$workdir/cert.pem" \
    -name "$IDENTITY" -out "$workdir/identity.p12"

security import "$workdir/identity.p12" -k ~/Library/Keychains/login.keychain-db \
    -f pkcs12 -P snappier -T /usr/bin/codesign

identities="$(security find-identity -p codesigning)"
if ! grep -q "$IDENTITY" <<<"$identities"; then
    echo "Import finished, but \"$IDENTITY\" is not listed as a code-signing identity." >&2
    exit 1
fi

echo "Created \"$IDENTITY\"."
echo "Next build will ask for Keychain access: click Always Allow."
