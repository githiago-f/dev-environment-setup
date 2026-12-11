#!/usr/bin/env bash
# Certificate authority for gopush (https://LAB_IP and https://push.LAB_DOMAIN), the one site
# phones must trust to install it as an app and get notifications.
#
# Unlike Caddy's own CA, this one cannot vouch for the internet: the root and the
# intermediate carry X.509 name constraints that only allow home.arpa names (and LAB_DOMAIN)
# and private IP addresses. Trusting it on a phone lets it vouch for the lab, never for
# your bank. The root key is destroyed as soon as it has signed the intermediate, so not
# even this box can make another intermediate; Caddy signs the short-lived site
# certificates with the intermediate.
#
#   push-ca/public/root.crt   PEM, what devices trust (also root.der for phones)
#   push-ca/private/          intermediate cert + key for Caddy (0700/0600)
#
# Created once; recreated only when the allowed names change (devices must then trust the
# new root). usage: push-ca.sh <homelab dir> <LAB_DOMAIN>
set -euo pipefail

DIR="${1:?homelab dir}/push-ca"
DOMAIN="${2:?LAB_DOMAIN}"
DAYS=3650

dns="permitted;DNS:home.arpa"
case "$DOMAIN" in home.arpa | *.home.arpa) ;; *) dns="$dns,permitted;DNS:$DOMAIN" ;; esac
constraints="critical,$dns,permitted;IP:10.0.0.0/255.0.0.0,permitted;IP:172.16.0.0/255.240.0.0,permitted;IP:192.168.0.0/255.255.0.0"

if [ -s "$DIR/private/intermediate.key" ] && [ -s "$DIR/public/root.crt" ] &&
  [ "$(cat "$DIR/private/constraints" 2>/dev/null)" = "$constraints" ]; then
  echo "  push CA: kept ($DIR/public/root.crt)"
  exit 0
fi
if [ -e "$DIR/public/root.crt" ]; then
  echo "  push CA: allowed names changed, creating a new one (devices must trust the new root)"
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
umask 077
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$tmp/root.key" 2>/dev/null
openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$tmp/intermediate.key" 2>/dev/null

openssl req -x509 -new -sha256 -days "$DAYS" -key "$tmp/root.key" -out "$tmp/root.crt" \
  -subj "/O=Home lab/CN=Home lab push root (home.arpa and private IPs only)" \
  -addext "basicConstraints=critical,CA:TRUE,pathlen:1" \
  -addext "keyUsage=critical,keyCertSign,cRLSign" \
  -addext "subjectKeyIdentifier=hash" \
  -addext "nameConstraints=$constraints"

openssl req -new -sha256 -key "$tmp/intermediate.key" -out "$tmp/intermediate.csr" \
  -subj "/O=Home lab/CN=Home lab push intermediate"
cat >"$tmp/intermediate.ext" <<EOF
basicConstraints=critical,CA:TRUE,pathlen:0
keyUsage=critical,digitalSignature,keyCertSign,cRLSign
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid:always
nameConstraints=$constraints
EOF
openssl x509 -req -sha256 -days $((DAYS - 1)) -in "$tmp/intermediate.csr" \
  -CA "$tmp/root.crt" -CAkey "$tmp/root.key" -CAcreateserial \
  -extfile "$tmp/intermediate.ext" -out "$tmp/intermediate.crt" 2>/dev/null
openssl verify -CAfile "$tmp/root.crt" "$tmp/intermediate.crt" >/dev/null

mkdir -p "$DIR/public" "$DIR/private"
chmod 755 "$DIR" "$DIR/public"
chmod 700 "$DIR/private"
install -m 600 "$tmp/intermediate.key" "$DIR/private/intermediate.key"
install -m 644 "$tmp/intermediate.crt" "$DIR/private/intermediate.crt"
install -m 644 "$tmp/root.crt" "$DIR/public/root.crt"
openssl x509 -in "$tmp/root.crt" -outform DER -out "$tmp/root.der"
install -m 644 "$tmp/root.der" "$DIR/public/root.der"
printf '%s' "$constraints" >"$DIR/private/constraints"
# the root key never leaves $tmp, which the trap deletes
echo "  push CA: created ($DIR/public/root.crt)"
openssl x509 -in "$DIR/public/root.crt" -noout -fingerprint -sha256 | sed 's/^/  /'
