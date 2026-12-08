#!/system/bin/sh
# Load the touch stack and hand it to TouchReport without holding up the
# recovery's UI. The three bus/IPI modules are already loaded by the stock
# recovery's modules.load.recovery; scp.ko only has to exist so the touch
# drivers' SCP symbols resolve, its own init is patched to do nothing.
export LD_LIBRARY_PATH=/skyward/touchfeature/lib64:/system/lib64:/vendor/lib64:/odm/lib64
# The motor's driver is loaded here, before the UI opens the force-feedback
# device it plays through; a probe that takes too long is given up on so the
# recovery still starts.
timeout 5 insmod /skyward/touch/scp.ko
timeout 5 insmod /skyward/touch/xiaomi_touch_rodin.ko
timeout 5 insmod /skyward/touch/goodix_core_rodin.ko
timeout 5 insmod /skyward/touch/si_haptic.ko
(
    exec /system/bin/vendor.xiaomi.hw.touchfeature-service-recovery
) > /tmp/touchfeature.log 2>&1 &
exit 0
