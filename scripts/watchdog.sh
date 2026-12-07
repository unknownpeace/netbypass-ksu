#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}/.." 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR=".."
CONF="$MODDIR/config/zapret2.conf"
ACT="$MODDIR/action.sh"
. "$MODDIR/scripts/common.sh"
LOG="$RUN_DIR/watchdog.log"

echo "$$" > "$WD_PID"
trap 'IFS= read -r _wp < "$WD_PID" 2>/dev/null; [ "$_wp" = "$$" ] && rm -f "$WD_PID"; exit 0' EXIT INT TERM

has_tether_iface() {
    for _ti in /sys/class/net/ap* /sys/class/net/swlan* /sys/class/net/softap* /sys/class/net/rndis* /sys/class/net/ncm* /sys/class/net/usb* /sys/class/net/wlan1 /sys/class/net/wlan2 /sys/class/net/bt-pan; do
        [ -d "$_ti" ] && return 0
    done
    return 1
}

ensure_tether_fw() {
    has_tether_iface || return 0
    if [ "$1" = "dns" ]; then
        iptables -w 2 -t nat -C PREROUTING -j Z2_DNS_PRE >/dev/null 2>&1 || sh "$MODDIR/scripts/firewall.sh" dns-start >/dev/null 2>&1
    elif [ "$1" = "vk" ]; then
        if ! iptables -w 2 -C FORWARD -j MH_TETHER >/dev/null 2>&1 || ! ip rule show 2>/dev/null | grep "5100:" | grep -vq "\[detached\]"; then
            sh "$MODDIR/scripts/firewall.sh" tether-start-vk >/dev/null 2>&1
        fi
    else
        if ! iptables -w 2 -C FORWARD -j MH_TETHER >/dev/null 2>&1 || ! ip rule show 2>/dev/null | grep "5100:" | grep -vq "\[detached\]"; then
            sh "$MODDIR/scripts/firewall.sh" tether-start >/dev/null 2>&1
        fi
    fi
}

while true; do
    sleep 15
    [ -f "$WD_PID" ] || exit 0
    IFS= read -r _wp < "$WD_PID" 2>/dev/null || exit 0
    [ "$_wp" = "$$" ] || exit 0
    alive_pid "$TEST_PID" && continue

    WATCHDOG=1
    ENGINE_MODE=none
    Z2_DOH=1
    [ -f "$CONF" ] && . "$CONF"
    [ "$WATCHDOG" = 1 ] || exit 0
    [ "$ENGINE_MODE" = "none" ] && continue

    rotate_log "$LOG" 204800
    rotate_log "$MH_LOG" 262144
    rotate_log "$Z2_LOG" 262144

    case "$ENGINE_MODE" in
        mihomo)
            if ! alive_pid "$MH_PID" mihomo && ! pidof mihomo >/dev/null 2>&1; then
                echo "$(date): [WD] mihomo down, restarting..." >> "$LOG"
                sh "$ACT" mihomo --from-wd >> "$LOG" 2>&1
            else
                ensure_tether_fw tether
            fi
            ;;
        zapret2)
            NEED_RESTART=0
            if ! alive_pid "$Z2_PID" nfqws2 && ! pidof nfqws2 >/dev/null 2>&1; then
                NEED_RESTART=1
            fi
            if [ "$Z2_DOH" = 1 ] && ! alive_pid "$MH_PID" mihomo && ! pidof mihomo >/dev/null 2>&1; then
                NEED_RESTART=1
            fi
            if [ "$NEED_RESTART" = 1 ]; then
                echo "$(date): [WD] zapret2/dns down, restarting..." >> "$LOG"
                sh "$ACT" zapret2 --from-wd >> "$LOG" 2>&1
            elif [ "$Z2_DOH" = 1 ]; then
                ensure_tether_fw dns
            fi
            ;;
        hybrid)
            if { ! alive_pid "$MH_PID" mihomo && ! pidof mihomo >/dev/null 2>&1; } || { ! alive_pid "$Z2_PID" nfqws2 && ! pidof nfqws2 >/dev/null 2>&1; }; then
                echo "$(date): [WD] hybrid engine down, restarting..." >> "$LOG"
                sh "$ACT" hybrid --from-wd >> "$LOG" 2>&1
            else
                ensure_tether_fw tether
            fi
            ;;
        vkturn)
            if ! pidof vkturn >/dev/null 2>&1 || ! pidof hev-socks5-tunnel >/dev/null 2>&1; then
                echo "$(date): [WD] vkturn/tun down, restarting..." >> "$LOG"
                sh "$ACT" vkturn --from-wd >> "$LOG" 2>&1
            else
                ensure_tether_fw vk
            fi
            ;;
    esac
done
