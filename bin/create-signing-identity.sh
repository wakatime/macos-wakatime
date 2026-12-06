#!/bin/bash
# Create a self-signed code-signing identity in the login keychain for local builds (bin/install-local.sh).
#
# macOS ties the Accessibility permission to how an app is signed. Ad-hoc signatures change with every
# build, so each new build loses the permission; builds signed with one stable certificate keep it.
#
# Usage: bin/create-signing-identity.sh [name]   (default "WakaTime Local Signing")
# Safe to run again: it does nothing when the identity already exists. macOS asks for your password
# once to trust the certificate for code signing, and the first build may ask to let codesign use the
# key ("Always Allow").
#
# Risk, accepted for this setup: codesign may use the key without asking, so any program running as
# you can sign itself as macos-wakatime.WakaTime with this certificate and inherit WakaTime's
# Accessibility permission. Remove the identity with:
#   security delete-identity -t -c "WakaTime Local Signing" ~/Library/Keychains/login.keychain-db
set -euo pipefail

NAME="${1:-WakaTime Local Signing}"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
# Apple's LibreSSL writes a PKCS#12 file `security import` can read; newer OpenSSL needs extra flags.
OPENSSL=/usr/bin/openssl

if grep -qF "\"$NAME\"" < <(security find-identity -v -p codesigning "$KEYCHAIN"); then
    echo "Code-signing identity \"$NAME\" already exists and is trusted."
    exit 0
fi
if security find-certificate -c "$NAME" "$KEYCHAIN" >/dev/null 2>&1; then
    echo "error: a certificate named \"$NAME\" exists but is not a trusted signing identity." >&2
    echo "Remove it in Keychain Access (login keychain) or pass another name." >&2
    exit 1
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
# Throwaway password for the temporary .p12 file.
pass="$("$OPENSSL" rand -hex 16)"

"$OPENSSL" req -x509 -newkey rsa:2048 -nodes -days 3650 -sha256 \
    -subj "/CN=$NAME" \
    -addext "basicConstraints=critical,CA:FALSE" \
    -addext "keyUsage=critical,digitalSignature" \
    -addext "extendedKeyUsage=critical,codeSigning" \
    -keyout "$tmp/key.pem" -out "$tmp/cert.pem" 2>/dev/null
"$OPENSSL" pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" -name "$NAME" \
    -out "$tmp/identity.p12" -passout "pass:$pass"

# -T lets codesign use the private key without a prompt on every build.
security import "$tmp/identity.p12" -k "$KEYCHAIN" -P "$pass" -T /usr/bin/codesign >/dev/null
# Trust the certificate for code signing (user domain); macOS asks for your password here.
security add-trusted-cert -r trustRoot -p codeSign -k "$KEYCHAIN" "$tmp/cert.pem"

security find-identity -v -p codesigning "$KEYCHAIN" | grep -F "\"$NAME\"" \
    || { echo "error: \"$NAME\" was imported but is not a valid signing identity" >&2; exit 1; }
echo "Created code-signing identity \"$NAME\". bin/install-local.sh will use it."
