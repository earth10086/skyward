# Redmi Turbo 4 (`rodin`) — conservative port

Skyward for rodin (MediaTek Dimensity 8400-Ultra / mt6899, HyperOS 4).

## Why conservative

rodin has no standalone `recovery` partition. Its recovery ramdisk is the
`recovery` fragment (type 2) inside `vendor_boot` (header v4). The same
image also carries the **platform** fragment (type 1) that is loaded on
*every normal boot*. An earlier port replaced TEE kernel modules in that
platform fragment and injected aggressive TEE/keymint init scripts; when the
modules did not match the booted kernel, the phone hung at the first screen
and recovery would not start either.

This port only rewrites the **recovery fragment**: the platform fragment,
DTB, kernel cmdline, bootconfig and ramdisk table are kept byte-for-byte
from the stock image. Normal boot is untouched, so a broken Skyward can
never bootloop the running system.

## What is in this tree

| Path | Purpose |
|---|---|
| `devices/rodin.toml` | Device config: display, module sources, `persist` mount, five one-shot services, WLAN/supplicant, haptics, backup and wipe lists. `sleep = false` and `edl = false` for this MediaTek phone. |
| `vendor_boot.img` | Stock HyperOS 4 `vendor_boot` base (64 MB). `--base` for `tools/rodin/repack.py`; supplies the platform fragment, DTB, cmdline, bootconfig, ramdisk table and AVB fingerprint. **Required.** |
| `overlay/` | Recovery-ramdisk overlay applied by `repack.py --overlay`; every file below is added or replaced in the recovery cpio. |
| `patches/kernel-modules/` | 6.6 compatibility patches used by `.github/actions/build-rodin-modules/action.yml` to build kernel-matched `.ko` files. |

### The overlay

- `init.recovery.hardware.rc`, `init.recovery.mt6899.rc`, `system/etc/init/skyward-mtp.rc` — recovery service, USB/MTP rules.
- `system/bin/skyward-*.sh` — the five one-shot services named in
  `rodin.toml`: WiFi/conninfra loading, TEE node ownership, eSE driver
  loading and node ownership, touch stack loading, and the `wpa_supplicant`
  wrapper.
- `skyward/touch/*.ko`, `skyward/wifi/wlan_drv_gen4m_6899.ko`,
  `skyward/wifi/liblogshim.so`, `skyward/mitee/ta/*.ta`,
  `vendor/mitee/ta/*.ta` — the 13 assets byte-identical to fork commit
  `e1bac13`, which was confirmed working on the phone. **Never change
  these**: they are the touch and WLAN baseline. The recovery cpio carries
  the TAs under `/skyward/mitee/ta` so they survive `/vendor` being mounted
  later; `secure.rs` bind-mounts them over `/vendor/mitee/ta`.
- `skyward/modules/conninfra.ko` — stock `conninfra` with only the
  hard-coded pre-calibration timeout changed from 60001 ms to 3000 ms
  (3 bytes), so WLAN comes up without the 60 s wait for BT/WF callbacks a
  recovery never registers. Loaded first by `skyward-wifi-load.sh`, with a
  fallback to the stock module.
- `skyward/bin/`, `skyward/lib64/`, `skyward/vintf/` — MItee key HALs,
  their libraries and VINTF descriptions; the 0-byte files under
  `vendor/bin/hw/` are placeholders that let `skyward-programs` discover
  those programs (it starts them from the mounted vendor partition).
- `skyward/touchfeature/lib64/`, `system/bin/vendor.xiaomi.hw.touchfeature-service-recovery`,
  `vendor/firmware/`, `vendor/odm/firmware/` — Xiaomi TouchReport stack and
  its touch-panel config files.
- `system/etc/task_profiles.json` — read by `skyward-config` (`TASK_PROFILES`).

`repack.py` adds every file in the overlay to the cpio, so removing any of
them changes the recovery ramdisk even if nothing loads it at runtime.

## Build

```sh
export ANDROID_NDK_HOME=/path/to/android-ndk-r29
cargo ndk -t arm64-v8a --platform 30 build --locked --release -p skyward --target-dir target/conservative
RUSTFLAGS="-C target-feature=+crt-static" cargo ndk -t arm64-v8a --platform 30 build --locked --release -p skyward-system-init --target-dir target/conservative-init
# repack.py carries the unmodified 20 MB resources/fonts/MiSansVF.ttf verbatim:
# LZ4 HC-12 compression, canonicalization against the always-loaded platform
# fragment, internal duplicate symlinks and cross-fragment dedup keep the
# compressed vendor ramdisk under the device's ~60 MiB initrd ceiling.
python3 tools/rodin/repack.py \
  --base devices/rodin/vendor_boot.img \
  --binary target/conservative/aarch64-linux-android/release/skyward \
  --system-init target/conservative-init/aarch64-linux-android/release/system-init \
  --config devices/rodin.toml --overlay devices/rodin/overlay \
  --font resources/fonts/MiSansVF.ttf \
  --mono resources/fonts/KirkMono-Regular.ttf --mono-license resources/fonts/KirkMono-OFL.txt \
  --out out/skyward-rodin-upstream-font-vendor_boot.img
```

The GitHub workflows `.github/workflows/build.yml` and
`build-rodin-kernel-modules.yml` run the same steps in CI and publish a
release; the latter tracks new `Xiaomi_Rodin_Kernel_Enhance` releases and
rebuilds matching kernel modules.

## Flash

Find the current slot first (this is a Virtual A/B device):

```
fastboot getvar current-slot
fastboot flash vendor_boot_<a|b> skyward-rodin-conservative-vendor_boot.img
fastboot reboot recovery
```

Do **not** flash `recovery` — rodin has no such partition. Keep a copy of
the same-version stock `vendor_boot.img` to roll back:

```
fastboot flash vendor_boot_<a|b> stock_vendor_boot.img
```

## Verified on the phone

Touch, WLAN, `/data` decryption (password page and credential-encrypted
files), power-key wake, the reboot page without EDL, and the shortened
WLAN startup all work with `out/skyward-rodin-conservative-vendor_boot.img`.
The recovery fragment is the only part that differs from stock.
