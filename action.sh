#!/system/bin/sh
MODDIR="${0%/*}"
CFG_DIR="$MODDIR/config"
CONF="$CFG_DIR/zapret2.conf"
TPL="$CFG_DIR/config.template.yaml"
Z2_DIR="$MODDIR/zapret2"
FW="$MODDIR/scripts/firewall.sh"

MH_BIN="$MODDIR/bin/mihomo"
Z2_BIN="$MODDIR/bin/nfqws2"

RUN_DIR="/data/adb/netbypass_ksu"
RUNTIME_CFG="$RUN_DIR/config.yaml"
SUB_FILE="$RUN_DIR/sub.url"
MH_PID="$RUN_DIR/mihomo.pid"
MH_LOG="$RUN_DIR/mihomo.log"
Z2_PID="$RUN_DIR/nfqws2.pid"
Z2_LOG="$RUN_DIR/zapret2.log"
NW_PID="$RUN_DIR/netwatch.pid"
TEST_PID="$RUN_DIR/test.pid"
TEST_LOG="$RUN_DIR/test.log"

BOOT_MODE=none
ACTIVE_PRESET="general FAKE TLS AUTO.txt"
AUTO_NET=1
WIFI_PRESET="general FAKE TLS AUTO.txt"
MOBILE_PRESET="general ALT.txt"
QNUM=200
FWMARK=0x40000000
NFQWS_UID=0:0
LOG_ENABLED=1
[ -f "$CONF" ] && . "$CONF"

mkdir -p "$RUN_DIR"

escape_cgroup() {
    [ -n "$1" ] && [ -w /sys/fs/cgroup/cgroup.procs ] && echo "$1" > /sys/fs/cgroup/cgroup.procs 2>/dev/null || true
}

set_conf() {
    KEY="$1"; VAL="$2"; QUOTED="${3:-0}"
    if [ "$QUOTED" = 1 ]; then
        LINE="$KEY=\"$VAL\""
    else
        LINE="$KEY=$VAL"
    fi
    grep -v "^$KEY=" "$CONF" 2>/dev/null > "$CONF.tmp" || : > "$CONF.tmp"
    printf '%s\n' "$LINE" >> "$CONF.tmp"
    mv -f "$CONF.tmp" "$CONF"
}

mh_running() {
    [ -f "$MH_PID" ] && kill -0 "$(cat "$MH_PID" 2>/dev/null)" 2>/dev/null && return 0
    pidof mihomo >/dev/null 2>&1
}

z2_running() {
    [ -f "$Z2_PID" ] && kill -0 "$(cat "$Z2_PID" 2>/dev/null)" 2>/dev/null && return 0
    pidof nfqws2 >/dev/null 2>&1
}

wifi_active() {
    [ "$(cat /sys/class/net/wlan0/operstate 2>/dev/null)" = "up" ] && [ "$(cat /sys/class/net/wlan0/carrier 2>/dev/null)" = "1" ]
}

resolve_preset() {
    if [ "$AUTO_NET" = 1 ]; then
        if wifi_active; then
            NET_TYPE="Wi-Fi"
            ACTIVE_PRESET="$WIFI_PRESET"
        else
            NET_TYPE="Mobile"
            ACTIVE_PRESET="$MOBILE_PRESET"
        fi
    else
        NET_TYPE="Manual"
    fi
}

