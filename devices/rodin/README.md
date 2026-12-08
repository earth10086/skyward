# Redmi Turbo 4 (`rodin`)

This device configuration is based on the existing ported Skyward image for
rodin and cross-checked against the OrangeFox-rodin-source device tree.

## What is here

- `devices/rodin.toml` — main device configuration (display, modules, haptics,
  WLAN, services, update/backup/wipe settings).
- `devices/rodin/overlay/` — files that must be present in the recovery
  ramdisk for rodin:
  - `init.recovery.hardware.rc`
  - `init.recovery.mt6899.rc`
  - `system/bin/skyward-touch-load.sh`
  - `system/bin/skyward-wifi-load.sh`
  - `system/bin/skyward-wpa.sh`
  - `system/etc/init/skyward-mtp.rc`
  - `system/etc/task_profiles.json`

## Drivers

rodin is a MediaTek Dimensity 8400-Ultra (mt6899) device. The recovery relies
on the following drivers, loaded by the scripts above:

- Touch / haptics:
  - `skyward/touch/scp.ko`
  - `skyward/touch/xiaomi_touch_rodin.ko`
  - `skyward/touch/goodix_core_rodin.ko`
  - `skyward/touch/si_haptic.ko`
  - `skyward/touchfeature/lib64/` libraries for Xiaomi TouchReport
- WLAN:
  - `skyward/wifi/wlan_drv_gen4m_6899.ko`
  - `skyward/wifi/liblogshim.so`
  - plus dependencies from `system_dlkm`/`vendor` (`rfkill`, `cfg80211`,
    `conninfra`, `connscp`, `connfem`, `wmt_chrdev_wifi_connac2`, `mddp`, ...)

These binaries are **not committed** to this repository. They are taken from
rodin's stock firmware (or from an already-ported Skyward `vendor_boot.img`)
by the build script.

## Building

rodin uses a `vendor_boot` image (header version 4) instead of a standalone
`recovery` partition. Use the helper script:

```bash
./tools/rodin/build-rodin.sh \
  --base /path/to/stock-or-ported-rodin-vendor_boot.img \
  --out out/skyward-rodin.img
```

See `tools/rodin/README.md` for details.
