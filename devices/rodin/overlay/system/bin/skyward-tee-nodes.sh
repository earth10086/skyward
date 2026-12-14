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
setprop vendor.teefs_state ready 2>/dev/null || true
setprop ro.hardware.gatekeeper mitee 2>/dev/null || true