render_mh_cfg() {
    [ -f "$TPL" ] || { echo "[ERR] Missing $TPL"; return 1; }
    SUB_URL=$(tr -d '\r\n' < "$SUB_FILE" 2>/dev/null | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    if [ -z "$SUB_URL" ]; then
        echo "[ERR] Subscription URL not set! Set it in WebUI or $SUB_FILE"
        return 1
    fi
    ESC_URL=$(printf '%s' "$SUB_URL" | sed 's/[&|\\]/\\&/g')
    SUB_HOST=$(printf '%s' "$SUB_URL" | sed -n 's|^https\?://\([^/:]*\).*|\1|p')
    sed "s|__SUB_URL__|$ESC_URL|g" "$TPL" > "$RUNTIME_CFG"
    if [ -n "$SUB_HOST" ]; then
        sed -i "s|  - RULE-SET,geosite-private,DIRECT|  - RULE-SET,geosite-private,DIRECT\n  - DOMAIN,$SUB_HOST,DIRECT|" "$RUNTIME_CFG"
    fi
}

stop_mh() {
    if [ -f "$MH_PID" ]; then
        kill "$(cat "$MH_PID" 2>/dev/null)" 2>/dev/null
        sleep 1
        kill -0 "$(cat "$MH_PID" 2>/dev/null)" 2>/dev/null && kill -9 "$(cat "$MH_PID" 2>/dev/null)" 2>/dev/null
        rm -f "$MH_PID"
    fi
    for p in $(pidof mihomo 2>/dev/null); do kill "$p" 2>/dev/null; done
}

stop_z2() {
    if [ -f "$NW_PID" ]; then
        kill "$(cat "$NW_PID" 2>/dev/null)" 2>/dev/null
        rm -f "$NW_PID"
    fi
    sh "$FW" stop >/dev/null 2>&1 || true
    if [ -f "$Z2_PID" ]; then
        kill "$(cat "$Z2_PID" 2>/dev/null)" 2>/dev/null
        rm -f "$Z2_PID"
    fi
    for p in $(pidof nfqws2 2>/dev/null); do kill "$p" 2>/dev/null; done
    sleep 1
    for p in $(pidof nfqws2 2>/dev/null); do kill -9 "$p" 2>/dev/null; done
}

stop_all() {
    stop_mh
    stop_z2
    echo "[OK] All engines stopped."
}

start_mh() {
    stop_z2
    stop_mh
    render_mh_cfg || return 1
    echo "Checking Mihomo config..."
    if ! "$MH_BIN" -t -d "$CFG_DIR" -f "$RUNTIME_CFG" >"$MH_LOG" 2>&1; then
        echo "[ERR] Mihomo config check failed:"
        cat "$MH_LOG"
        return 1
    fi
    VER=$("$MH_BIN" -v 2>/dev/null | head -n 1 | grep -oE 'v[0-9]+\.[0-9]+\.[0-9]+' | head -n 1)
    echo "Starting Mihomo ${VER:-v1.19.34} (TUN system)..."
    nohup "$MH_BIN" -d "$CFG_DIR" -f "$RUNTIME_CFG" >"$MH_LOG" 2>&1 </dev/null &
    _pid=$!
    echo "$_pid" > "$MH_PID"
    escape_cgroup "$_pid"
    sleep 2
    if kill -0 "$_pid" 2>/dev/null; then
        echo "[OK] Mihomo RUNNING (PID $_pid) | http://127.0.0.1:9090/ui"
    else
        echo "[ERR] Mihomo exited early:"
        tail -n 20 "$MH_LOG"
        rm -f "$MH_PID"
        return 1
    fi
}

preset_argv() {
    group_filled=0
    pending_new=0
    tr -d '\r' < "$1" | sed -e 's/^[[:space:]]*#.*$//' -e '/^[[:space:]]*$/d' -e 's/"//g' | tr -s ' \t' '\n\n' | while IFS= read -r tok; do
        [ -n "$tok" ] || continue
        case "$tok" in
            --wf-*|--dpi-desync*) continue ;;
            --new) pending_new=$group_filled; continue ;;
        esac
        if [ "$pending_new" = 1 ]; then
            echo "--new"
            pending_new=0
        fi
        echo "$tok"
        group_filled=1
    done
}

