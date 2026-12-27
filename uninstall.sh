#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}" 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR="."
sh "$MODDIR/action.sh" test-stop >/dev/null 2>&1 || true
sh "$MODDIR/action.sh" stop >/dev/null 2>&1 || true
for p in $(pidof mihomo nfqws2 netbypass-mcp 2>/dev/null); do kill -9 "$p" 2>/dev/null; done
[ -f /data/adb/netbypass_ksu/watchdog.pid ] && kill -9 "$(cat /data/adb/netbypass_ksu/watchdog.pid 2>/dev/null)" 2>/dev/null
rm -rf /data/adb/netbypass_ksu
