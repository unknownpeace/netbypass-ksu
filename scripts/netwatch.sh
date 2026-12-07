#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}/.." 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR=".."
CONF="$MODDIR/config/zapret2.conf"
ACT="$MODDIR/action.sh"
. "$MODDIR/scripts/common.sh"

echo "$$" > "$NW_PID"
_SLP=""
trap '[ -n "$_SLP" ] && kill "$_SLP" 2>/dev/null || true; IFS= read -r _np < "$NW_PID" 2>/dev/null; [ "$_np" = "$$" ] && rm -f "$NW_PID"; exit 0' EXIT INT TERM

wifi_active && LAST="wifi" || LAST="mobile"

_FIRST=1
while true; do
    _D=30
    [ "$_FIRST" = 1 ] && { _D=8; _FIRST=0; }
    sleep "$_D" &
    _SLP=$!
    wait "$_SLP" 2>/dev/null || true
    _SLP=""
    [ -f "$NW_PID" ] || exit 0
    IFS= read -r _np < "$NW_PID" 2>/dev/null || exit 0
    [ "$_np" = "$$" ] || exit 0
    alive_pid "$TEST_PID" && continue

    ENGINE_MODE=none
    AUTO_NET=1
    LOG_ENABLED=1
    [ -f "$CONF" ] && . "$CONF"
    [ "$AUTO_NET" = 1 ] || exit 0

    wifi_active && CUR="wifi" || CUR="mobile"
    if [ "$CUR" != "$LAST" ]; then
        LAST="$CUR"
        OUT="/dev/null"
        if [ "$LOG_ENABLED" = 1 ]; then
            rotate_log "$Z2_LOG" 262144
            OUT="$Z2_LOG"
        fi
        case "$ENGINE_MODE" in
            hybrid)  sh "$ACT" hybrid --from-netwatch >> "$OUT" 2>&1 ;;
            zapret2) sh "$ACT" zapret2 --from-netwatch >> "$OUT" 2>&1 ;;
        esac
    elif [ "$ENGINE_MODE" = "hybrid" ] || [ "$ENGINE_MODE" = "zapret2" ]; then
        ip rule list 2>/dev/null | grep -q '^5000:' || sh "$MODDIR/scripts/firewall.sh" fwmark-sync >/dev/null 2>&1 || true
    fi
    if [ "$ENGINE_MODE" = "hybrid" ] || [ "$ENGINE_MODE" = "mihomo" ]; then
        ip rule list 2>/dev/null | grep -q '^5100:' || sh "$MODDIR/scripts/firewall.sh" tether-start >/dev/null 2>&1 || true
    fi
done
