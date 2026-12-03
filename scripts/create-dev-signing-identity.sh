#!/bin/bash
# Creates the local code-signing identity that development builds are signed with, once per Mac.
# An ad-hoc signature's requirement is the build's cdhash, so every rebuild loses its macOS permission
# grants (Full Disk Access, Automation). A fixed certificate keeps the requirement stable across builds.
# The identity lives only in your login keychain, is self-signed and is never used for distribution.
set -euo pipefail
NAME="${TINY_DEV_SIGN_IDENTITY:-TinySift Dev Signing}"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"
if security find-identity -p codesigning "$KEYCHAIN" | grep -q "\"$NAME\""; then
  printf 'Signing identity "%s" already exists.\n' "$NAME"
  exit 0
fi
WORK="$(mktemp -d "${TMPDIR:-/tmp}/tinysift-dev-signing.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
PASS="$(uuidgen)"
cat > "$WORK/openssl.cnf" <<CNF
[req]
distinguished_name = dn
prompt = no
x509_extensions = ext
[dn]
CN = $NAME
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF
/usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$WORK/openssl.cnf" \
  -keyout "$WORK/key.pem" -out "$WORK/cert.pem" 2>/dev/null
/usr/bin/openssl pkcs12 -export -inkey "$WORK/key.pem" -in "$WORK/cert.pem" -name "$NAME" \
  -out "$WORK/identity.p12" -passout "pass:$PASS"
# /usr/bin/openssl (LibreSSL) writes the PKCS12 flavour `security` can read; OpenSSL 3 does not.
# -T lets codesign use the private key without a keychain prompt on every build.
security import "$WORK/identity.p12" -k "$KEYCHAIN" -P "$PASS" -T /usr/bin/codesign >/dev/null
printf 'Created signing identity "%s" in the login keychain.\n' "$NAME"
