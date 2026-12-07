#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}" 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR="."
sh "$MODDIR/action.sh" test-stop >/dev/null 2>&1 || true
sh "$MODDIR/action.sh" stop >/dev/null 2>&1 || true
for p in $(pidof mihomo nfqws2 vkturn hev-socks5-tunnel 2>/dev/null); do kill -9 "$p" 2>/dev/null; done
for _sf in /data/adb/netbypass_ksu/watchdog.pid /data/adb/netbypass_ksu/netwatch.pid; do
    [ -f "$_sf" ] && kill -9 "$(cat "$_sf" 2>/dev/null)" 2>/dev/null
done
rm -rf /data/adb/netbypass_ksu
