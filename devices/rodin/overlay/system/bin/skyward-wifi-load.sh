#!/system/bin/sh
# Load the WiFi stack in the order the stock system loads it, then the
# patched wlan driver whose probe path powers Connsys and creates wlan0.
# conninfra's pre-calibration step waits a hard-coded 60001 ms for the BT/WF
# callbacks a recovery never registers: the wlan driver cannot register its
# own WF callback until its own conninfra_pwr_on() returns, so the wait can
# never end early. /skyward/modules/conninfra.ko is the stock module with
# only that timeout immediate changed to 3000 ms; its ELF sections, vermagic
# and __versions are byte-for-byte the phone's own. The loop is the hard
# dependency list "modprobe -D -d /vendor/lib/modules conninfra" prints, minus
# conninfra itself, so insmod sees the same symbols the stock modprobe did.
# Falling back to the stock module keeps WLAN working should it ever fail.
(
    insmod /system_dlkm/lib/modules/rfkill.ko
    insmod /vendor/lib/modules/cfg80211.ko
    modprobe -d /vendor/lib/modules mtk-swpm 2>/dev/null
    for m in mtk_dynamic_loading_throttling mtk_mdpm mtk_pbm \
             mtk_low_battery_throttling rps_perf ccmni ccci_util_lib \
             ccci_auxadc ccci_md_all connadp; do
        modprobe -d /vendor/lib/modules "$m" 2>/dev/null
    done
    insmod /skyward/modules/conninfra.ko 2>/dev/null || modprobe -d /vendor/lib/modules conninfra 2>/dev/null
    insmod /vendor/lib/modules/connscp.ko
    insmod /vendor/lib/modules/connfem.ko
    insmod /vendor/lib/modules/wmt_chrdev_wifi_connac2.ko
    insmod /vendor/lib/modules/mddp.ko
    insmod /skyward/wifi/wlan_drv_gen4m_6899.ko
) > /dev/null 2>&1 &
exit 0
