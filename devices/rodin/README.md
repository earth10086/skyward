# Redmi Turbo 4 (`rodin`) — official kernel 6.6.118 port

Skyward for rodin (MediaTek Dimensity 8400-Ultra / mt6899, HyperOS 4), locked
to the **stock HyperOS 4 kernel (Linux 6.6.118)**.

## Kernel policy of this branch

Branch `rodin/official-6.6.118` is forked from `rodin/conservative` and fixes
the kernel target to the official ROM package (`img/`):

| Item | Value |
|---|---|
| Official `boot.img` kernel | `6.6.118-android15-8-gf72a02f47f4b-abogki551678766-4k` |
| Official module vermagic (`vendor_dlkm`, platform fragment, overlay) | `6.6.118-android15-8-g54a15cf3acba-4k` |
| `focaltech_touch_rodin.ko` (e1bac13 protected asset) | `6.6.77-android15-8-g358a69b2ec0f-4k` |

The two 6.6.118 strings differ in the official package itself (the GKI kernel
carries the `-abogki<buildid>` suffix, the vendor modules carry the source
commit); this branch preserves that stock pairing exactly.

Differences from `rodin/conservative`:

- The `Xiaomi_Rodin_Kernel_Enhance` (6.6.164) tracking workflow and its
  module-build action, compatibility patches, release record and helper
  scripts are **removed**. Nothing here replaces `.ko` files or rebuilds the
  platform fragment.
- `build.yml` has a guard step that fails the build if any overlay module is
  not stock 6.6.118 (with the one 6.6.77 touch exception), and its release
  notes/tags are fixed to `rodin-official-6.6.118-*`.
- The recovery overlay and Rust sources are byte-identical to
  `rodin/conservative`; only the CI and the packaging policy differ.

Use `rodin/conservative` if you boot the enhanced 6.6.164 kernel.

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
| `vendor_boot.img` | Stock HyperOS 4 `vendor_boot` base (64 MB, SHA256 `206e4f72…2ab28a7`). `--base` for `tools/rodin/repack.py`; supplies the platform fragment, DTB, cmdline, bootconfig, ramdisk table and AVB fingerprint. **Required.** |
| `overlay/` | Recovery-ramdisk overlay applied by `repack.py --overlay`; every file below is added or replaced in the recovery cpio. All 7 `.ko` files are the official 6.6.118 build except the protected 6.6.77 touch module. |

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
  (3 bytes, `0x18dd4`), so WLAN comes up without the 60 s wait for BT/WF
  callbacks a recovery never registers. Loaded first by
  `skyward-wifi-load.sh`, with a fallback to the stock module.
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
# The full upstream font (resources/fonts/MiSansVF.ttf) is ~19 MB and does
# not fit in the 64 MiB partition; generate the ~790 KB subset at build time.
python3 tools/rodin/subset-font.py --out /tmp/MiSansVF-subset.ttf
python3 tools/rodin/repack.py \
  --base devices/rodin/vendor_boot.img \
  --binary target/conservative/aarch64-linux-android/release/skyward \
  --system-init target/conservative-init/aarch64-linux-android/release/system-init \
  --config devices/rodin.toml --overlay devices/rodin/overlay \
  --font /tmp/MiSansVF-subset.ttf \
  --mono resources/fonts/KirkMono-Regular.ttf --mono-license resources/fonts/KirkMono-OFL.txt \
  --out out/skyward-rodin-official-6.6.118-vendor_boot.img
```

`.github/workflows/build.yml` runs the same steps in CI: it asserts the
stock 6.6.118 vermagic, never passes `--platform-overlay`, and publishes a
release tagged `rodin-official-6.6.118-<timestamp>` on tags/manual runs.

## Flash

Find the current slot first (this is a Virtual A/B device):

```
fastboot getvar current-slot
fastboot flash vendor_boot_<a|b> skyward-rodin-official-6.6.118-vendor_boot.img
fastboot reboot recovery
```

Do **not** flash `recovery` — rodin has no such partition. Keep a copy of
the same-version stock `vendor_boot.img` to roll back:

```
fastboot flash vendor_boot_<a|b> stock_vendor_boot.img
```

## Verification status

The recovery implementation (touch, WLAN, `/data` decryption, power-key
wake, reboot page without EDL, shortened WLAN startup) was verified on the
phone while it booted the enhanced 6.6.164 kernel. This branch keeps that
implementation unchanged and restores the exact stock 6.6.118 module set, so
it is the correct target for the official kernel; **a flash-and-test cycle on
the official 6.6.118 kernel itself has not yet been performed**.

`out/skyward-rodin-official-6.6.118-vendor_boot.img` was checked to be
67,108,864 bytes with a valid AVB hash footer, a byte-identical platform
fragment, DTB, cmdline and bootconfig, and 190 recovery cpio entries.
