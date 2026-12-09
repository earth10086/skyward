#!/system/bin/sh
# Load the MediaTek TEE/FF-A modules required by keymint/gatekeeper/weaver.
# On 6.6.164 third-party kernels the modules from HyperOS4 vendor_dlkm have a
# different vermagic, so force-load is used as a fallback.
set -e

# Only do this on third-party 6.6.164 kernels.  On the stock HyperOS4 kernel
# the recovery's own modules.load.recovery already loads every needed module;
# pre-loading TEE modules here can make modprobe/insmod abort the rest of the
# module list and break display/touch.
kr=$(uname -r)
case "$kr" in
    *6.6.164*) ;;
    *) echo "skyward-tee-load: kernel $kr, nothing to do"; exit 0 ;;
esac

load_module() {
    module="$1"
    name="${module%.ko}"
    name="${name##*/}"
    if grep -q "^${name} " /proc/modules 2>/dev/null; then
        echo "$name is already loaded"
        return 0
    fi
    echo "loading $name"
    if timeout 5 insmod "$module" 2>/tmp/insmod-"$name".log; then
        echo "$name loaded"
    elif timeout 5 insmod -f "$module" 2>/tmp/insmod-"$name".log; then
        echo "$name force-loaded"
    else
        echo "failed to load $name" >&2
        cat /tmp/insmod-"$name".log >&2 || true
    fi
}

# Core FF-A / TEE transport modules first.
for mod in /lib/modules/arm_ffa.ko /lib/modules/ffa_v11.ko; do
    [ -f "$mod" ] && load_module "$mod"
done

# Performance / debug helper used by mitee.
for mod in /lib/modules/teeperf.ko; do
    [ -f "$mod" ] && load_module "$mod"
done

# MItee TEE driver.
for mod in /lib/modules/mitee.ko; do
    [ -f "$mod" ] && load_module "$mod"
done

# Load any additional TEE/gatekeeper/keystore related modules that happen to
# be present in the bundled vendor_dlkm set.
for mod in /lib/modules/*tee*.ko /lib/modules/*keymint*.ko /lib/modules/*keymaster*.ko /lib/modules/*gatekeeper*.ko /lib/modules/*weaver*.ko /lib/modules/*secure*.ko; do
    [ -f "$mod" ] || continue
    load_module "$mod"
done

# Ensure tee-supplicant can see the devices.
chmod 0660 /dev/tee0 2>/dev/null || true
chmod 0660 /dev/teepriv0 2>/dev/null || true
chown system system /dev/tee0 2>/dev/null || true
chown system system /dev/teepriv0 2>/dev/null || true

setprop vendor.tee.modules.ready 1
exit 0
