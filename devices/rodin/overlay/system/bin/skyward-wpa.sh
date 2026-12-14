#!/system/bin/sh
# The vendor supplicant registers an AIDL service as it starts, and a
# recovery has no service directory of its own to take it. The shim lets
# that registration report success, so the supplicant comes up and the
# recovery drives it over the UNIX control socket it is given instead.
LD_PRELOAD=/skyward/wifi/liblogshim.so exec /vendor/bin/hw/wpa_supplicant "$@"