start_z2() {
    NO_NW=0
    [ "$1" = "--no-netwatch" ] && NO_NW=1
    FROM_NW=0
    [ "$1" = "--from-netwatch" ] && FROM_NW=1
    stop_mh
    if [ "$FROM_NW" = 1 ]; then
        sh "$FW" stop >/dev/null 2>&1 || true
        if [ -f "$Z2_PID" ]; then
            kill "$(cat "$Z2_PID" 2>/dev/null)" 2>/dev/null
            rm -f "$Z2_PID"
        fi
        for p in $(pidof nfqws2 2>/dev/null); do kill "$p" 2>/dev/null; done
        sleep 1
    else
        stop_z2
    fi
    [ -x "$Z2_BIN" ] || { echo "[ERR] nfqws2 binary missing"; return 1; }
    resolve_preset
    PRESET_PATH="$Z2_DIR/presets/$ACTIVE_PRESET"
    [ -f "$PRESET_PATH" ] || { echo "[ERR] Preset not found: $ACTIVE_PRESET"; return 1; }

    ARGFILE="$RUN_DIR/nfqws2.args"
    preset_argv "$PRESET_PATH" > "$ARGFILE"
    set -- --qnum="$QNUM" --fwmark="$FWMARK" --uid="$NFQWS_UID"
    n_opts=0
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        set -- "$@" "$line"
        n_opts=$((n_opts + 1))
    done < "$ARGFILE"
    [ "$n_opts" -gt 0 ] || { echo "[ERR] Empty preset: $ACTIVE_PRESET"; return 1; }

    cd "$Z2_DIR" || return 1
    if ! "$Z2_BIN" --dry-run "$@" > "$RUN_DIR/dryrun.log" 2>&1; then
        echo "[ERR] Dry-run failed for $ACTIVE_PRESET:"
        tail -n 5 "$RUN_DIR/dryrun.log"
        return 1
    fi

    OUT_TARGET="/dev/null"
    [ "$LOG_ENABLED" = 1 ] && OUT_TARGET="$Z2_LOG"
    rm -f "$Z2_PID"
    "$Z2_BIN" --daemon --pidfile="$Z2_PID" "$@" >> "$OUT_TARGET" 2>&1

    n=0
    while [ "$n" -lt 30 ]; do
        [ -f "$Z2_PID" ] && kill -0 "$(cat "$Z2_PID" 2>/dev/null)" 2>/dev/null && break
        n=$((n + 1))
        sleep 0.1
    done
    z2_running || { echo "[ERR] nfqws2 failed to start"; return 1; }
    escape_cgroup "$(cat "$Z2_PID" 2>/dev/null || pidof nfqws2)"

    if ! sh "$FW" start; then
        stop_z2
        echo "[ERR] Firewall setup failed"
        return 1
    fi
    echo "[OK] Zapret2 RUNNING (PID $(cat "$Z2_PID" 2>/dev/null), $NET_TYPE: $ACTIVE_PRESET)"
    if [ "$NO_NW" = 0 ] && [ "$FROM_NW" = 0 ] && [ "$AUTO_NET" = 1 ]; then
        if [ ! -f "$NW_PID" ] || ! kill -0 "$(cat "$NW_PID" 2>/dev/null)" 2>/dev/null; then
            nohup sh "$MODDIR/scripts/netwatch.sh" >/dev/null 2>&1 </dev/null &
            escape_cgroup "$!"
        fi
    fi
}

