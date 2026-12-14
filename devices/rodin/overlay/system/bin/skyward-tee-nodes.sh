#!/system/bin/sh
# The installed system's /vendor/etc/init/tee-supplicant.rc gives the TEE
# nodes their owner and permissions in its "on fs" action, which a recovery
# never runs. The keymint, gatekeeper, weaver and tee-supplicant programs
# the recovery starts run as "system" and cannot open root-only nodes, so
# their TEE sessions fail before the data partition can be decrypted.
# Do here only what that action does to the nodes and the properties its
# services read; the programs themselves are started by Skyward's key flow.
for node in /dev/tee0 /dev/teepriv0 /dev/rpmb0 /dev/mmcblk0rpmb \
            /dev/0:0:0:49476 /dev/ufs-bsg0; do
    [ -e "$node" ] || continue
    chmod 0660 "$node" 2>/dev/null || true
    chown system:system "$node" 2>/dev/null || true
done
chmod 0666 /dev/kmsg 2>/dev/null || true
# The supplicant's own strings name /mnt/vendor/persist/data for the secure
# world's files: without the persist partition its tee_supp_fs_init cannot
# create or read the 64K blocks there, and the keymint HAL's open_session
# never returns. Skyward mounts it from [partitions] mounted; this is the
# fallback if the phone's table could not be read, plus the two folders the
# installed system's "on fs" makes for it.
if [ ! -d /mnt/vendor/persist/data ]; then
    mkdir -p /mnt/vendor/persist 2>/dev/null || true
    if ! grep -q " /mnt/vendor/persist " /proc/mounts; then
        mount -t ext4 -o noatime,nosuid,nodev,noauto_da_alloc,commit=1,nodelalloc \
            /dev/block/by-name/persist /mnt/vendor/persist 2>/dev/null || true
    fi
    for dir in /mnt/vendor/persist/data /mnt/vendor/persist/fdsd; do
        mkdir -p "$dir" 2>/dev/null || true
        chown system:system "$dir" 2>/dev/null || true
        chmod 0755 "$dir" 2>/dev/null || true
    done
fi
setprop vendor.teefs_state ready 2>/dev/null || true
setprop ro.hardware.gatekeeper mitee 2>/dev/null || true
