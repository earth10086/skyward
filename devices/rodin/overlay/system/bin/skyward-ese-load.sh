#!/system/bin/sh
# The installed system loads the NFC and eSE drivers from its dlkm
# partitions in first-stage init, and its init.project.rc gives /dev/p73
# and /dev/nq-nci to the nfc account in "on fs". A recovery does neither.
#
# Xiaomi's secure element HAL uses libmigpese, which powers the NXP P61
# through /dev/p73 and opens a session with the GPMESE trusted
# application. Without the drivers the HAL reports "eSE-Hal Init failed",
# OMAPI has no card behind eSE1, and the NXP weaver's getConfig answers
# "Failed to retrieve slots info" -- which is what stops an entered
# password from opening the credential-encrypted files of user 0.
#
# Load only the phone's own stock modules, in the order its
# vendor_dlkm/lib/modules/modules.load lists them, and do only what the
# installed system's "on fs" does to the two nodes. Skyward starts the
# HALs after every one-shot service has run.
loaded() { grep -q "^$1 " /proc/modules 2>/dev/null; }

# The NFC core needs rfkill, which this recovery loads later with the
# WLAN stack; the SPI master and I2C bus drivers come from
# modules.load.recovery and are already up when this runs.
if ! loaded rfkill; then
    insmod /system_dlkm/lib/modules/rfkill.ko 2>/dev/null || true
fi
if ! loaded nfc; then
    insmod /system_dlkm/lib/modules/nfc.ko 2>/dev/null || true
fi
if ! loaded nxp_i2c; then
    insmod /vendor_dlkm/lib/modules/nxp_i2c.ko 2>/dev/null || true
fi
if ! loaded p73; then
    insmod /vendor_dlkm/lib/modules/p73.ko 2>/dev/null || true
fi

for node in /dev/p73 /dev/nq-nci; do
    [ -e "$node" ] || continue
    chmod 0660 "$node" 2>/dev/null || true
    chown nfc:nfc "$node" 2>/dev/null || chown system:system "$node" 2>/dev/null || true
done
