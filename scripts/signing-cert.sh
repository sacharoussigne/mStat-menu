#!/usr/bin/env bash
# Maintainers only. Creates "mStat Release Signing", a self-signed code signing certificate
# in the login keychain. Releases signed with the same identity keep the permissions users
# granted (location for the Wi-Fi name) from one version to the next.
# Run once per Mac; macOS asks for your password to trust the certificate.
set -euo pipefail

name="mStat Release Signing"
keychain="$HOME/Library/Keychains/login.keychain-db"

if security find-identity -v -p codesigning | grep -q "$name"; then
  echo "\"$name\" is already set up."
  exit 0
fi

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $name
[ext]
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature
extendedKeyUsage = critical, codeSigning
CNF
openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -config "$tmp/cert.cnf" \
  -keyout "$tmp/key.pem" -out "$tmp/cert.pem" 2>/dev/null
openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" -name "$name" \
  -out "$tmp/cert.p12" -passout pass:mstat
# -T: codesign may use the key without asking each time.
security import "$tmp/cert.p12" -k "$keychain" -P mstat -T /usr/bin/codesign >/dev/null
echo "Trusting the certificate for code signing (macOS asks for your password)…"
security add-trusted-cert -r trustRoot -p codeSign -k "$keychain" "$tmp/cert.pem"

security find-identity -v -p codesigning | grep "$name"
echo "Done. scripts/bundle.sh now signs with \"$name\"."
