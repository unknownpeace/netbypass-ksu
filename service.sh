#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}" 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR="."
CONF="$MODDIR/config/zapret2.conf"
RUN_DIR="/data/adb/netbypass_ksu"
mkdir -p "$RUN_DIR"

while [ "$(getprop sys.boot_completed)" != "1" ]; do
    sleep 2
done
sleep 5

BOOT_MODE=none
[ -f "$CONF" ] && . "$CONF"
case "$BOOT_MODE" in
    mihomo|zapret2|hybrid)
        sh "$MODDIR/action.sh" "$BOOT_MODE" >"$RUN_DIR/service.log" 2>&1
        ;;
    *)
        if ! pidof mihomo >/dev/null 2>&1 && ! pidof nfqws2 >/dev/null 2>&1; then
            grep -v '^ENGINE_MODE=' "$CONF" 2>/dev/null > "$CONF.tmp.$$" || : > "$CONF.tmp.$$"
            printf 'ENGINE_MODE=none\n' >> "$CONF.tmp.$$"
            mv -f "$CONF.tmp.$$" "$CONF"
        fi
        ;;
esac
