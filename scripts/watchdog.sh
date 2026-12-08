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

wifi_active && LAST="wifi" || LAST="mobile"
_ROT_CNT=0

while true; do
    sleep 60 &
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
    [ -f "$CONF" ] && . "$CONF"
    [ "$WATCHDOG" != 1 ] && [ "$AUTO_NET" != 1 ] && exit 0
    [ "$ENGINE_MODE" = "none" ] && continue

    _ROT_CNT=$((_ROT_CNT + 1))
    if [ "$_ROT_CNT" -ge 10 ]; then
        _ROT_CNT=0
        rotate_log "$LOG" 204800
        rotate_log "$MH_LOG" 262144
        rotate_log "$Z2_LOG" 262144
    fi

    if [ "$AUTO_NET" = 1 ]; then
        wifi_active && CUR="wifi" || CUR="mobile"
        if [ "$CUR" != "$LAST" ]; then
            LAST="$CUR"
            OUT="/dev/null"
            if [ "$LOG_ENABLED" = 1 ]; then
                rotate_log "$Z2_LOG" 262144
                OUT="$Z2_LOG"
            fi
            /system/bin/sh "$ACT" reload-z2 --from-wd >> "$OUT" 2>&1
        fi
    fi

    if [ "$WATCHDOG" = 1 ]; then
        if { ! alive_pid "$MH_PID" mihomo && ! pidof mihomo >/dev/null 2>&1; } || [ ! -d /sys/class/net/MetaTun ]; then
            echo "$(date '+%Y-%m-%d %H:%M:%S'): [WD] mihomo/MetaTun down, restarting..." >> "$LOG"
            /system/bin/sh "$ACT" start --from-wd >> "$LOG" 2>&1
        elif ! alive_pid "$Z2_PID" nfqws2 && ! pidof nfqws2 >/dev/null 2>&1; then
            echo "$(date '+%Y-%m-%d %H:%M:%S'): [WD] nfqws2 down, reloading..." >> "$LOG"
            /system/bin/sh "$ACT" reload-z2 --from-wd >> "$LOG" 2>&1
        else
            if ! ip rule show 2>/dev/null | grep "5000:" | grep -vq "\[detached\]"; then
                if ip route show table all 2>/dev/null | awk '/^default / && $0 !~ /dev (MetaTun|tun|dummy)/ {f=1; exit} END{exit !f}'; then
                    /system/bin/sh "$MODDIR/scripts/firewall.sh" fwmark-sync >/dev/null 2>&1 || true
                fi
            fi
            has_tether_iface && /system/bin/sh "$MODDIR/scripts/firewall.sh" tether-ensure >/dev/null 2>&1 || true
        fi
    fi
done
