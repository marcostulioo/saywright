#!/usr/bin/env bash
# Creates "Saywright Local Signing", a self-signed code-signing certificate, in your login
# keychain. Run it once; `scripts/build-app.sh` then signs the app with it instead of ad hoc.
#
# Why: macOS ties the Microphone, Accessibility and Automation grants to the app's code identity.
# An ad-hoc signature's identity is the hash of that exact build, so every rebuild counts as a new
# app and macOS asks again. Signed with the same certificate, every build keeps the identity
# "this bundle id, signed by this certificate", and the grants survive updates.
#
# The certificate is not trusted by anyone else and can't notarize: it is for your own Mac only.
# The first `scripts/build-app.sh` after this may ask to let codesign use the key: choose Always Allow.
#
# Usage: scripts/make-signing-identity.sh    (KEYCHAIN=<path> puts it in another keychain)
set -euo pipefail

NAME="Saywright Local Signing"
KEYCHAIN="${KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"

# Captured first: with pipefail, `grep -q` closing the pipe early could read as "not found".
IDENTITIES="$(security find-identity -p codesigning "$KEYCHAIN")"
if grep -q "\"$NAME\"" <<<"$IDENTITIES"; then
  echo "\"$NAME\" is already in $KEYCHAIN: nothing to do."
  exit 0
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
PASSWORD="$(openssl rand -hex 16)"

cat > "$WORK/cert.cnf" <<EOF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
EOF

openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$WORK/cert.cnf" \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
# OpenSSL 3 needs -legacy for a PKCS#12 file the macOS keychain can read; LibreSSL has no flag.
openssl pkcs12 -export -legacy -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
  -out "$WORK/identity.p12" -passout "pass:$PASSWORD" 2>/dev/null ||
  openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" \
    -out "$WORK/identity.p12" -passout "pass:$PASSWORD"

security import "$WORK/identity.p12" -k "$KEYCHAIN" -P "$PASSWORD" -T /usr/bin/codesign >/dev/null
echo "Created \"$NAME\" in $KEYCHAIN."
security find-identity -p codesigning "$KEYCHAIN" | grep "\"$NAME\""
