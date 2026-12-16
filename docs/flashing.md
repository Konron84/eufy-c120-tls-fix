# Dumping and flashing the C120 (T8400X)

**English** | [Italiano](flashing.it.md)

## Hardware

- Board: `T8400-Main`, 2021-01-26
- SoC: Ingenic **T31X**
- Flash: **Winbond W25Q256JVEQ**, 32 MiB (256 Mbit), 3.3 V, SOP-8
- Wi-Fi: Broadcom/Synaptics (`bcmdhd.ko`), e.g. SYN4343

The flash is 32 MiB. A 16 MiB dump is truncated and must not be used.

## Enter USB boot mode

The Ingenic boot ROM exposes a permanent USB recovery mode. The device enumerates as:

```
USB ID a108:c309   Ingenic USB Boot Device
```

### Method A — OTG adapter (no disassembly)

This is the only method that requires **no disassembly at all**: dump, flash and restore can all be done through the camera's micro-USB port without opening it. The repaired camera was not flashed this way (it used Method B), but the C120 supports OTG USB boot mode.

You need a **micro-USB OTG adapter** and a **USB-A to USB-A cable**.

1. Connect the OTG adapter to the camera's micro-USB port.
2. Connect the USB-A to USB-A cable between the adapter and the PC.
3. The camera powers on and enters USB boot mode.

A normal USB-A to micro-USB cable will **not** work for this method: the OTG adapter grounds the ID pin, which is what selects boot mode.

### Method B — short the flash pins (board open)

Works with a normal micro-USB cable and does not need an OTG adapter. **This is the method used on the repaired C120**: a normal micro-USB cable and a short across pins 5–6 with tweezers, no soldering, no OTG adapter.

1. Camera unplugged.
2. Plug the micro-USB cable into the camera, leave the PC end disconnected.
3. Short **pins 5 and 6** of the SPI flash with tweezers.
4. While holding the short, connect the USB cable to the PC.
5. Wait 1–2 seconds, release the short.

SOP-8 pinout (pin 1 = dot, numbering counter-clockwise):

```
        ┌──U──┐
  CS# 1 │•    │ 8  VCC 3.3V
  DO  2 │     │ 7  HOLD#/RESET#
  WP# 3 │     │ 6  CLK
  GND 4 │     │ 5  DI (MOSI)
        └─────┘
```

Pins 5 and 6 are the two pins in the corner diagonally opposite the dot (bottom-right when the dot is top-left). Annotated photo of the actual C120 board: [`img/flash-pins-annotated.jpg`](img/flash-pins-annotated.jpg).

Short **only** pins 5 and 6 of the flash. Do not short the SoC or other chips, and never short 5 V to GND.

### If the port is power-only

Some cameras have a power-only micro-USB port. The C120's port is known to work with the OTG method, so its data lines are connected. If your unit still does not enumerate, solder to the labelled test pads on the main board:

```
5V   DP   DM   GND   BOOT0
```

- `5V`  ← USB VBUS (red)
- `GND` ← USB GND (black)
- `DP`  ← USB D+ (green)
- `DM`  ← USB D− (white)

Then use method B (short pins 5–6) to force boot mode. `BOOT0` is a boot strap; it can be tried pulled to GND at power-up, but this is not documented and not required.

## Read the flash first

Always make a full backup before writing anything.

- [webflash.thingino.com](https://webflash.thingino.com/) (Chrome/Edge) — detects the SoC and can read/write.
- [thingino-dfu](https://github.com/wltechblog/thingino-dfu) — command line, Linux/macOS/Windows/Android.

Check the result:

```bash
ls -l dump.bin        # must be 33554432 bytes
shasum -a 256 dump.bin
```

## Write the patched image

Write the full 32 MiB `patched.bin` produced by `scripts/patch_firmware.sh`.

The image is byte-identical to your dump except for the `appfs` partition, so MAC addresses, serial number and `nv` data are preserved.

If your tool supports writing a single partition, `appfs` starts at **0x6C0000** and is **14336 KiB** long. Writing only that region is equivalent and slightly safer.

## Verify after flashing

- Let the camera boot and try to register in the eufy app. On the repaired C120 the camera registered and worked normally again after flashing the patched image with Method B.
- If it still fails, check the clock: the current Amazon leaf certificate is valid from **2026-10-27**. A camera with a wrong clock fails with a different alert (`bad_certificate` / `certificate_expired`).
- If you have UART access, the kernel console is disabled (`console=null`), so you only get u-boot output. The app logs go to files on the device.

## Firmware updates and durability

The patch lives in the `appfs` partition. An eufy firmware update can rewrite `appfs` (or the whole flash) and restore the stock bundle without `Amazon Root CA 1`; eufy could also rotate its certificates again. **We don't know whether, or for how long, the fix will survive a future update** — no firmware update has been tested with this patch.

As of December 2026 the newest publicly known official firmware for the T31X/SC3235 C120 is **3.1.9.7** (build 2023-09-16, rolled out around 2023-10-03) and the camera offers no update. eufy publishes no per-model changelog and rolls out OTA in waves, so this is not absolute proof that no newer build exists. The `2.2.0.0` branch belongs to units with different chips (chip shortage), i.e. a different hardware revision. The C120 also appears to be discontinued.

- Do not assume the fix is permanent.
- After any firmware update, if the camera stops registering, dump the flash again and run `./scripts/inspect_dump.sh dump.bin`. If it reports `stock`, re-apply the patch; if the new firmware already includes the Amazon root, nothing is needed.
- If you want to control when the camera firmware changes, avoid automatic updates.

## Recovery

Flash your original 32 MiB dump back with the same procedure. The bootloader does not verify signatures, so the stock image always boots.

## UART (optional)

The board exposes UART on the back side (TX/RX/GND). It is useful for u-boot logs but **not** for dumping the flash: the kernel console is disabled and transferring 32 MiB over serial is impractical.

If you use it:

- 3.3 V levels, 115200 8N1
- camera TX → adapter RX
- camera RX → adapter TX
- common GND
- never connect a 5 V adapter

## Warnings

- Use a 3.3 V SPI programmer/clip if you read the flash directly (the W25Q256 is not 5 V tolerant; some CH341A clones put 5 V on the data lines).
- In-circuit SPI reading often fails because the SoC holds the bus; hold the SoC in reset or desolder.
- Do not power the camera from two sources at once.
- Keep a copy of the original dump in more than one place.
- No warranty and no liability: flashing is at your own risk, see the disclaimer in the [README](../README.md#disclaimer).

---

**AI disclosure:** this document was produced with the assistance of an AI coding agent (OpenCode); see the "AI disclosure" section in the [README](../README.md#ai-disclosure). The procedure was tested on a real eufy C120 (T8400X).
