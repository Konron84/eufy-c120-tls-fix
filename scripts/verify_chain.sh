#!/usr/bin/env bash
#
# Verify that the live eufy HTTPS chain is trusted by a given CA bundle.
#
# Usage: ./scripts/verify_chain.sh [ca-bundle.pem] [hostname]
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

BUNDLE="${1:-$REPO_DIR/patched/eufy.crt}"
HOST="${2:-security-app-eu.eufylife.com}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/eufy-verify.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

command -v openssl >/dev/null 2>&1 || { echo "ERROR: openssl not found" >&2; exit 1; }
[ -f "$BUNDLE" ] || { echo "ERROR: bundle not found: $BUNDLE" >&2; exit 1; }

echo "[*] host:   $HOST"
echo "[*] bundle: $BUNDLE"

echo "[*] fetching live chain..."
if ! openssl s_client -connect "$HOST:443" -servername "$HOST" -showcerts </dev/null 2>/dev/null \
        | sed -n '/BEGIN CERTIFICATE/,/END CERTIFICATE/p' > "$WORK/chain.pem"; then
    echo "ERROR: could not fetch the chain from $HOST" >&2
    exit 1
fi

N="$(grep -c 'BEGIN CERTIFICATE' "$WORK/chain.pem" || true)"
[ "${N:-0}" -gt 0 ] || { echo "ERROR: no certificates received" >&2; exit 1; }
echo "[*] chain certificates: $N"

echo
echo "== chain as presented =="
openssl crl2pkcs7 -nocrl -certfile "$WORK/chain.pem" 2>/dev/null \
    | openssl pkcs7 -print_certs -noout 2>/dev/null

echo
echo "== validation =="
if openssl verify -CAfile "$BUNDLE" -untrusted "$WORK/chain.pem" "$WORK/chain.pem"; then
    echo
    echo "OK: the live chain is trusted by this bundle."
else
    echo
    echo "FAIL: the bundle does not trust the live chain."
    echo "Append the missing root CA to etc/eufy.crt and rebuild appfs."
    exit 2
fi
