#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}/.." 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR=".."
CONF="$MODDIR/config/zapret2.conf"
ACT="$MODDIR/action.sh"
RUN_DIR="/data/adb/netbypass_ksu"
WD_PID="$RUN_DIR/watchdog.pid"
TEST_PID="$RUN_DIR/test.pid"
MH_PID="$RUN_DIR/mihomo.pid"
Z2_PID="$RUN_DIR/nfqws2.pid"
LOG="$RUN_DIR/watchdog.log"

echo "$$" > "$WD_PID"
trap '[ "$(cat "$WD_PID" 2>/dev/null)" = "$$" ] && rm -f "$WD_PID"' EXIT INT TERM

alive_pid() {
    [ -f "$1" ] && kill -0 "$(cat "$1" 2>/dev/null)" 2>/dev/null
}

while true; do
    sleep 5
    [ -f "$WD_PID" ] || exit 0
    [ "$(cat "$WD_PID" 2>/dev/null)" = "$$" ] || exit 0
    alive_pid "$TEST_PID" && continue

    WATCHDOG=1
    ENGINE_MODE=none
    Z2_DOH=1
    [ -f "$CONF" ] && . "$CONF"
    [ "$WATCHDOG" = 1 ] || exit 0
    [ "$ENGINE_MODE" = "none" ] && continue

    if [ -f "$LOG" ] && [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -gt 204800 ]; then
        tail -n 100 "$LOG" > "$LOG.tmp" 2>/dev/null && mv -f "$LOG.tmp" "$LOG"
    fi

    case "$ENGINE_MODE" in
        mihomo)
            if ! alive_pid "$MH_PID" && ! pidof mihomo >/dev/null 2>&1; then
                echo "$(date): [WD] mihomo down, restarting..." >> "$LOG"
                sh "$ACT" mihomo --from-wd >> "$LOG" 2>&1
            else
                for _ti in /sys/class/net/ap* /sys/class/net/swlan* /sys/class/net/softap* /sys/class/net/rndis* /sys/class/net/ncm* /sys/class/net/usb* /sys/class/net/wlan1 /sys/class/net/wlan2 /sys/class/net/bt-pan; do
                    [ -d "$_ti" ] || continue
                    if ! iptables -w 2 -S FORWARD 2>/dev/null | sed -n '2p' | grep -q 'MH_TETHER' || ! ip rule show 2>/dev/null | grep "5100:" | grep -vq "\[detached\]"; then
                        sh "$MODDIR/scripts/firewall.sh" tether-start >/dev/null 2>&1
                    fi
                    break
                done
            fi
            ;;
        zapret2)
            NEED_RESTART=0
            if ! alive_pid "$Z2_PID" && ! pidof nfqws2 >/dev/null 2>&1; then
                NEED_RESTART=1
            fi
            if [ "$Z2_DOH" = 1 ] && ! alive_pid "$MH_PID" && ! pidof mihomo >/dev/null 2>&1; then
                NEED_RESTART=1
            fi
            if [ "$NEED_RESTART" = 1 ]; then
                echo "$(date): [WD] zapret2/dns down, restarting..." >> "$LOG"
                sh "$ACT" zapret2 --from-wd >> "$LOG" 2>&1
            elif [ "$Z2_DOH" = 1 ]; then
                for _ti in /sys/class/net/ap* /sys/class/net/swlan* /sys/class/net/softap* /sys/class/net/rndis* /sys/class/net/ncm* /sys/class/net/usb* /sys/class/net/wlan1 /sys/class/net/wlan2 /sys/class/net/bt-pan; do
                    [ -d "$_ti" ] || continue
                    if ! iptables -w 2 -t nat -S PREROUTING 2>/dev/null | sed -n '2p' | grep -q 'Z2_DNS_PRE'; then
                        sh "$MODDIR/scripts/firewall.sh" dns-start >/dev/null 2>&1
                    fi
                    break
                done
            fi
            ;;
        hybrid)
            if { ! alive_pid "$MH_PID" && ! pidof mihomo >/dev/null 2>&1; } || { ! alive_pid "$Z2_PID" && ! pidof nfqws2 >/dev/null 2>&1; }; then
                echo "$(date): [WD] hybrid engine down, restarting..." >> "$LOG"
                sh "$ACT" hybrid --from-wd >> "$LOG" 2>&1
            else
                for _ti in /sys/class/net/ap* /sys/class/net/swlan* /sys/class/net/softap* /sys/class/net/rndis* /sys/class/net/ncm* /sys/class/net/usb* /sys/class/net/wlan1 /sys/class/net/wlan2 /sys/class/net/bt-pan; do
                    [ -d "$_ti" ] || continue
                    if ! iptables -w 2 -S FORWARD 2>/dev/null | sed -n '2p' | grep -q 'MH_TETHER' || ! ip rule show 2>/dev/null | grep "5100:" | grep -vq "\[detached\]"; then
                        sh "$MODDIR/scripts/firewall.sh" tether-start >/dev/null 2>&1
                    fi
                    break
                done
            fi
            ;;
    esac
done
