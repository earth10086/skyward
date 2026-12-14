#!/system/bin/sh
# The last one-shot service before Skyward starts the key HALs. devtmpfs and
# ueventd can still be settling when skyward-ese-load.sh returns, so repeat
# the installed system's "on fs" ownership on the two eSE nodes once more.
# init.project.rc: chmod 0660 /dev/nq-nci; chown nfc nfc /dev/nq-nci
#                  chmod 0660 /dev/p73;    chown nfc nfc /dev/p73
for node in /dev/p73 /dev/nq-nci; do
    [ -e "$node" ] || continue
    chmod 0660 "$node" 2>/dev/null || true
    chown nfc:nfc "$node" 2>/dev/null || chown system:system "$node" 2>/dev/null || true
done
