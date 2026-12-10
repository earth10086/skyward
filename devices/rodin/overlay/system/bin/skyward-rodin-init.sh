#!/system/bin/sh
# Rodin recovery setup: mount persist, set TEE device node permissions, and
# bind-mount the MItee CA binaries onto the trusted /vendor/bin paths once
# /vendor is mounted.  The bind mount must happen after /vendor is mounted,
# otherwise the real /vendor partition hides the bind-mounted files.

log() {
    echo "$@" >&2
    echo "$@" >> /tmp/skyward-rodin-init.log
}

wait_for_vendor() {
    timeout_ms="${1:-30000}"
    elapsed=0
    while [ "$elapsed" -lt "$timeout_ms" ]; do
        if grep -q " /vendor " /proc/mounts 2>/dev/null; then
            return 0
        fi
        sleep 0.1
        elapsed=$((elapsed + 100))
    done
    return 1
}

mkdir -p /mnt/vendor/persist
mount -t ext4 -o ro,noatime,nosuid,nodev,noload \
    /dev/block/by-name/persist /mnt/vendor/persist 2>/dev/null || log "persist mount failed"

chmod 0660 /dev/tee0 /dev/teepriv0 /dev/rpmb0 /dev/mmcblk0rpmb /dev/ufs-bsg0 /dev/nq-nci /dev/p73 2>/dev/null || true
chown system:system /dev/tee0 /dev/teepriv0 /dev/rpmb0 /dev/mmcblk0rpmb /dev/ufs-bsg0 2>/dev/null || true
chown nfc:radio /dev/nq-nci 2>/dev/null || true
chown system:secure_element /dev/p73 2>/dev/null || true
chmod 0666 /dev/kmsg 2>/dev/null || true

setprop vendor.teefs_state ready || true
setprop ro.hardware.gatekeeper mitee || true

# Wait for Skyward to mount /vendor before bind-mounting the MItee binaries.
if ! wait_for_vendor 30000; then
    log "rodin-init: /vendor not mounted after 30s, skipping keymint bind-mounts"
    setprop vendor.skyward.keymint_ready 0
    exit 0
fi

mkdir -p /vendor/bin /vendor/bin/hw

bind_mount() {
    src="$1"
    dst="$2"
    if [ ! -f "$src" ]; then
        log "bind_mount: missing source $src"
        return 0
    fi
    if [ -f "$dst" ] && [ ! -L "$dst" ]; then
        mv "$dst" "${dst}.skyward" 2>/dev/null || true
    fi
    if [ -L "$dst" ]; then
        rm -f "$dst" 2>/dev/null || true
    fi
    mount -o bind "$src" "$dst" 2>/dev/null || {
        log "bind_mount: failed to bind $src -> $dst"
        return 0
    }
    log "bind_mount: $src -> $dst"
}

bind_mount /skyward/bin/tee-supplicant /vendor/bin/tee-supplicant
bind_mount /skyward/bin/android.hardware.security.keymint@3.0-service.mitee /vendor/bin/hw/android.hardware.security.keymint@3.0-service.mitee
bind_mount /skyward/bin/android.hardware.gatekeeper-service.mitee /vendor/bin/hw/android.hardware.gatekeeper-service.mitee
bind_mount /skyward/bin/vendor.xiaomi.hardware.secure_element-service /vendor/bin/hw/vendor.xiaomi.hardware.secure_element-service
bind_mount /skyward/bin/android.hardware.weaver-service.nxp /vendor/bin/hw/android.hardware.weaver-service.nxp

start_bg() {
    label="$1"
    shift
    nohup "$@" >/tmp/skyward-${label}.log 2>&1 &
    log "started $label (pid $!)"
}

export LD_LIBRARY_PATH=/skyward/lib64:/system/lib64:/vendor/lib64
export LD_PRELOAD=/skyward/lib64/librodin_libcxx_compat.so

# Load the TEE kernel modules first.  ffa_v11 provides the FFA transport,
# mitee is the TEE driver, and teeperf is required for TEE performance.
# On 6.6.164 these are rebuilt; on official HyperOS4 they are the stock
# modules (force-loaded by the kernel because CONFIG_MODULE_FORCE_LOAD=y).
load_tee_module() {
    mod="$1"
    if [ -f "/lib/modules/${mod}.ko" ]; then
        if insmod "/lib/modules/${mod}.ko" 2>/dev/null; then
            log "loaded ${mod}.ko"
        else
            log "failed to load ${mod}.ko (may already be loaded or mismatch)"
        fi
    else
        log "missing ${mod}.ko"
    fi
}

load_tee_module ffa_v11
load_tee_module mitee
load_tee_module teeperf
load_tee_module sec
load_tee_module rpmb
load_tee_module rpmb-mtk

# Wait for the TEE device nodes to appear.
sleep 0.5

# Start MItee/TEE services directly instead of relying on init.rc service
# definitions, which cause init to crash in recovery when the binaries are
# bind-mounted after /vendor is mounted.
start_bg tee-supplicant /vendor/bin/tee-supplicant

# Give tee-supplicant a moment to bring up the TEE before starting keymint.
sleep 0.5

start_bg keymint /vendor/bin/hw/android.hardware.security.keymint@3.0-service.mitee
start_bg secure_element /vendor/bin/hw/vendor.xiaomi.hardware.secure_element-service
start_bg weaver /vendor/bin/hw/android.hardware.weaver-service.nxp

# Gatekeeper depends on secure_element being ready; delay it slightly.
sleep 0.5
start_bg gatekeeper /vendor/bin/hw/android.hardware.gatekeeper-service.mitee

setprop vendor.skyward.keymint_ready 1
log "rodin-init: keymint bind-mounts and direct starts done"
exit 0
