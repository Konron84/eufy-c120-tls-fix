# Privacy: what is published and what is not

**English** | [Italiano](privacy.it.md)

**Short answer: the full dump is not published, and it should not be published by anyone.** Everything that is useful and contains no personal data is in this repository instead.

## Why not publish the full dump

A 32 MiB dump is a complete snapshot of one specific camera, not just firmware. The generic firmware lives in `boot`, `kernel`, `root`, `appfs` and `recovery`, but the remaining partitions hold data that identifies the device and its owner:

| Partition | Offset | Size | What it can contain |
|---|---|---|---|
| `nv` | 0x1F40000 | 256 KiB | device identity: Wi-Fi/Bluetooth MAC, serial number, RF calibration, device keys |
| `nvbak` | 0x1F80000 | 256 KiB | backup copy of `nv` |
| `data` | 0x1B80000 | 2816 KiB | app state: settings, logs, account/device binding tokens, snapshots |
| `userdata` | 0x1E40000 | 512 KiB | user settings, Wi-Fi configuration, logs |
| `userdatabak` | 0x1EC0000 | 512 KiB | backup copy of `userdata` |
| `recoverydata` | 0x1FC0000 | 1024 KiB | recovery state/data (erased in a fresh dump) |

Publishing a dump would leak all of that. **The sha256 of the full dump is not published either:** it is a deterministic hash over those bytes, so a low-entropy secret inside them (like a Wi-Fi passphrase) could be checked by guessing candidates and hashing the partition. Share it only privately, if ever.

There is a second reason: `root` and `appfs` are eufy's proprietary firmware. They also ship a bundled private key for the local WebRTC server (`/system/bin/priv.key`, present in the stock firmware for every unit). This repository does not redistribute the firmware or the extracted filesystems; it publishes only their hashes so you can identify the firmware version.

## What this repository publishes

| Path | What | Personal data? |
|---|---|---|
| `stock/eufy.crt`, `stock/cert.pem` | original CA bundles (GoDaddy chain and Starfield G2) | no — public certificates |
| `patched/eufy.crt`, `patched/cert.pem` | patched bundles (+ Amazon Root CA 1) | no — public certificates |
| `certs/AmazonRootCA1.pem` | Amazon root CA | no — public certificate |
| `stock/T8400X-3.1.9.7-manifest.txt` | reference manifest for this firmware: version, hashes of the generic partitions, squashfs metadata, certificate fingerprints | no |
| `scripts/patch_firmware.sh` | builds the patched image from your own dump | — |
| `scripts/inspect_dump.sh` | inspects a dump and prints a shareable manifest | — |
| `scripts/verify_chain.sh` | checks the live eufy chain | — |
| `docs/`, `README*.md` | documentation (EN/IT) | no |
| `docs/img/flash-pins-annotated.jpg` | crop of the SPI flash with pin numbers | no — only the flash chip is visible |

Nothing here contains MAC addresses, serial numbers, private keys, Wi-Fi credentials, account data, IP addresses or logs from the camera that was repaired.

## Sharing diagnostics safely

If you want help or want to compare your camera, generate a manifest from your own dump:

```bash
./scripts/inspect_dump.sh --manifest dump.bin
```

The manifest contains only the firmware version, the hashes of the generic partitions (`boot`, `kernel`, `root`, `appfs`, `recovery`), the squashfs metadata and the appfs certificate fingerprints. It never hashes or prints `data`, `userdata`, `userdatabak`, `nv`, `nvbak` or `recoverydata`. Paste that output in an issue instead of the dump.

When posting logs or screenshots:

- remove MAC addresses, serial numbers, IP addresses, SSIDs / BSSIDs
- remove account, device and push tokens
- hide the label with the serial/QR code on the back of the camera
- never attach a full dump, a partition image, a raw hexdump of a device-specific partition, or the full-dump sha256

## Need a full stock image?

This repository does not host eufy firmware. Dump your own camera first (see [`flashing.md`](flashing.md)) and keep that backup private.

---

**AI disclosure:** this document was produced with the assistance of an AI coding agent (OpenCode); see the "AI disclosure" section in the [README](../README.md#ai-disclosure).
