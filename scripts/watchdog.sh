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
    if [ -n "$_MON_PID" ]; then
        kill "$_MON_PID" 2>/dev/null || true
        sleep 0.2 2>/dev/null || true
        kill -0 "$_MON_PID" 2>/dev/null && kill -9 "$_MON_PID" 2>/dev/null || true
    fi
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
        escape_cgroup "$_MON_PID"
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
_LAST_MH_RESTART_TS=0
_MH_RESTART_COOLDOWN=15
_MH_FAIL_STREAK=0
_MH_NEED_RESTART=0
_PREV_APPLIED="$LAST"
_MH_LOG_SKIP=0
if [ -f "$MH_LOG" ]; then
    _MH_LOG_SKIP=$(awk 'END{print NR+0}' "$MH_LOG" 2>/dev/null || echo 0)
fi

has_real_uplink() {
    wifi_active && return 0
    if ip -4 addr show 2>/dev/null | awk '
        /^[0-9]+: / {
            iface=$2; sub(/:.*/, "", iface);
            ok=(iface !~ /^(lo|MetaTun|tun|dummy|sit|ip6tnl|gre|p2p|wlan1|wlan[2-9])/);
            next
        }
        ok && /inet / {
            split($2, a, "/");
            if (a[1] !~ /^(127\.|169\.254\.|198\.18\.)/) { found=1; exit }
        }
        END { exit !found }
    '; then
        return 0
    fi
    return 1
}

