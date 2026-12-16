# eufy Indoor Cam 2K C120 (T8400X) — TLS `unknown_ca` fix

**English** | [Italiano](README.it.md)

**Status: confirmed working on hardware.** A eufy Indoor Cam 2K C120 (T8400X, firmware 3.1.9.7) was dumped and flashed with a **normal micro-USB cable** by **shorting pins 5–6 of the SPI flash** (board open, no OTG adapter, no soldering). After flashing the patched image the camera works normally again and registers in the eufy app. The same USB boot mode can be entered **without opening the camera** using a micro-USB OTG adapter.

**Not guaranteed to last:** see [Will the fix survive a firmware update?](#will-the-fix-survive-a-firmware-update).

> **AI disclosure:** this project was developed **with AI assistance**. Reverse engineering, patch, scripts and documentation were produced by an AI coding agent (OpenCode) together with a human, who provided the hardware and the dump, flashed the patched firmware and tested it on a real camera. AI-generated content can still contain errors: read the scripts before running them and always keep your backup. Details in [AI disclosure](#ai-disclosure).

After a factory reset, some **eufy Indoor Cam 2K C120 (T8400X)** cameras connect to Wi-Fi but never register in the app. Packet captures and logs show a TLS alert **`unknown_ca`** while talking to `security-app-eu.eufylife.com`.

**Cause:** eufy rotated its HTTPS certificates from GoDaddy to Amazon Trust Services. The camera firmware pins the old GoDaddy chain in `/system/etc/eufy.crt` and never learns the Amazon root.

**Fix:** append **Amazon Root CA 1** to `/system/etc/eufy.crt` (and to `/system/etc/cert.pem`) inside the camera's `appfs` partition.

This repository contains:

- the original and patched CA bundles (`stock/`, `patched/`)
- the public Amazon root (`certs/`)
- a reference manifest for firmware 3.1.9.7 (`stock/T8400X-3.1.9.7-manifest.txt`)
- a script that inspects a dump and prints a shareable, privacy-safe summary (`scripts/inspect_dump.sh`)
- a script that patches a stock 32 MiB dump (`scripts/patch_firmware.sh`)
- a script that verifies the live eufy chain (`scripts/verify_chain.sh`)
- technical notes in English (`docs/`) and Italian (`docs/*.it.md`), including [what is and is not published](docs/privacy.md)

The full dump is **not** published and should not be published: see [`docs/privacy.md`](docs/privacy.md).

---

## Symptom

- Camera is reset / new, connects to the access point and gets a DHCP lease.
- The eufy app never completes setup.
- The camera's TLS handshake to `security-app-eu.eufylife.com` (or `security-app.eufylife.com`) fails with alert **48 `unknown_ca`**.
- Other endpoints may fail too (the device also talks to AWS KVS).

## Root cause

eufy's HTTPS endpoints changed chain around **2026-10-27**:

| | Chain |
|---|---|
| Old (until 2026) | `*.eufylife.com` ← `Go Daddy Secure Certificate Authority - G2` ← `Go Daddy Root Certificate Authority - G2` ← `Go Daddy Class 2 CA` |
| New (2026+) | `*.eufylife.com` ← `Amazon RSA 2048 M01` (or `M04`) ← `Amazon Root CA 1` (cross-signed by `Starfield Services Root Certificate Authority - G2`) |

The firmware (version **3.1.9.7**) contains a pinned bundle at `/system/etc/eufy.crt` with only the **old GoDaddy chain**. The main app (`home_security`) passes that file to libcurl as:

```c
curl_easy_setopt(curl, CURLOPT_SSL_VERIFYHOST, 2);   /* 81   */
curl_easy_setopt(curl, CURLOPT_SSL_VERIFYPEER, 1);   /* 64   */
curl_easy_setopt(curl, CURLOPT_CAINFO, "/system/etc/eufy.crt"); /* 10065 */
```

With only GoDaddy roots, building a chain to the Amazon root fails with `X509_V_ERR_UNABLE_TO_GET_ISSUER_CERT_LOCALLY` (error 20), which OpenSSL maps to TLS alert **`unknown_ca`**.

Reproduction:

```bash
# current chain from the server
openssl s_client -connect security-app-eu.eufylife.com:443 \
  -servername security-app-eu.eufylife.com -showcerts </dev/null 2>/dev/null \
  | sed -n '/BEGIN CERT/,/END CERT/p' > chain.pem

# original firmware bundle
openssl verify -CAfile eufy.crt -untrusted chain.pem chain.pem
# -> error 20 at 2 depth lookup: unable to get local issuer certificate

# patched bundle
cat eufy.crt AmazonRootCA1.pem > eufy_fixed.crt
openssl verify -CAfile eufy_fixed.crt -untrusted chain.pem chain.pem
# -> chain.pem: OK
```

Full analysis: [`docs/diagnosis.md`](docs/diagnosis.md) ([Italiano](docs/diagnosis.it.md)).

## Affected firmware

Verified on:

- eufy Indoor Cam 2K **C120 / T8400X**
- firmware **3.1.9.7** (build date 2023-09-16)
- flash: **Winbond W25Q256JVEQ**, 32 MiB, 3.3 V, SOP-8
- board: `T8400-Main`, 2021-01-26

Other eufy models that pin `/system/etc/eufy.crt` may be affected the same way. Check the file inside your own dump: if it contains no `Amazon Root CA 1`, this fix applies.

## The fix

Inside the `appfs` partition (`/system`):

| File | Change |
|---|---|
| `etc/eufy.crt` | append `Amazon Root CA 1` (4 → 5 certificates) |
| `etc/cert.pem` | append `Amazon Root CA 1` (1 → 2 certificates) |

`etc/cert.pem` is referenced by `kvsServer` and `webrtc_client` (AWS KVS). `/system/bin/cert.pem` is a **local WebRTC server certificate** and must **not** be modified.

Nothing else is touched: bootloader, kernel, rootfs and the rest of the flash stay byte-identical.

Ready-made bundles:

- `patched/eufy.crt` — sha256 `4ca5f6f029a4c5531aa121ad304f1dd3bf62f7509a43455b59e663cfc47cd081`
- `patched/cert.pem` — sha256 `32fcdf918ee23e6e4160334d059469ce9e2391a9a112a25bcb27e2309a154561`

## Firmware layout (C120, 32 MiB)

```
offset        size       partition
0x000000       256 KiB   boot
0x040000      2560 KiB   kernel
0x2C0000      4096 KiB   root        (squashfs 4.0, xz, 128K blocks)
0x6C0000     14336 KiB   appfs       (/system, squashfs 4.0, xz, 128K blocks)
0x14C000      6912 KiB   recovery
0x1B8000      2816 KiB   data
0x1E4000       512 KiB   userdata
0x1EC000       512 KiB   userdatabak
0x1F4000       256 KiB   nv
0x1F8000       256 KiB   nvbak
0x1FC000      1024 KiB   recoverydata
```

Total: 32 MiB. The `mtdparts` string in `bootargs` confirms it:

```
mtdparts=jz_sfc:256k(boot),2560k(kernel),4096k(root),14336k(appfs),
                6912k(recovery),2816k(data),512k(userdata),512k(userdatabak),
                256k(nv),256k(nvbak),-(recoverydata)
```

`appfs` starts at **0x6C0000 (6912 KiB)** and is **14336 KiB** long. It is a plain squashfs: the bootloader does not verify signatures and the kernel does not use dm-verity.

## Requirements

- a **full 32 MiB dump** of your camera (see [`docs/flashing.md`](docs/flashing.md))
- `squashfs-tools` with xz support (`unsquashfs`, `mksquashfs`)
- `openssl` (for verification)

On macOS, `squashfs-tools` can be built from source or installed with MacPorts/Homebrew. On Linux: `apt install squashfs-tools`.

## Quick start

```bash
git clone https://github.com/Konron84/eufy-c120-tls-fix.git
cd eufy-c120-tls-fix

# 1. inspect your dump (local details, plus a shareable summary)
./scripts/inspect_dump.sh stock_dump.bin
./scripts/inspect_dump.sh --manifest stock_dump.bin

# 2. build the patched image
./scripts/patch_firmware.sh stock_dump.bin patched.bin
```

`inspect_dump.sh` checks the size and layout, detects the firmware version, the squashfs parameters and the certificate state (stock vs patched). With `--manifest` it prints only the firmware version, hashes of the generic partitions and certificate fingerprints — safe to paste in an issue, no device-specific partition is hashed or printed. Compare it with `stock/T8400X-3.1.9.7-manifest.txt` to confirm you have the same stock firmware.

The script:

1. checks the dump is exactly 33,554,432 bytes and has the expected squashfs offsets;
2. extracts `appfs`, appends `Amazon Root CA 1` to `etc/eufy.crt` and `etc/cert.pem` (idempotent);
3. rebuilds the squashfs with the original parameters (`xz`, 128 KiB blocks, exportable, no xattrs, uid/gid 0);
4. rebuilds the full image and verifies that everything outside `appfs` is byte-identical;
5. prints the sha256 of the result.

The output is deterministic for a given input dump and `squashfs-tools` build (original file mtimes and superblock creation time are preserved), and the script is idempotent: run on an already-patched image it copies it unchanged.

Then flash `patched.bin` (see below).

## Flashing

The Ingenic T31 boot ROM has a permanent **USB boot mode** (USB ID `a108:c309`). No soldering is required if your camera's micro-USB port has data lines.

1. Make a **full backup** first (the same tool can read the flash).
2. Enter USB boot mode:
   - **flash method (tested):** with the board open, short **pins 5 and 6** of the SPI flash with tweezers while plugging a normal micro-USB cable into the PC;
   - **OTG method (no disassembly):** micro-USB OTG adapter + USB-A to USB-A cable. Everything — dump, flash and restore — can be done this way without opening the camera.
3. Use [webflash.thingino.com](https://webflash.thingino.com/) or [thingino-dfu](https://github.com/wltechblog/thingino-dfu) to write `patched.bin`.
4. Read back and compare the sha256 if your tool supports it.

The repaired camera was dumped and flashed with the flash method (normal micro-USB cable + short on pins 5–6). Details and pinout: [`docs/flashing.md`](docs/flashing.md) ([Italiano](docs/flashing.it.md)).

## Verification

```bash
./scripts/verify_chain.sh patched/eufy.crt
```

Expected: `chain.pem: OK`.

Note that the live chain can change again. If it does, the same procedure applies: append the new root CA to `eufy.crt`.

## Will the fix survive a firmware update?

**We don't know.** The patch lives in the `appfs` partition (`/system`). An eufy firmware update can rewrite `appfs` — or the whole flash — restoring the stock bundle without `Amazon Root CA 1`. Likewise, eufy could rotate its certificates again to a root that is not in the bundle. No firmware update has been tested with this patch, so there is no guarantee that the fix will last or survive an update.

**Firmware status (December 2026):** for the T31X/SC3235 C120 the newest publicly known official firmware is **3.1.9.7** (build 2023-09-16, rolled out around 2023-10-03) and the camera offers no update. eufy does not publish a per-model changelog and rolls out OTA in waves (support can push an update using the serial number), so this is not absolute proof that no newer build exists — but it is the latest version seen in public. A different `2.2.0.0` branch exists for units built with different chips during the chip shortage: that is a different hardware revision, not a newer 3.x. The C120 also appears to be discontinued. Practically, there is no pending update to overwrite the patch right now; that does not protect against a future certificate rotation.

- Do not assume the fix is permanent.
- After any firmware update, re-check the camera: if it stops registering again, dump the flash and run `./scripts/inspect_dump.sh dump.bin`; if the status is `stock`, re-apply the patch. If eufy's new firmware already contains the Amazon root, nothing needs to be done.
- If you want to control when the camera firmware changes, avoid automatic updates.

## Recovery

Keep your original dump. To go back, flash it with the same USB boot mode procedure. The bootloader does not check signatures, so a stock image always boots.

## Do not publish your dump

A full flash dump contains:

- Wi-Fi MAC address and Bluetooth MAC
- device serial number
- device keys / `nv` data
- Wi-Fi credentials and account binding data

**Never publish a full dump, the full-dump sha256, or the extracted `appfs`/`rootfs`.** The generic firmware is eufy's proprietary code and `appfs` also ships a bundled private key (`/system/bin/priv.key`), so the firmware is not redistributed here either.

To share something useful about your camera, run:

```bash
./scripts/inspect_dump.sh --manifest dump.bin
```

and post that output. It contains only the firmware version, hashes of the generic partitions (`boot`, `kernel`, `root`, `appfs`, `recovery`), squashfs metadata and certificate fingerprints. Full details: [`docs/privacy.md`](docs/privacy.md).

## Alternative: Thingino

If you don't need the eufy cloud/app, [Thingino](https://thingino.com/) supports the C120 (T8400X) and gives you RTSP/ONVIF and local control. The camera's Wi-Fi is a Broadcom/Synaptics module (`bcmdhd`), so the `syn4343` images apply. The stock eufy app will not work with Thingino.

## AI disclosure

This project is **AI-assisted**:

- The reverse engineering of the firmware dump, the patch, the scripts, the documentation and the translations were generated by an **AI coding agent** ([OpenCode](https://opencode.ai/)) in a session driven by a human.
- The human provided the physical camera, produced the flash dump, flashed the patched image in USB boot mode and **confirmed the fix works on real hardware**.
- The technical claims in `docs/diagnosis.md` are backed by reproducible commands (`openssl verify`, `strings`, disassembly) so anyone can check them independently.
- AI output may contain mistakes. Review the scripts before running them, verify the sha256 values, and keep a copy of your original dump.

## Disclaimer

Unofficial, community research. Not affiliated with eufy/Anker.

This repository and its contents are provided **"as is", without warranty of any kind**, express or implied, under the MIT license. The authors and contributors accept **no responsibility or liability** for any damage, bricked camera, data loss, lost recordings, security issue, voided warranty, legal issue or any other direct or indirect consequence arising from the use of this information, the scripts or the patched firmware.

Flashing firmware is risky, may brick your device and voids the warranty. You do so at your own risk. No guarantee is given that the fix works on your unit, on other firmware versions or models, or that it will keep working after a firmware update or a future certificate change. Certificates are public material; the scripts and documentation are provided under the MIT license.

## Credits

- [Thingino USB Boot Mode wiki](https://github.com/themactep/thingino-firmware/wiki/USB-Boot-Mode)
- [thingino-dfu](https://github.com/wltechblog/thingino-dfu) and [webflash.thingino.com](https://webflash.thingino.com/)
- Public platform dump [`verbage/ipc-firmware`](https://github.com/verbage/ipc-firmware) (used to validate the T31X layout)
- [Reverse Engineering the Eufy Ecosystem (USENIX WOOT '24)](https://www.usenix.org/conference/woot24/presentation/goeman) for background on eufy's ecosystem
