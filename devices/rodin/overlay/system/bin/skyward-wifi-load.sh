#!/system/bin/sh
# Load the WiFi stack in the order the stock system loads it, then the
# patched wlan driver whose probe path powers Connsys and creates wlan0.
# The driver's first probe can spend a minute retrying its firmware
# download, so the loading runs on its own and the screen comes up first.
(
    sleep 8
    [ -f /system_dlkm/lib/modules/rfkill.ko ] && insmod /system_dlkm/lib/modules/rfkill.ko
    [ -f /vendor/lib/modules/cfg80211.ko ] && insmod /vendor/lib/modules/cfg80211.ko
    [ -f /vendor/lib/modules/mac80211.ko ] && insmod /vendor/lib/modules/mac80211.ko
    [ -f /vendor/lib/modules/mtk-swpm.ko ] && modprobe -d /vendor/lib/modules mtk-swpm 2>/dev/null
    [ -f /vendor/lib/modules/conninfra.ko ] && modprobe -d /vendor/lib/modules conninfra 2>/dev/null
    [ -f /vendor/lib/modules/connscp.ko ] && insmod /vendor/lib/modules/connscp.ko
    [ -f /vendor/lib/modules/connfem.ko ] && insmod /vendor/lib/modules/connfem.ko
    [ -f /vendor/lib/modules/wmt_chrdev_wifi_connac2.ko ] && insmod /vendor/lib/modules/wmt_chrdev_wifi_connac2.ko
    [ -f /vendor/lib/modules/mddp.ko ] && insmod /vendor/lib/modules/mddp.ko
    [ -f /skyward/wifi/wlan_drv_gen4m_6899.ko ] && insmod /skyward/wifi/wlan_drv_gen4m_6899.ko
) > /dev/null 2>&1 &
exit 0