case "$1" in
    mihomo|start)
        start_mh
        ;;
    zapret2)
        shift
        start_z2 "$@"
        ;;
    stop)
        stop_all
        ;;
    status)
        resolve_preset
        if mh_running; then
            echo "MIHOMO (PID $(cat "$MH_PID" 2>/dev/null || pidof mihomo)) | Boot: $BOOT_MODE | Net: $NET_TYPE | Preset: $ACTIVE_PRESET"
        elif z2_running; then
            echo "ZAPRET2 (PID $(cat "$Z2_PID" 2>/dev/null || pidof nfqws2)) | Boot: $BOOT_MODE | Net: $NET_TYPE | Preset: $ACTIVE_PRESET"
        else
            echo "STOPPED | Boot: $BOOT_MODE | Net: $NET_TYPE | Preset: $ACTIVE_PRESET"
        fi
        ;;
    sub)
        if [ -z "$2" ]; then
            cat "$SUB_FILE" 2>/dev/null || echo ""
            exit 0
        fi
        NEW_URL=$(printf '%s' "$2" | tr -d '\r\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
        case "$NEW_URL" in
            http://*|https://*) ;;
            *) echo "[ERR] URL must start with http:// or https://"; exit 1 ;;
        esac
        OLD_URL=$(cat "$SUB_FILE" 2>/dev/null)
        printf '%s\n' "$NEW_URL" > "$SUB_FILE"
        if ! render_mh_cfg || ! "$MH_BIN" -t -d "$CFG_DIR" -f "$RUNTIME_CFG" >"$MH_LOG" 2>&1; then
            echo "[ERR] Config validation failed, reverting subscription!"
            [ -n "$OLD_URL" ] && printf '%s\n' "$OLD_URL" > "$SUB_FILE" && render_mh_cfg >/dev/null 2>&1
            cat "$MH_LOG"
            exit 1
        fi
        echo "[OK] Subscription saved to $SUB_FILE"
        mh_running && start_mh
        ;;
    preset)
        NEW_P="$2"
        [ -n "$NEW_P" ] || { echo "Usage: $0 preset <name.txt>"; exit 1; }
        [ -f "$Z2_DIR/presets/$NEW_P" ] || { echo "[ERR] Preset not found: $NEW_P"; exit 1; }
        set_conf ACTIVE_PRESET "$NEW_P" 1
        if [ "$AUTO_NET" = 1 ]; then
            if wifi_active; then
                set_conf WIFI_PRESET "$NEW_P" 1
            else
                set_conf MOBILE_PRESET "$NEW_P" 1
            fi
        fi
        ACTIVE_PRESET="$NEW_P"
        echo "[OK] Preset set to: $NEW_P"
        z2_running && start_z2 "$3"
        ;;
    netpreset)
        TARGET="$2"; NEW_P="$3"
        [ -f "$Z2_DIR/presets/$NEW_P" ] || { echo "[ERR] Preset not found: $NEW_P"; exit 1; }
        case "$TARGET" in
            wifi)   set_conf WIFI_PRESET "$NEW_P" 1; echo "[OK] Wi-Fi preset: $NEW_P" ;;
            mobile) set_conf MOBILE_PRESET "$NEW_P" 1; echo "[OK] Mobile preset: $NEW_P" ;;
            *) echo "Usage: $0 netpreset {wifi|mobile} <name.txt>"; exit 1 ;;
        esac
        z2_running && start_z2 "$3"
        ;;
    autonet)
        case "$2" in
            0|1) set_conf AUTO_NET "$2" 0; echo "[OK] AUTO_NET=$2" ;;
            *) echo "Usage: $0 autonet {0|1}"; exit 1 ;;
        esac
        ;;
    netconf)
        echo "AUTO_NET=$AUTO_NET"
        echo "WIFI_PRESET=$WIFI_PRESET"
        echo "MOBILE_PRESET=$MOBILE_PRESET"
        ;;
    boot)
        case "$2" in
            none|mihomo|zapret2)
                set_conf BOOT_MODE "$2" 0
                echo "[OK] Boot mode set to: $2"
                ;;
            *) echo "Usage: $0 boot {none|mihomo|zapret2}"; exit 1 ;;
        esac
        ;;
    test)
        shift
        sh "$MODDIR/scripts/test_strategies.sh" "$@"
        ;;
    test-bg)
        shift
        if [ -f "$TEST_PID" ] && kill -0 "$(cat "$TEST_PID" 2>/dev/null)" 2>/dev/null; then
            echo "[BUSY] Test already running (PID $(cat "$TEST_PID"))"
            exit 0
        fi
        : > "$TEST_LOG"
        nohup sh "$MODDIR/scripts/test_strategies.sh" "$@" >"$TEST_LOG" 2>&1 </dev/null &
        _tpid=$!
        escape_cgroup "$_tpid"
        echo "[OK] Test started in background (PID $_tpid)"
        ;;
    test-stop)
        if [ -f "$TEST_PID" ]; then
            _tp=$(cat "$TEST_PID" 2>/dev/null)
            kill -TERM "$_tp" 2>/dev/null
            rm -f "$TEST_PID"
            sleep 1
            kill -9 "$_tp" 2>/dev/null
            echo "[OK] Test stopped (PID $_tp)" >> "$TEST_LOG"
            echo "[OK] Test stopped"
        else
            echo "[OK] No active test"
        fi
        ;;
    test-status)
        if [ -f "$TEST_PID" ] && kill -0 "$(cat "$TEST_PID" 2>/dev/null)" 2>/dev/null; then
            echo "RUNNING"
        else
            echo "IDLE"
        fi
        tail -n 30 "$TEST_LOG" 2>/dev/null
        ;;
    update)
        shift
        sh "$MODDIR/update.sh" "$@"
        ;;
    ""|toggle)
        if mh_running || z2_running; then
            stop_all
        elif [ -s "$SUB_FILE" ]; then
            start_mh
        else
            start_z2
        fi
        ;;
    *)
        echo "Usage: $0 {mihomo|zapret2|stop|toggle|status|sub|preset|netpreset|autonet|boot|test|update}"
        exit 1
        ;;
esac
