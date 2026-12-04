#!/system/bin/sh
MODDIR="${0%/*}"
CONF="$MODDIR/config/zapret2.conf"

while [ "$(getprop sys.boot_completed)" != "1" ]; do
    sleep 2
done
sleep 5

BOOT_MODE=none
[ -f "$CONF" ] && . "$CONF"

case "$BOOT_MODE" in
    mihomo)  sh "$MODDIR/action.sh" mihomo >/dev/null 2>&1 ;;
    zapret2) sh "$MODDIR/action.sh" zapret2 >/dev/null 2>&1 ;;
esac
