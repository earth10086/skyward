#!/system/bin/sh
# Load the touch stack and hand it to TouchReport without holding up the
# recovery's UI. The three bus/IPI modules are already loaded by the stock
# recovery's modules.load.recovery; scp.ko only has to exist so the touch
# drivers' SCP symbols resolve, its own init is patched to do nothing.
setprop vendor.touch.modules.ready 0
export LD_LIBRARY_PATH=/skyward/touchfeature/lib64:/system/lib64:/vendor/lib64:/odm/lib64

load_module() {
    module="$1"
    name="${module%.ko}"
    if grep -q "^${name} " /proc/modules 2>/dev/null; then
        echo "$name is already loaded"
        return 0
    fi
    echo "loading $name"
    # Try a normal load first; on newer kernels the 6.6.118 touch modules have a
    # different vermagic, so fall back to force load (mirrors the stock system).
    if timeout 5 insmod "$module" 2>/tmp/insmod-"$name".log; then
        echo "$name loaded"
    elif timeout 5 insmod -f "$module" 2>/tmp/insmod-"$name".log; then
        echo "$name force-loaded"
    else
        echo "failed to load $name" >&2
        cat /tmp/insmod-"$name".log >&2 || true
    fi
}

# Load the common touch controller stack. Redmi Turbo 4 ships both Goodix and
# Focaltech panels, so both drivers are loaded; the right one probes and the
# other quietly fails. The boost modules mirror the stock system's load set and
# are required for touch to function on 6.6.163/6.6.164 kernels.
load_module /skyward/touch/mtk_ioctl_touch_boost.ko
load_module /skyward/touch/touch_boost.ko
load_module /skyward/touch/pgboost.ko
load_module /skyward/touch/scp.ko
load_module /skyward/touch/xiaomi_touch_rodin.ko
load_module /skyward/touch/goodix_core_rodin.ko
load_module /skyward/touch/focaltech_touch_rodin.ko

setprop vendor.touch.modules.ready 1

# Start Xiaomi TouchReport in the background. It turns the raw touch frames
# from the controller driver into /dev/input events.
(
    exec /system/bin/vendor.xiaomi.hw.touchfeature-service-recovery
) > /tmp/touchfeature.log 2>&1 &

# Wait for a recognised touch input device to appear, then load the haptic
# motor driver. Loading haptics after the touch stack avoids probe ordering
# issues seen on this device.
attempt=0
while [ "$attempt" -lt 50 ]; do
    for name_path in /sys/class/input/input*/name; do
        name="$(cat "$name_path" 2>/dev/null)"
        case "$name" in
            goodix_ts|focaltech_ts|fts_ts)
                echo "touch input ready: $name"
                load_module /skyward/touch/si_haptic.ko
                exit 0
                ;;
        esac
    done
    attempt=$((attempt + 1))
    sleep 0.1
done

echo "touch input did not become ready; continuing without haptics" >&2
exit 0
