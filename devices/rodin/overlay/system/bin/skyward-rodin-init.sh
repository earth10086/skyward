#!/system/bin/sh
# Rodin recovery setup: TEE device nodes and persist mount for MItee decrypt.

set -e

mkdir -p /mnt/vendor/persist
mount -t ext4 -o ro,noatime,nosuid,nodev,noload \
    /dev/block/by-name/persist /mnt/vendor/persist || true

chmod 0660 /dev/tee0 /dev/teepriv0 /dev/rpmb0 /dev/mmcblk0rpmb /dev/ufs-bsg0 /dev/nq-nci /dev/p73 2>/dev/null || true
chown system:system /dev/tee0 /dev/teepriv0 /dev/rpmb0 /dev/mmcblk0rpmb /dev/ufs-bsg0 2>/dev/null || true
chown nfc:radio /dev/nq-nci 2>/dev/null || true
chown system:secure_element /dev/p73 2>/dev/null || true
chmod 0666 /dev/kmsg 2>/dev/null || true

setprop vendor.teefs_state ready
setprop ro.hardware.gatekeeper mitee