while true; do
    _EV=""
    _WAIT_SEC=300
    if [ "$_MH_NEED_RESTART" = 1 ]; then
        _WAIT_SEC=5
    fi
    if [ "$HAS_MON" = 1 ]; then
        if IFS= read -r -t "$_WAIT_SEC" _EV <&3; then
            # Coalesce burst of netlink events during interface switch
            _NOW=$(_wd_ts)
            if [ $((_NOW - _LAST_EV_TS)) -lt 2 ]; then
                while IFS= read -r -t 0.05 _EV <&3 2>/dev/null; do :; done
                sleep 1 &
                _SLP=$!
                wait "$_SLP" 2>/dev/null || true
                _SLP=""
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
        [ "$_WAIT_SEC" -gt 120 ] && _WAIT_SEC=120
        sleep "$_WAIT_SEC" &
        _SLP=$!
        wait "$_SLP" 2>/dev/null || true
        _SLP=""
    fi

    [ -f "$WD_PID" ] || exit 0
    IFS= read -r _wp < "$WD_PID" 2>/dev/null || exit 0
    [ "$_wp" = "$$" ] || exit 0
    _in_bypass_test=0
    if alive_pid "$TEST_PID" test_strategies.sh; then
        if alive_pid "$TEST_BYPASS" test_strategies.sh; then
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
        if [ -f "$MH_LOG" ]; then
            _rot_lines=$(awk 'END{print NR+0}' "$MH_LOG" 2>/dev/null || echo 0)
            [ "$_rot_lines" -lt "$_MH_LOG_SKIP" ] && _MH_LOG_SKIP=0
        fi
    fi

    wifi_active && CUR="wifi" || CUR="mobile"
    if [ "$_in_bypass_test" = 0 ] && [ "$CUR" != "$LAST" ]; then
        LAST="$CUR"
        _MH_NEED_RESTART=1
    fi

    if [ "$WATCHDOG" = 1 ]; then
        if [ "$_in_bypass_test" = 0 ] && [ -f "$MH_LOG" ]; then
            _mh_lines=$(awk 'END{print NR+0}' "$MH_LOG" 2>/dev/null || echo 0)
            [ "$_mh_lines" -lt "$_MH_LOG_SKIP" ] && _MH_LOG_SKIP=0
            if [ "$_mh_lines" -gt "$_MH_LOG_SKIP" ]; then
                if tail -n +"$((_MH_LOG_SKIP + 1))" "$MH_LOG" 2>/dev/null | grep -q 'default interface lost by monitor'; then
                    _MH_NEED_RESTART=1
                fi
                _MH_LOG_SKIP="$_mh_lines"
            fi
        fi

        _mh_is_down=0
        if [ "$_in_bypass_test" = 0 ] && { { ! alive_pid "$MH_PID" mihomo && ! pidof mihomo >/dev/null 2>&1; } || [ ! -d /sys/class/net/MetaTun ]; }; then
            _mh_is_down=1
        fi
        if [ "$_mh_is_down" = 1 ]; then
            _NOW=$(_wd_ts)
            _bo="$_MH_RESTART_COOLDOWN"
            [ "$_MH_FAIL_STREAK" -ge 2 ] && _bo=30
            [ "$_MH_FAIL_STREAK" -ge 4 ] && _bo=60
            if [ $((_NOW - _LAST_MH_RESTART_TS)) -ge "$_bo" ]; then
                echo "$(date '+%Y-%m-%d %H:%M:%S'): [WD] mihomo/MetaTun down (streak=$_MH_FAIL_STREAK), restarting..." >> "$LOG"
                if /system/bin/sh "$ACT" start --from-wd >> "$LOG" 2>&1; then
                    _MH_FAIL_STREAK=0
                    _MH_NEED_RESTART=0
                    _PREV_APPLIED="$CUR"
                else
                    _MH_FAIL_STREAK=$((_MH_FAIL_STREAK + 1))
                fi
                _LAST_MH_RESTART_TS=$(_wd_ts)
                _MH_LOG_SKIP=$(awk 'END{print NR+0}' "$MH_LOG" 2>/dev/null || echo 0)
            fi
        elif [ "$_in_bypass_test" = 0 ] && [ "$_MH_NEED_RESTART" = 1 ]; then
            _NOW=$(_wd_ts)
            if [ $((_NOW - _LAST_MH_RESTART_TS)) -ge "$_MH_RESTART_COOLDOWN" ] && has_real_uplink; then
                echo "$(date '+%Y-%m-%d %H:%M:%S'): [WD] mihomo lost default interface ($CUR), restarting..." >> "$LOG"
                if /system/bin/sh "$ACT" start --from-wd >> "$LOG" 2>&1; then
                    _MH_FAIL_STREAK=0
                    _MH_NEED_RESTART=0
                    _PREV_APPLIED="$CUR"
                else
                    _MH_FAIL_STREAK=$((_MH_FAIL_STREAK + 1))
                fi
                _LAST_MH_RESTART_TS=$(_wd_ts)
                _MH_LOG_SKIP=$(awk 'END{print NR+0}' "$MH_LOG" 2>/dev/null || echo 0)
            elif [ "$AUTO_NET" = 1 ] && [ "$Z2_ENABLED" = 1 ] && [ "$CUR" != "$_PREV_APPLIED" ]; then
                OUT="/dev/null"
                if [ "$LOG_ENABLED" = 1 ]; then
                    rotate_log "$Z2_LOG" 262144
                    OUT="$Z2_LOG"
                fi
                /system/bin/sh "$ACT" reload-z2 --from-wd >> "$OUT" 2>&1 && _PREV_APPLIED="$CUR"
            fi
        elif [ "$_in_bypass_test" = 0 ] && [ "$Z2_ENABLED" = 1 ] && ! alive_pid "$Z2_PID" nfqws2 && ! pidof nfqws2 >/dev/null 2>&1; then
            echo "$(date '+%Y-%m-%d %H:%M:%S'): [WD] nfqws2 down, reloading..." >> "$LOG"
            /system/bin/sh "$ACT" reload-z2 --from-wd >> "$LOG" 2>&1
        else
            _MH_FAIL_STREAK=0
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
    elif [ "$_in_bypass_test" = 0 ] && [ "$AUTO_NET" = 1 ] && [ "$Z2_ENABLED" = 1 ] && [ "$CUR" != "$_PREV_APPLIED" ]; then
        OUT="/dev/null"
        if [ "$LOG_ENABLED" = 1 ]; then
            rotate_log "$Z2_LOG" 262144
            OUT="$Z2_LOG"
        fi
        /system/bin/sh "$ACT" reload-z2 --from-wd >> "$OUT" 2>&1 && _PREV_APPLIED="$CUR"
    fi
done
