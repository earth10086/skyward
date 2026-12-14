#!/system/bin/sh
# Load the WiFi stack in the order the stock system loads it, then the
# patched wlan driver whose probe path powers Connsys and creates wlan0.
# conninfra's pre-calibration step waits a hard-coded 60 seconds for the
# BT/WF callbacks a recovery never registers; starting the modules as soon
# as the phone's one-shot services run lets that wait overlap the key HALs
# and the UI. A delay here only delays wlan0 by the same amount.
(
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
