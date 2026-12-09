#!/system/bin/sh
# Load the WiFi stack in the order the stock system loads it, then the
# patched wlan driver whose probe path powers Connsys and creates wlan0.
# The driver's first probe can spend a minute retrying its firmware
# download, so the loading runs on its own and the screen comes up first.

kr=$(uname -r)
case "$kr" in
    *6.6.164*) FORCE=yes ;;
    *) FORCE=no ;;
esac

# Search a handful of places the vendor WiFi stack may live on this recovery.
MODULE_PATHS="/vendor/lib/modules /vendor_dlkm/lib/modules /system_dlkm/lib/modules /odm/lib/modules /lib/modules"

find_module() {
    name="$1"
    for dir in $MODULE_PATHS; do
        [ -d "$dir" ] || continue
        for f in "$dir/${name}.ko" "$dir/${name}".ko; do
            [ -f "$f" ] && { echo "$f"; return 0; }
        done
    done
    return 1
}

load_module() {
    file="$1"
    name="${file##*/}"
    name="${name%.ko}"
    if grep -q "^${name} " /proc/modules 2>/dev/null; then
        echo "$name already loaded"
        return 0
    fi
    echo "loading $name from $file"
    if insmod "$file" 2>/tmp/wifi-load-"$name".log; then
        echo "$name loaded"
        return 0
    fi
    if [ "$FORCE" = "yes" ]; then
        echo "force-loading $name"
        if insmod -f "$file" 2>/tmp/wifi-load-"$name".force.log; then
            echo "$name force-loaded"
            return 0
        fi
    fi
    echo "failed to load $name" >&2
    cat /tmp/wifi-load-"$name".log 2>/dev/null >&2 || true
    return 1
}

load_named() {
    name="$1"
    file=$(find_module "$name") && load_module "$file"
}

(
    sleep 8
    load_named rfkill
    load_named cfg80211
    load_named mtk-swpm
    load_named conninfra
    load_named connscp
    load_named connfem
    load_named wmt_chrdev_wifi_connac2
    load_named mddp
    load_module /skyward/wifi/wlan_drv_gen4m_6899.ko
) > /tmp/wifi-load.log 2>&1 &
exit 0
