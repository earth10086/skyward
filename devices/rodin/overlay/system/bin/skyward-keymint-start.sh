#!/system/bin/sh
# Start MItee keymint/gatekeeper/weaver services after Skyward has mounted
# /vendor.  Running this as a Skyward service guarantees vendor is already
# mounted, so the file-level bind mounts onto /vendor/bin/ do not block
# Skyward's own vendor mount (which was breaking touch/WLAN).

set -e

log() {
    echo "$@" >&2
    echo "$@" >> /tmp/skyward-keymint.log
}

wait_for_file() {
    file="$1"
    timeout_ms="${2:-5000}"
    elapsed=0
    while [ "$elapsed" -lt "$timeout_ms" ]; do
        [ -e "$file" ] && return 0
        sleep 0.1
        elapsed=$((elapsed + 100))
    done
    return 1
}

wait_for_service() {
    svc="$1"
    timeout_ms="${2:-10000}"
    elapsed=0
    while [ "$elapsed" -lt "$timeout_ms" ]; do
        state=$(getprop "init.svc.$svc" 2>/dev/null)
        [ "$state" = "running" ] && return 0
        sleep 0.1
        elapsed=$((elapsed + 100))
    done
    return 1
}

# /vendor must already be mounted because this is a Skyward service, but wait
# a moment for the bind mount targets to settle.
if ! grep -q " /vendor " /proc/mounts 2>/dev/null; then
    log "skyward-keymint-start: /vendor not mounted yet, waiting..."
    wait_for_file /proc/mounts 1000 || true
fi

# Load TEE modules.  On the stock HyperOS4 6.6.118 kernel they are already
# loaded by modules.load.recovery; on third-party 6.6.164 kernels the helper
# force-loads the self-compiled modules.
if [ -x /system/bin/skyward-tee-load.sh ]; then
    /system/bin/sh /system/bin/skyward-tee-load.sh >> /tmp/skyward-keymint.log 2>&1 || log "tee-load returned $?"
fi

# Ensure the trusted vendor paths exist and bind the recovery-ramdisk MItee
# CA binaries onto them.  The TEE checks the executable path, so the service
# definitions in init.recovery.keymint.rc point at /vendor/bin/... even though
# the real binary lives under /skyward/bin/.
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

# Make persist available; Skyward's rodin-init service usually does this,
# but ensure it is present before tee-supplicant starts.
mkdir -p /mnt/vendor/persist
mount -t ext4 -o ro,noatime,nosuid,nodev,noload \
    /dev/block/by-name/persist /mnt/vendor/persist 2>/dev/null || true

setprop vendor.teefs_state ready
setprop ro.hardware.gatekeeper mitee

# Start tee-supplicant; the property triggers in init.recovery.keymint.rc
# start keymint, secure_element, weaver, and then gatekeeper.
setprop ctl.start tee-supplicant

if wait_for_service tee-supplicant 10000; then
    log "tee-supplicant running"
else
    log "tee-supplicant did not start in time"
fi

log "skyward-keymint-start finished"
exit 0
