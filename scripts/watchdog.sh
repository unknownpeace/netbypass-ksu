#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}/.." 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR=".."
CONF="$MODDIR/config/zapret2.conf"
ACT="$MODDIR/action.sh"
. "$MODDIR/scripts/common.sh"
LOG="$RUN_DIR/watchdog.log"

echo "$$" > "$WD_PID"
_SLP=""
trap '[ -n "$_SLP" ] && kill "$_SLP" 2>/dev/null || true; IFS= read -r _wp < "$WD_PID" 2>/dev/null; [ "$_wp" = "$$" ] && rm -f "$WD_PID"; exit 0' EXIT INT TERM

has_tether_iface() {
    for _ti in /sys/class/net/ap* /sys/class/net/swlan* /sys/class/net/softap* /sys/class/net/rndis* /sys/class/net/ncm* /sys/class/net/usb* /sys/class/net/wlan1 /sys/class/net/wlan2 /sys/class/net/bt-pan; do
        [ -d "$_ti" ] && return 0
    done
    return 1
}

wifi_active && LAST="wifi" || LAST="mobile"
_ROT_CNT=0

while true; do
    sleep 30 &
    _SLP=$!
    wait "$_SLP" 2>/dev/null || true
    _SLP=""
    [ -f "$WD_PID" ] || exit 0
    IFS= read -r _wp < "$WD_PID" 2>/dev/null || exit 0
    [ "$_wp" = "$$" ] || exit 0
    alive_pid "$TEST_PID" && continue

    WATCHDOG=1
    AUTO_NET=1
    ENGINE_MODE=none
    LOG_ENABLED=1
    Z2_ENABLED=1
    VK_ENABLED=0
    [ -f "$CONF" ] && . "$CONF"
    [ -f "$RUN_DIR/vkturn.conf" ] && . "$RUN_DIR/vkturn.conf"
    [ "$WATCHDOG" != 1 ] && [ "$AUTO_NET" != 1 ] && exit 0
    [ "$ENGINE_MODE" = "none" ] && continue

    _ROT_CNT=$((_ROT_CNT + 1))
    if [ "$_ROT_CNT" -ge 10 ]; then
        _ROT_CNT=0
        rotate_log "$LOG" 204800
        rotate_log "$MH_LOG" 262144
        rotate_log "$Z2_LOG" 262144
    fi

    if [ "$AUTO_NET" = 1 ] && [ "$Z2_ENABLED" = 1 ]; then
        wifi_active && CUR="wifi" || CUR="mobile"
        if [ "$CUR" != "$LAST" ]; then
            LAST="$CUR"
            OUT="/dev/null"
            if [ "$LOG_ENABLED" = 1 ]; then
                rotate_log "$Z2_LOG" 262144
                OUT="$Z2_LOG"
            fi
            sh "$ACT" reload-z2 --from-wd >> "$OUT" 2>&1
        fi
    fi

    if [ "$WATCHDOG" = 1 ]; then
        if { ! alive_pid "$MH_PID" mihomo && ! pidof mihomo >/dev/null 2>&1; } || [ ! -d /sys/class/net/MetaTun ] || { [ "$VK_ENABLED" = 1 ] && ! alive_pid "${VK_PID:-$RUN_DIR/vkturn.pid}" vkturn && ! pidof vkturn >/dev/null 2>&1; }; then
            echo "$(date): [WD] mihomo/MetaTun/vkturn down, restarting..." >> "$LOG"
            sh "$ACT" start --from-wd >> "$LOG" 2>&1
        elif [ "$Z2_ENABLED" = 1 ] && ! alive_pid "$Z2_PID" nfqws2 && ! pidof nfqws2 >/dev/null 2>&1; then
            echo "$(date): [WD] nfqws2 down, reloading..." >> "$LOG"
            sh "$ACT" reload-z2 --from-wd >> "$LOG" 2>&1
        else
            if [ "$Z2_ENABLED" = 1 ] && ip route show table all 2>/dev/null | awk '/^default / && $0 !~ /dev (MetaTun|tun|dummy)/ {f=1; exit} END{exit !f}'; then
                ip rule show 2>/dev/null | grep "5000:" | grep -vq "\[detached\]" || sh "$MODDIR/scripts/firewall.sh" fwmark-sync >/dev/null 2>&1 || true
            fi
            has_tether_iface && sh "$MODDIR/scripts/firewall.sh" tether-ensure >/dev/null 2>&1 || true
        fi
    fi
done
