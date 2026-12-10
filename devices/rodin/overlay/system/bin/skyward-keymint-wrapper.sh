#!/system/bin/sh
# Wrapper for rodin's MItee keymint/gatekeeper/weaver/secure_element services.
# Skyward services cannot set LD_PRELOAD directly, so this wrapper sets the
# compatibility shim and execs the real binary from its bind-mounted vendor path.

set -e

export LD_LIBRARY_PATH=/skyward/lib64:/system/lib64:/vendor/lib64
export LD_PRELOAD=/skyward/lib64/librodin_libcxx_compat.so

case "$1" in
    keymint)
        exec /vendor/bin/hw/android.hardware.security.keymint@3.0-service.mitee
        ;;
    gatekeeper)
        exec /vendor/bin/hw/android.hardware.gatekeeper-service.mitee
        ;;
    secure_element)
        exec /vendor/bin/hw/vendor.xiaomi.hardware.secure_element-service
        ;;
    weaver)
        exec /vendor/bin/hw/android.hardware.weaver-service.nxp
        ;;
    *)
        echo "usage: $0 {keymint|gatekeeper|secure_element|weaver}" >&2
        exit 1
        ;;
esac
