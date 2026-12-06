#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}/.." 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR=".."
CONF="$MODDIR/config/zapret2.conf"
ACT="$MODDIR/action.sh"
RUN_DIR="/data/adb/netbypass_ksu"
NW_PID="$RUN_DIR/netwatch.pid"
TEST_PID="$RUN_DIR/test.pid"

echo "$$" > "$NW_PID"
trap '[ "$(cat "$NW_PID" 2>/dev/null)" = "$$" ] && rm -f "$NW_PID"' EXIT INT TERM

is_wifi() {
    [ "$(cat /sys/class/net/wlan0/operstate 2>/dev/null)" = "up" ] && [ "$(cat /sys/class/net/wlan0/carrier 2>/dev/null)" = "1" ] && return 0
    ip route get 1.1.1.1 2>/dev/null | grep -q 'dev wlan0' && return 0
    return 1
}

LAST=""
is_wifi && LAST="wifi" || LAST="mobile"

while true; do
    sleep 6
    [ -f "$NW_PID" ] || exit 0
    [ "$(cat "$NW_PID" 2>/dev/null)" = "$$" ] || exit 0
    [ -f "$TEST_PID" ] && kill -0 "$(cat "$TEST_PID" 2>/dev/null)" 2>/dev/null && continue

    ENGINE_MODE=none
    AUTO_NET=1
    LOG_ENABLED=1
    [ -f "$CONF" ] && . "$CONF"
    [ "$AUTO_NET" = 1 ] || exit 0

    is_wifi && CUR="wifi" || CUR="mobile"
    if [ "$CUR" != "$LAST" ]; then
        LAST="$CUR"
        OUT="/dev/null"
        [ "$LOG_ENABLED" = 1 ] && OUT="$RUN_DIR/zapret2.log"
        case "$ENGINE_MODE" in
            hybrid)
                sh "$ACT" hybrid --from-netwatch >> "$OUT" 2>&1
                ;;
            zapret2)
                sh "$ACT" zapret2 --from-netwatch >> "$OUT" 2>&1
                ;;
        esac
    fi
done
