#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}" 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR="."
CONF="$MODDIR/config/zapret2.conf"
. "$MODDIR/scripts/common.sh"

mkdir -p "$RUN_DIR"
rm -f "$MH_PID" "$Z2_PID" "$WD_PID" "$TEST_PID" "$RUN_DIR/update.pid" "$RUN_DIR/mcp.pid"
rm -f "$RUN_DIR"/*.tmp.* "$RUN_DIR"/nodes.bak.* "$RUN_DIR"/custom_dry.* "$RUN_DIR"/wbody.* "$RUN_DIR"/chk_*.* "$RUN_DIR"/wget.tmp.*
rm -f "$MODDIR/config"/zapret2.conf.tmp.*
rm -rf "$RUN_DIR/action.lock"

while [ "$(getprop sys.boot_completed)" != "1" ]; do
    sleep 2
done
sleep 3

_nw=0
while [ "$_nw" -lt 20 ]; do
    ip route show table all 2>/dev/null | awk '/^default / && $0 !~ /dev (MetaTun|tun|dummy)/ {f=1; exit} END{exit !f}' && break
    _nw=$((_nw + 1))
    sleep 1
done

BOOT_MODE=none
[ -f "$CONF" ] && . "$CONF"
case "$BOOT_MODE" in
    auto)
        if ! /system/bin/sh "$MODDIR/action.sh" start >"$RUN_DIR/service.log" 2>&1; then
            sleep 5
            /system/bin/sh "$MODDIR/action.sh" start >>"$RUN_DIR/service.log" 2>&1 || true
        fi
        ;;
    *)
        if ! pidof mihomo >/dev/null 2>&1 && ! pidof nfqws2 >/dev/null 2>&1; then
            /system/bin/sh "$MODDIR/action.sh" stop >/dev/null 2>&1 || true
        fi
        ;;
esac
if [ "${MCP_ENABLED:-0}" = "1" ]; then
    /system/bin/sh "$MODDIR/action.sh" mcp-enabled 1 >>"$RUN_DIR/service.log" 2>&1 || true
fi
