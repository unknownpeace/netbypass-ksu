#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}/.." 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR=".."
CONF="$MODDIR/config/zapret2.conf"
ACT="$MODDIR/action.sh"
. "$MODDIR/scripts/common.sh"

echo "$$" > "$NW_PID"
trap 'IFS= read -r _np < "$NW_PID" 2>/dev/null; [ "$_np" = "$$" ] && rm -f "$NW_PID"; exit 0' EXIT INT TERM

wifi_active && LAST="wifi" || LAST="mobile"

while true; do
    sleep 12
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
        [ "$LOG_ENABLED" = 1 ] && OUT="$Z2_LOG"
        case "$ENGINE_MODE" in
            hybrid)  sh "$ACT" hybrid --from-netwatch >> "$OUT" 2>&1 ;;
            zapret2) sh "$ACT" zapret2 --from-netwatch >> "$OUT" 2>&1 ;;
            vkturn)  sh "$ACT" vkturn --from-netwatch >> "$OUT" 2>&1 ;;
        esac
    fi
done
