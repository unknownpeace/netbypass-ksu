#!/system/bin/sh
MODDIR="${0%/*}/.."
CONF="$MODDIR/config/zapret2.conf"
ACT="$MODDIR/action.sh"
RUN_DIR="/data/adb/netbypass_ksu"
NW_PID="$RUN_DIR/netwatch.pid"
TEST_PID="$RUN_DIR/test.pid"
Z2_PID="$RUN_DIR/nfqws2.pid"

echo "$$" > "$NW_PID"
trap 'rm -f "$NW_PID"' EXIT INT TERM

is_wifi() {
    [ "$(cat /sys/class/net/wlan0/operstate 2>/dev/null)" = "up" ] && [ "$(cat /sys/class/net/wlan0/carrier 2>/dev/null)" = "1" ]
}

LAST_NET=""
if is_wifi; then LAST_NET="wifi"; else LAST_NET="mobile"; fi

while true; do
    sleep 10
    [ -f "$Z2_PID" ] && kill -0 "$(cat "$Z2_PID" 2>/dev/null)" 2>/dev/null || break
    [ -f "$TEST_PID" ] && kill -0 "$(cat "$TEST_PID" 2>/dev/null)" 2>/dev/null && continue

    AUTO_NET=1
    [ -f "$CONF" ] && . "$CONF"
    [ "$AUTO_NET" = 1 ] || continue

    CUR_NET="mobile"
    is_wifi && CUR_NET="wifi"

    if [ "$CUR_NET" != "$LAST_NET" ]; then
        LAST_NET="$CUR_NET"
        sh "$ACT" zapret2 --from-netwatch >> "$RUN_DIR/zapret2.log" 2>&1
    fi
done
