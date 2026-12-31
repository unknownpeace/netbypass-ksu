#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}" 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR="."
CONF="$MODDIR/config/zapret2.conf"
. "$MODDIR/scripts/common.sh"

mkdir -p "$RUN_DIR"
rm -f "$MH_PID" "$Z2_PID" "$WD_PID" "$TEST_PID" "$RUN_DIR/update.pid" "$RUN_DIR/mcp.pid"
rm -f "$RUN_DIR"/*.tmp.* "$RUN_DIR"/nodes.bak.* "$RUN_DIR"/custom_dry.* "$RUN_DIR"/wbody.* "$RUN_DIR"/chk_*.* "$RUN_DIR"/wget.tmp.*
rm -f "$MODDIR/config"/zapret2.conf.tmp.*
rm -rf "$RUN_DIR/action.lock"

# Idempotent crash recovery for unfinished MCP transactions (max 2 attempts, manifest.sha256 verified)
TX_FILE="$RUN_DIR/mcp_tx.json"
if [ -s "$TX_FILE" ] && grep -qE '"state":[[:space:]]*"(pending|rolling_back)"' "$TX_FILE" 2>/dev/null; then
    _tx_att=$(sed -n 's/.*"attempts":[[:space:]]*\([0-9]*\).*/\1/p' "$TX_FILE" | head -n 1)
    _tx_snap=$(sed -n 's/.*"snapId":[[:space:]]*"\([^"]*\)".*/\1/p' "$TX_FILE" | head -n 1)
    if [ "${_tx_att:-0}" -lt 2 ] && [ -n "$_tx_snap" ] && [ -d "$RUN_DIR/mcp_snapshots/$_tx_snap" ]; then
        _sdir="$RUN_DIR/mcp_snapshots/$_tx_snap"
        if [ ! -s "$_sdir/manifest.sha256" ] || (cd "$_sdir" && sha256sum -c manifest.sha256 >/dev/null 2>&1); then
            for _rf in custom_groups.conf custom_rules.conf app_rules.conf domain_rules.conf ui_prefs.json; do
                [ -f "$_sdir/$_rf" ] && cp "$_sdir/$_rf" "$RUN_DIR/$_rf.tmp.$$" && chmod 600 "$RUN_DIR/$_rf.tmp.$$" && mv "$RUN_DIR/$_rf.tmp.$$" "$RUN_DIR/$_rf"
            done
            sed -i 's/"state":[[:space:]]*"[^"]*"/"state":"rolled_back"/; s/"attempts":[[:space:]]*[0-9]*/"attempts":2/' "$TX_FILE" 2>/dev/null || true
            echo "[TX] Recovered unfinished transaction snapshot $_tx_snap on boot" >> "$RUN_DIR/service.log"
        else
            sed -i 's/"state":[[:space:]]*"[^"]*"/"state":"recovery_failed"/' "$TX_FILE" 2>/dev/null || true
            echo "[TX][ERR] Corrupted snapshot $_tx_snap — skipped boot recovery" >> "$RUN_DIR/service.log"
        fi
    fi
fi

while [ "$(getprop sys.boot_completed)" != "1" ]; do
    sleep 2
done
sleep 3

_nw=0
while [ "$_nw" -lt 20 ]; do
    ip route show table all 2>/dev/null | awk '/^default / && $0 !~ /dev (MetaTun|tun|dummy)/ {f=1; exit} END{exit !f}' && break
    _nw=$((_nw + 1))
    sleep 1
done

BOOT_MODE=none
[ -f "$CONF" ] && . "$CONF"
case "$BOOT_MODE" in
    auto)
        if ! /system/bin/sh "$MODDIR/action.sh" start >"$RUN_DIR/service.log" 2>&1; then
            sleep 5
            /system/bin/sh "$MODDIR/action.sh" start >>"$RUN_DIR/service.log" 2>&1 || true
        fi
        ;;
    *)
        if ! pidof mihomo >/dev/null 2>&1 && ! pidof nfqws2 >/dev/null 2>&1; then
            /system/bin/sh "$MODDIR/action.sh" stop >/dev/null 2>&1 || true
        fi
        ;;
esac
if [ "${MCP_ENABLED:-0}" = "1" ]; then
    /system/bin/sh "$MODDIR/action.sh" mcp-enabled 1 >>"$RUN_DIR/service.log" 2>&1 || true
fi
