#!/usr/bin/env bash
#
# Patch an eufy C120 (T8400X) 32 MiB flash dump so the firmware trusts the
# current Amazon Trust Services chain.
#
# Usage: ./scripts/patch_firmware.sh <stock_dump.bin> <patched_output.bin>
#
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
CERT="$REPO_DIR/certs/AmazonRootCA1.pem"

SIZE=33554432
ROOT_SKIP_KB=2816       # 0x2C0000, root squashfs
APPFS_SKIP_KB=6912      # 0x6C0000, appfs squashfs
APPFS_LEN_KB=14336      # partition size
SUFFIX_SKIP_KB=21248    # 6912 + 14336
SUFFIX_LEN_KB=11520     # 32768 - 21248

die() { echo "ERROR: $*" >&2; exit 1; }

filesize() {
    if stat -f%z "$1" >/dev/null 2>&1; then stat -f%z "$1"; else stat -c%s "$1"; fi
}

sha256_stream() {
    if command -v sha256sum >/dev/null 2>&1; then sha256sum; else shasum -a 256; fi
}

range_sha_kb() { # file skip_kb count_kb
    dd if="$1" bs=1024 skip="$2" count="$3" 2>/dev/null | sha256_stream | awk '{print $1}'
}

check_hsqs() { # file skip_kb
    [ "$(dd if="$1" bs=1024 skip="$2" count=1 2>/dev/null | head -c 4)" = "hsqs" ]
}

has_amazon_root() { # pem bundle
    openssl crl2pkcs7 -nocrl -certfile "$1" 2>/dev/null \
        | openssl pkcs7 -print_certs -noout 2>/dev/null \
        | grep -q "Amazon Root CA 1"
}

DUMP="${1:-}"
OUT="${2:-}"
[ -n "$DUMP" ] && [ -n "$OUT" ] || die "usage: $0 <stock_dump.bin> <patched_output.bin>"
[ -f "$DUMP" ] || die "input not found: $DUMP"
[ -f "$CERT" ] || die "missing $CERT"

for t in dd unsquashfs mksquashfs openssl awk; do
    command -v "$t" >/dev/null 2>&1 || die "missing tool: $t (install squashfs-tools)"
done

[ "$(filesize "$DUMP")" = "$SIZE" ] || \
    die "input must be exactly $SIZE bytes (32 MiB); got $(filesize "$DUMP")"

check_hsqs "$DUMP" "$ROOT_SKIP_KB"  || die "no squashfs at root offset (unexpected layout)"
check_hsqs "$DUMP" "$APPFS_SKIP_KB" || die "no squashfs at appfs offset (unexpected layout)"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/eufy-ca-patch.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

echo "[*] extracting appfs..."
dd if="$DUMP" of="$WORK/appfs.sqfs" bs=1024 skip="$APPFS_SKIP_KB" count="$APPFS_LEN_KB" 2>/dev/null
if ! unsquashfs -no-xattrs -d "$WORK/appfs" "$WORK/appfs.sqfs" >/dev/null 2>&1; then
    rm -rf "$WORK/appfs"
    unsquashfs -d "$WORK/appfs" "$WORK/appfs.sqfs" >/dev/null
fi

PATCHED=0
for f in etc/eufy.crt etc/cert.pem; do
    target="$WORK/appfs/$f"
    [ -f "$target" ] || die "missing $f in appfs"
    if has_amazon_root "$target"; then
        echo "[i] $f already contains Amazon Root CA 1"
        continue
    fi
    cp -p "$target" "$WORK/mtime-ref"
    [ -n "$(tail -c 1 "$target")" ] && printf '\n' >> "$target"
    cat "$CERT" >> "$target"
    # keep the original mtime so the rebuilt image is reproducible
    touch -r "$WORK/mtime-ref" "$target" 2>/dev/null || true
    rm -f "$WORK/mtime-ref"
    PATCHED=1
    echo "[+] patched $f"
done

if [ "$PATCHED" = 0 ]; then
    echo "[i] nothing to do, copying input unchanged"
    cp "$DUMP" "$OUT"
    echo
    echo "OK: $OUT"
    echo "sha256: $(sha256_stream < "$OUT" | awk '{print $1}')"
    exit 0
fi

# Reuse the original superblock creation time so the output is deterministic
# and keeps the stock metadata.
MKFS_TIME="$(od -An -tu4 -j8 -N4 "$WORK/appfs.sqfs" | tr -d ' ')"

echo "[*] rebuilding appfs (xz, 128K blocks, no xattrs, uid/gid 0)..."
if ! mksquashfs "$WORK/appfs" "$WORK/appfs_new.sqfs" \
        -comp xz -b 131072 -no-xattrs -all-root -noappend -no-progress \
        -mkfs-time "$MKFS_TIME" -processors 1 >/dev/null 2>&1; then
    mksquashfs "$WORK/appfs" "$WORK/appfs_new.sqfs" \
        -comp xz -b 131072 -all-root -noappend -no-progress \
        -mkfs-time "$MKFS_TIME" -processors 1 >/dev/null
fi

NEW_SIZE="$(filesize "$WORK/appfs_new.sqfs")"
[ "$NEW_SIZE" -le $((APPFS_LEN_KB * 1024)) ] || die "new appfs is too big: $NEW_SIZE bytes"

echo "[*] rebuilding full image..."
cp "$DUMP" "$OUT"
dd if="$WORK/appfs_new.sqfs" of="$OUT" bs=1024 seek="$APPFS_SKIP_KB" conv=notrunc 2>/dev/null

echo "[*] verifying..."
[ "$(filesize "$OUT")" = "$SIZE" ] || die "output size mismatch"
check_hsqs "$OUT" "$ROOT_SKIP_KB"  || die "root squashfs offset changed"
check_hsqs "$OUT" "$APPFS_SKIP_KB" || die "appfs squashfs offset changed"

[ "$(range_sha_kb "$DUMP" 0 "$APPFS_SKIP_KB")" = "$(range_sha_kb "$OUT" 0 "$APPFS_SKIP_KB")" ] || \
    die "boot/kernel/rootfs region changed"
[ "$(range_sha_kb "$DUMP" "$SUFFIX_SKIP_KB" "$SUFFIX_LEN_KB")" = \
  "$(range_sha_kb "$OUT" "$SUFFIX_SKIP_KB" "$SUFFIX_LEN_KB")" ] || \
    die "region after appfs changed"

echo
echo "OK: $OUT"
echo "size:   $(filesize "$OUT")"
echo "sha256: $(sha256_stream < "$OUT" | awk '{print $1}')"
echo
echo "Next: flash it in USB boot mode, or write only appfs at offset 0x6C0000."
