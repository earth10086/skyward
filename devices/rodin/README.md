# Redmi Turbo 4 (`rodin`) — conservative port

Skyward for rodin (MediaTek Dimensity 8400-Ultra / mt6899, HyperOS 4), built
with a **conservative** strategy: the phone's normal boot path is never
touched, so this image cannot cause a bootloop of the running system.

## Why conservative

rodin has no standalone `recovery` partition. Its recovery ramdisk is the
`recovery` fragment inside `vendor_boot` (header v4). `vendor_boot` also holds
the **platform** fragment that is loaded on *every normal boot*. A previous
port replaced TEE kernel modules in that platform fragment and injected
aggressive TEE/keymint init scripts; if those modules did not match the booted
kernel, the phone hung at the first screen and even recovery would not start.

This port follows the approach validated on the similar MediaTek device
`lapis` (issue kirklin/skyward#109): **only the recovery fragment is
rewritten; the platform fragment is preserved byte for byte.** Normal boot,
DTB and kernel cmdline are identical to stock. If Skyward fails to start, the
phone still boots into the system normally.

## What is in this tree

- `devices/rodin.toml` — device config (display, sources, haptics, backups,
  wipe). WLAN and the TEE init service are left out on purpose.
- `devices/rodin/vendor_boot.img` — the stock HyperOS 4 `vendor_boot` base.
- `devices/rodin/overlay/` — minimal recovery-ramdisk overlay: the recovery
  service / touch loader init script, touch drivers and Xiaomi TouchReport
  libraries, MTP rule and firmware. **No TEE/keymint scripts** — those are not
  used by the stock-source build.
- `devices/rodin/MiSansVF-subset.ttf` — subset font that fits the 64 MB
  partition.

Source changes relative to upstream are limited to three platform-generic
patches from the `lapis` port (fstab named by `ro.hardware`, backlight found
among LEDs, and the `skyward-pack fragment` command). Everything else is
stock upstream `kirklin/skyward`.

## Build

```sh
export ANDROID_NDK_HOME=/path/to/android-ndk-r29
cargo ndk -t arm64-v8a --platform 30 build --locked --release -p skyward --target-dir target/conservative
RUSTFLAGS="-C target-feature=+crt-static" cargo ndk -t arm64-v8a --platform 30 build --locked --release -p skyward-system-init --target-dir target/conservative-init
python3 tools/rodin/repack.py \
  --base devices/rodin/vendor_boot.img \
  --binary target/conservative/aarch64-linux-android/release/skyward \
  --system-init target/conservative-init/aarch64-linux-android/release/system-init \
  --config devices/rodin.toml --overlay devices/rodin/overlay \
  --font devices/rodin/MiSansVF-subset.ttf \
  --mono resources/fonts/KirkMono-Regular.ttf --mono-license resources/fonts/KirkMono-OFL.txt \
  --out out/skyward-rodin-conservative-vendor_boot.img
```

## Flash

Find the current slot first (this is a Virtual A/B device):

```
fastboot getvar current-slot
fastboot flash vendor_boot_<a|b> skyward-rodin-conservative-vendor_boot.img
fastboot reboot recovery
```

Do **not** flash `recovery` — rodin has no such partition. Keep a copy of the
same-version stock `vendor_boot.img` to roll back:

```
fastboot flash vendor_boot_<a|b> stock_vendor_boot.img
```

## Touch and WLAN

The touch/WLAN `.ko` files in `overlay/skyward/` are byte-identical to the
ones at fork commit `e1bac13`, which was confirmed working on the phone with
all kernels. They are loaded by `skyward-touch-load.sh` (from the recovery
init script) and `skyward-wifi-load.sh` plus the `[wlan]` service in
`rodin.toml` / `skyward-wpa.sh`. These files were never changed after
`e1bac13`; only the loading configuration was restored to enable them.

## Known limits of the conservative build

- The platform fragment's TEE modules are the stock `6.6.118` ones. The
  TEE/keymint init service from the aggressive port is intentionally **not**
  included (it is the bootloop-prone part), so `/data` decryption is likely
  **not** available. This is the trade-off for never breaking normal boot.
