#!/system/bin/sh
# K60-Ultra-style rodin keymint setup: bind-mount the MItee CA binaries onto
# the trusted /vendor/bin paths, load TEE modules, start tee-supplicant, and
# tell the Skyward keymint/gatekeeper/weaver/secure_element services they may
# start once tee-supplicant is ready.

set -e

log() {
    echo "$@" >&2
    echo "$@" >> /tmp/skyward-keymint.log
}

wait_for_init_service() {
    svc="$1"
    timeout_ms="${2:-15000}"
    elapsed=0
    while [ "$elapsed" -lt "$timeout_ms" ]; do
        state=$(getprop "init.svc.$svc" 2>/dev/null)
        [ "$state" = "running" ] && return 0
        sleep 0.1
        elapsed=$((elapsed + 100))
    done
    return 1
}

# /vendor is already mounted by the time this Skyward service runs.
if ! grep -q " /vendor " /proc/mounts 2>/dev/null; then
    log "skyward-keymint-setup: /vendor not mounted, aborting"
    exit 1
fi

# Load TEE modules.  On the stock HyperOS4 6.6.118 kernel they are already
# loaded by modules.load.recovery; on third-party 6.6.164 kernels the helper
# force-loads the self-compiled modules.
if [ -x /system/bin/skyward-tee-load.sh ]; then
    /system/bin/sh /system/bin/skyward-tee-load.sh >> /tmp/skyward-keymint.log 2>&1 || log "tee-load returned $?"
fi

# Make persist available where the MItee trusted apps expect it.
mkdir -p /mnt/vendor/persist
mount -t ext4 -o ro,noatime,nosuid,nodev,noload \
    /dev/block/by-name/persist /mnt/vendor/persist 2>/dev/null || true

# Ensure the trusted vendor paths exist and bind the recovery-ramdisk MItee
# CA binaries onto them.  rodin's TEE checks the executable path, so the real
# binaries live under /skyward/bin but are made visible at /vendor/bin/... .
mkdir -p /vendor/bin /vendor/bin/hw

bind_mount() {
    src="$1"
    dst="$2"
    if [ ! -f "$src" ]; then
        log "bind_mount: missing source $src"
        return 1
    fi
    if [ -f "$dst" ] && [ ! -L "$dst" ]; then
        mv "$dst" "${dst}.skyward" 2>/dev/null || true
    fi
    if [ -L "$dst" ]; then
        rm -f "$dst" 2>/dev/null || true
    fi
    mount -o bind "$src" "$dst" || {
        log "bind_mount: failed to bind $src -> $dst"
        return 1
    }
    log "bind_mount: $src -> $dst"
}

bind_mount /skyward/bin/tee-supplicant /vendor/bin/tee-supplicant
bind_mount /skyward/bin/android.hardware.security.keymint@3.0-service.mitee /vendor/bin/hw/android.hardware.security.keymint@3.0-service.mitee
bind_mount /skyward/bin/android.hardware.gatekeeper-service.mitee /vendor/bin/hw/android.hardware.gatekeeper-service.mitee
bind_mount /skyward/bin/vendor.xiaomi.hardware.secure_element-service /vendor/bin/hw/vendor.xiaomi.hardware.secure_element-service
bind_mount /skyward/bin/android.hardware.weaver-service.nxp /vendor/bin/hw/android.hardware.weaver-service.nxp

# Re-apply TEE device node permissions in case the modules just created them.
chmod 0660 /dev/tee0 /dev/teepriv0 /dev/rpmb0 /dev/mmcblk0rpmb /dev/ufs-bsg0 2>/dev/null || true
chown system:system /dev/tee0 /dev/teepriv0 /dev/rpmb0 /dev/mmcblk0rpmb /dev/ufs-bsg0 2>/dev/null || true
chmod 0666 /dev/kmsg 2>/dev/null || true

setprop vendor.teefs_state ready
setprop ro.hardware.gatekeeper mitee

# Start the init-managed tee-supplicant service and wait for it.
setprop ctl.start tee-supplicant
if wait_for_init_service tee-supplicant 15000; then
    log "tee-supplicant is running"
else
    log "tee-supplicant did not start in time"
fi

setprop vendor.tee.ready 1
log "skyward-keymint-setup finished"
exit 0
