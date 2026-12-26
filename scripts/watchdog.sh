#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}/.." 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR=".."
CONF="$MODDIR/config/zapret2.conf"
ACT="$MODDIR/action.sh"
. "$MODDIR/scripts/common.sh"
LOG="$RUN_DIR/watchdog.log"
FIFO="$RUN_DIR/wd.fifo"

echo "$$" > "$WD_PID"
_SLP=""
_MON_PID=""

cleanup_wd() {
    [ -n "$_SLP" ] && kill "$_SLP" 2>/dev/null || true
    [ -n "$_MON_PID" ] && kill "$_MON_PID" 2>/dev/null || true
    exec 3<&- 2>/dev/null || true
    rm -f "$FIFO" 2>/dev/null || true
    IFS= read -r _wp < "$WD_PID" 2>/dev/null || _wp=""
    [ "$_wp" = "$$" ] && rm -f "$WD_PID"
    exit 0
}
trap 'cleanup_wd' EXIT INT TERM

_BB=$(find_busybox || true)
HAS_MON=0
if command -v ip >/dev/null 2>&1; then
    rm -f "$FIFO"
    if mkfifo "$FIFO" 2>/dev/null || { [ -n "$_BB" ] && "$_BB" mkfifo "$FIFO" 2>/dev/null; }; then
        ip monitor link rule > "$FIFO" 2>/dev/null &
        _MON_PID=$!
        sleep 0.2 2>/dev/null || sleep 1
        if kill -0 "$_MON_PID" 2>/dev/null; then
            exec 3<>"$FIFO"
            HAS_MON=1
        else
            rm -f "$FIFO"
            _MON_PID=""
        fi
    fi
fi

wifi_active && LAST="wifi" || LAST="mobile"
_wd_ts() {
    if [ -n "${SECONDS:-}" ]; then
        echo "$SECONDS"
    else
        date +%s 2>/dev/null || echo 0
    fi
}
_LAST_EV_TS=0
_LAST_ROT_TS=$(_wd_ts)

while true; do
    _EV=""
    _GOT_EV=0
    if [ "$HAS_MON" = 1 ]; then
        if IFS= read -r -t 300 _EV <&3; then
            _GOT_EV=1
            # Coalesce burst of netlink events during interface switch
            _NOW=$(_wd_ts)
            if [ $((_NOW - _LAST_EV_TS)) -lt 2 ]; then
                continue
            fi
            sleep 2 &
            _SLP=$!
            wait "$_SLP" 2>/dev/null || true
            _SLP=""
            while IFS= read -r -t 0.05 _EV <&3 2>/dev/null; do :; done
            _LAST_EV_TS=$(_wd_ts)
        fi
        if [ -n "$_MON_PID" ] && ! kill -0 "$_MON_PID" 2>/dev/null; then
            ip monitor link rule > "$FIFO" 2>/dev/null &
            _MON_PID=$!
            escape_cgroup "$_MON_PID"
        fi
    else
        sleep 120 &
        _SLP=$!
        wait "$_SLP" 2>/dev/null || true
        _SLP=""
    fi

    [ -f "$WD_PID" ] || exit 0
    IFS= read -r _wp < "$WD_PID" 2>/dev/null || exit 0
    [ "$_wp" = "$$" ] || exit 0
    _in_bypass_test=0
    if alive_pid "$TEST_PID"; then
        if alive_pid "$TEST_BYPASS"; then
            _in_bypass_test=1
        else
            continue
        fi
    fi

    WATCHDOG=1
    AUTO_NET=1
    ENGINE_MODE=none
    Z2_ENABLED=1
    LOG_ENABLED=1
    [ -f "$CONF" ] && . "$CONF"
    [ "$WATCHDOG" != 1 ] && [ "$AUTO_NET" != 1 ] && exit 0
    [ "$ENGINE_MODE" = "none" ] && continue

    _NOW=$(_wd_ts)
    if [ $((_NOW - _LAST_ROT_TS)) -ge 600 ]; then
        _LAST_ROT_TS="$_NOW"
        rotate_log "$LOG" 204800
        rotate_log "$MH_LOG" 262144
        rotate_log "$Z2_LOG" 262144
    fi

    if [ "$_in_bypass_test" = 0 ] && [ "$AUTO_NET" = 1 ] && [ "$Z2_ENABLED" = 1 ]; then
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
        if [ "$_in_bypass_test" = 0 ] && { { ! alive_pid "$MH_PID" mihomo && ! pidof mihomo >/dev/null 2>&1; } || [ ! -d /sys/class/net/MetaTun ]; }; then
            echo "$(date '+%Y-%m-%d %H:%M:%S'): [WD] mihomo/MetaTun down, restarting..." >> "$LOG"
            /system/bin/sh "$ACT" start --from-wd >> "$LOG" 2>&1
        elif [ "$_in_bypass_test" = 0 ] && [ "$Z2_ENABLED" = 1 ] && ! alive_pid "$Z2_PID" nfqws2 && ! pidof nfqws2 >/dev/null 2>&1; then
            echo "$(date '+%Y-%m-%d %H:%M:%S'): [WD] nfqws2 down, reloading..." >> "$LOG"
            /system/bin/sh "$ACT" reload-z2 --from-wd >> "$LOG" 2>&1
        else
            _rules_now=$(ip rule show 2>/dev/null)
            _rules6_now=$(ip -6 rule show 2>/dev/null)
            _need_sync=0
            if printf '%s\n' "$_rules_now" | grep -q '^9010:'; then
                if ! printf '%s\n' "$_rules_now" | grep -q '^8990:' || ! printf '%s\n' "$_rules_now" | grep -q '^8991:' || ! printf '%s\n' "$_rules_now" | grep -q '^8992:' || ! printf '%s\n' "$_rules_now" | grep -q '^9003:'; then
                    _need_sync=1
                fi
            elif ! printf '%s\n' "$_rules_now" | grep -E "^5000:" | grep -vq "\[detached\]"; then
                if ip route show table all 2>/dev/null | awk '/^default / && $0 !~ /dev (MetaTun|tun|dummy)/ {f=1; exit} END{exit !f}'; then
                    _need_sync=1
                fi
            fi
            if [ "$_need_sync" = 0 ] && printf '%s\n' "$_rules6_now" | grep -q '^9010:'; then
                if ! printf '%s\n' "$_rules6_now" | grep -q '^8990:' || ! printf '%s\n' "$_rules6_now" | grep -q '^8991:' || ! printf '%s\n' "$_rules6_now" | grep -q '^8992:'; then
                    _need_sync=1
                fi
            fi
            [ "$_need_sync" = 1 ] && /system/bin/sh "$ACT" fwmark-sync --from-wd >/dev/null 2>&1 || true
            if has_tether_iface; then
                /system/bin/sh "$ACT" tether-ensure --from-wd >/dev/null 2>&1 || true
            elif printf '%s\n' "$_rules_now" | grep -qE '^(5050|5100|20900):'; then
                /system/bin/sh "$ACT" tether-stop --from-wd >/dev/null 2>&1 || true
            fi
        fi
    fi
done
