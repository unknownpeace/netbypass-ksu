#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}" 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR="."
CONF="$MODDIR/config/zapret2.conf"
. "$MODDIR/scripts/common.sh"
mkdir -p "$RUN_DIR"
rm -f "$MH_PID" "$Z2_PID" "$WD_PID" "$NW_PID" "$TEST_PID"
rm -rf "$RUN_DIR/action.lock"

while [ "$(getprop sys.boot_completed)" != "1" ]; do
    sleep 2
done
sleep 5

BOOT_MODE=none
[ -f "$CONF" ] && . "$CONF"
case "$BOOT_MODE" in
    mihomo|zapret2|hybrid|vkturn)
        sh "$MODDIR/action.sh" "$BOOT_MODE" >"$RUN_DIR/service.log" 2>&1
        ;;
    *)
        if ! pidof mihomo >/dev/null 2>&1 && ! pidof nfqws2 >/dev/null 2>&1; then
            sh "$MODDIR/action.sh" stop >/dev/null 2>&1 || true
        fi
        ;;
esac
