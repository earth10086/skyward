#!/system/bin/sh
# Load the WiFi stack in the order the stock system loads it, then the
# patched wlan driver whose probe path powers Connsys and creates wlan0.
# The driver's first probe can spend a minute retrying its firmware
# download, so the loading runs on its own and the screen comes up first.
(
    sleep 8
    insmod /system_dlkm/lib/modules/rfkill.ko
    insmod /vendor/lib/modules/cfg80211.ko
    modprobe -d /vendor/lib/modules mtk-swpm 2>/dev/null
    modprobe -d /vendor/lib/modules conninfra 2>/dev/null
    insmod /vendor/lib/modules/connscp.ko
    insmod /vendor/lib/modules/connfem.ko
    insmod /vendor/lib/modules/wmt_chrdev_wifi_connac2.ko
    insmod /vendor/lib/modules/mddp.ko
    insmod /skyward/wifi/wlan_drv_gen4m_6899.ko
) > /dev/null 2>&1 &
exit 0
