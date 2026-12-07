#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}" 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR="."
CFG_DIR="$MODDIR/config"
CONF="$CFG_DIR/zapret2.conf"
TPL="$CFG_DIR/config.template.yaml"
DNS_TPL="$CFG_DIR/config.dns.yaml"
Z2_DIR="$MODDIR/zapret2"
FW="$MODDIR/scripts/firewall.sh"
. "$MODDIR/scripts/common.sh"

MH_BIN="$MODDIR/bin/mihomo"
Z2_BIN="$MODDIR/bin/nfqws2"

RUNTIME_CFG="$RUN_DIR/config.yaml"
HYBRID_CFG="$RUN_DIR/config.hybrid.yaml"
SUB_FILE="$RUN_DIR/sub.url"
NODES_FILE="$RUN_DIR/nodes.txt"
NODES_CFG="$CFG_DIR/custom_nodes.txt"

BOOT_MODE=none
ENGINE_MODE=none
ACTIVE_PRESET="general ALT2.txt"
AUTO_NET=1
WIFI_PRESET="general ALT2.txt"
MOBILE_PRESET="general ALT.txt"
Z2_DOH=1
WATCHDOG=1
QNUM=200
FWMARK=0x40000000
NFQWS_UID=0:0
LOG_ENABLED=1
[ -f "$CONF" ] && . "$CONF"

mkdir -p "$RUN_DIR"

LOCK_DIR="$RUN_DIR/action.lock"
LOCK_HELD=0
acquire_lock() {
    _i=0
    _empty=0
    while ! mkdir "$LOCK_DIR" 2>/dev/null; do
        _lpid=$(cat "$LOCK_DIR/pid" 2>/dev/null)
        if [ -n "$_lpid" ]; then
            _empty=0
            if ! kill -0 "$_lpid" 2>/dev/null; then
                rm -rf "$LOCK_DIR" 2>/dev/null
                continue
            fi
        else
            _empty=$((_empty + 1))
            if [ "$_empty" -ge 6 ]; then
                rm -rf "$LOCK_DIR" 2>/dev/null
                _empty=0
                continue
            fi
        fi
        _i=$((_i + 1))
        [ "$_i" -ge 120 ] && return 1
        sleep 0.5 2>/dev/null || sleep 1
    done
    echo "$$" > "$LOCK_DIR/pid.tmp.$$" && mv -f "$LOCK_DIR/pid.tmp.$$" "$LOCK_DIR/pid"
    LOCK_HELD=1
    return 0
}
release_lock() {
    if [ "$LOCK_HELD" = 1 ]; then
        rm -rf "$LOCK_DIR" 2>/dev/null
        LOCK_HELD=0
    fi
}
trap 'release_lock' EXIT
trap 'release_lock; exit 1' INT TERM

set_conf() {
    KEY="$1"; VAL="$2"; QUOTED="${3:-0}"
    if [ "$QUOTED" = 1 ]; then
        _ESC=$(printf '%s' "$VAL" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\$/\\$/g; s/`/\\`/g')
        LINE="$KEY=\"$_ESC\""
    else
        LINE="$KEY=$VAL"
    fi
    if [ -f "$CONF" ] && grep -qxF "$LINE" "$CONF" 2>/dev/null; then
        return 0
    fi
    grep -v "^$KEY=" "$CONF" 2>/dev/null > "$CONF.tmp.$$" || : > "$CONF.tmp.$$"
    printf '%s\n' "$LINE" >> "$CONF.tmp.$$"
    mv -f "$CONF.tmp.$$" "$CONF"
}

mh_running() {
    alive_pid "$MH_PID" mihomo && return 0
    pidof mihomo >/dev/null 2>&1
}

z2_running() {
    alive_pid "$Z2_PID" nfqws2 && return 0
    pidof nfqws2 >/dev/null 2>&1
}

wd_running() {
    alive_pid "$WD_PID" watchdog.sh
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
    SUB_URL=""
    [ -f "$SUB_FILE" ] && SUB_URL=$(tr -d '\r\n' < "$SUB_FILE" 2>/dev/null | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    HAS_NODES=0
    if [ -s "$NODES_FILE" ] && grep -qE '^[a-zA-Z0-9+.-]+://' "$NODES_FILE" 2>/dev/null; then
        grep -E '^[a-zA-Z0-9+.-]+://' "$NODES_FILE" | tr -d '\r' > "$NODES_CFG"
        [ -s "$NODES_CFG" ] && HAS_NODES=1
    else
        rm -f "$NODES_CFG"
    fi
    if [ -z "$SUB_URL" ] && [ "$HAS_NODES" = 0 ]; then
        echo "[ERR] Не заданы ни подписка, ни свои ноды!"
        return 1
    fi
    ESC_URL=$(printf '%s' "$SUB_URL" | sed 's/[&|\\]/\\&/g')
    SUB_HOST=""
    [ -n "$SUB_URL" ] && SUB_HOST=$(printf '%s' "$SUB_URL" | sed -nE 's|^https?://([^/:]*).*|\1|p')
    sed "s|__SUB_URL__|$ESC_URL|g" "$TPL" | awk -v has_sub="$([ -n "$SUB_URL" ] && echo 1 || echo 0)" -v has_nodes="$HAS_NODES" '
    BEGIN { in_main = 0 }
    has_sub == 0 && $0 == "  main-sub:" {
        in_main = 1
        if (has_nodes == 1) {
            print "  custom-nodes:"
            print "    type: file"
            print "    path: ./custom_nodes.txt"
        }
        next
    }
    in_main == 1 {
        if ($0 ~ /^[^ ]/) { in_main = 0 }
        else { next }
    }
    has_sub == 1 && has_nodes == 1 && $0 == "proxy-groups:" {
        print "  custom-nodes:"
        print "    type: file"
        print "    path: ./custom_nodes.txt"
    }
    $0 == "      - main-sub" {
        if (has_sub == 1) print "      - main-sub"
        if (has_nodes == 1) print "      - custom-nodes"
        next
    }
    { print }
    ' > "$RUNTIME_CFG"
    if [ -n "$SUB_HOST" ]; then
        case "$SUB_HOST" in
            *[!0-9.]*) _sub_rule="  - DOMAIN,$SUB_HOST,DIRECT" ;;
            *)         _sub_rule="  - IP-CIDR,$SUB_HOST/32,DIRECT,no-resolve" ;;
        esac
        if ! awk -v r="$_sub_rule" '{print} $0 == "  - RULE-SET,geosite-private,DIRECT" {print r}' "$RUNTIME_CFG" > "$RUNTIME_CFG.tmp.$$"; then
            rm -f "$RUNTIME_CFG.tmp.$$"
            return 1
        fi
        mv -f "$RUNTIME_CFG.tmp.$$" "$RUNTIME_CFG"
    fi
}

render_hybrid_cfg() {
    render_mh_cfg || return 1
    awk '
    BEGIN { skip_vid = 0 }
    $0 == "proxy-groups:" {
        print "proxies:"
        print "  - name: DIRECT-Z2"
        print "    type: direct"
        print "    udp: true"
        print "    routing-mark: 268435456"
        print ""
    }
    $0 == "  - name: \"📺 Видео\"" { skip_vid = 1; next }
    skip_vid == 1 {
        if ($0 ~ /^  - name:/ || $0 ~ /^[^ ]/) { skip_vid = 0 }
        else { next }
    }
    {
        if ($0 == "  - RULE-SET,youtube,📺 Видео") $0 = "  - RULE-SET,youtube,DIRECT-Z2"
        else if ($0 == "  - RULE-SET,twitch,📺 Видео") $0 = "  - RULE-SET,twitch,DIRECT-Z2"
        else if ($0 == "  - RULE-SET,discord,🌍 Мир") $0 = "  - RULE-SET,discord,DIRECT-Z2"
        print
    }
    $0 ~ /^  - IP-CIDR,128\.116\.0\.0\/17,/ {
        print "  - AND,((NETWORK,udp),(DST-PORT,19294-19344)),DIRECT-Z2"
        print "  - AND,((NETWORK,udp),(DST-PORT,50000-65535)),DIRECT-Z2"
    }
    ' "$RUNTIME_CFG" > "$HYBRID_CFG"
    if ! grep -q 'RULE-SET,youtube,DIRECT-Z2' "$HYBRID_CFG" || ! grep -q 'RULE-SET,twitch,DIRECT-Z2' "$HYBRID_CFG" || ! grep -q 'RULE-SET,discord,DIRECT-Z2' "$HYBRID_CFG"; then
        echo "[ERR] Failed to render Hybrid rules from $TPL"
        return 1
    fi
}

kill_pidfile() {
    _pf="$1"
    [ -f "$_pf" ] || return 0
    IFS= read -r _p < "$_pf" 2>/dev/null
    rm -f "$_pf"
    [ -n "$_p" ] || return 0
    kill "$_p" 2>/dev/null || return 0
    sleep 0.2 2>/dev/null || true
    kill -0 "$_p" 2>/dev/null && kill -9 "$_p" 2>/dev/null || true
}

stop_wd() {
    kill_pidfile "$WD_PID"
}

start_wd() {
    [ "$WATCHDOG" = 1 ] || return 0
    wd_running && return 0
    if command -v setsid >/dev/null 2>&1; then
        setsid sh "$MODDIR/scripts/watchdog.sh" >/dev/null 2>&1 </dev/null &
    else
        nohup sh "$MODDIR/scripts/watchdog.sh" >/dev/null 2>&1 </dev/null &
    fi
    _wpid=$!
    echo "$_wpid" > "$WD_PID"
    escape_cgroup "$_wpid"
}

kill_proc() {
    _pf="$1"; _name="$2"
    if [ -f "$_pf" ]; then
        IFS= read -r _p < "$_pf" 2>/dev/null
        [ -n "$_p" ] && kill "$_p" 2>/dev/null
        rm -f "$_pf"
    fi
    for _p in $(pidof "$_name" 2>/dev/null); do kill "$_p" 2>/dev/null; done
    pidof "$_name" >/dev/null 2>&1 || return 0
    sleep 1
    for _p in $(pidof "$_name" 2>/dev/null); do kill -9 "$_p" 2>/dev/null; done
}

stop_mh() {
    sh "$FW" tether-stop >/dev/null 2>&1 || true
    kill_proc "$MH_PID" mihomo
}

stop_z2() {
    if [ "$1" != "--keep-nw" ]; then
        kill_pidfile "$NW_PID"
    fi
    sh "$FW" stop >/dev/null 2>&1 || true
    kill_proc "$Z2_PID" nfqws2
}

start_nw() {
    [ "$AUTO_NET" = 1 ] || return 0
    if ! alive_pid "$NW_PID"; then
        if command -v setsid >/dev/null 2>&1; then
            setsid sh "$MODDIR/scripts/netwatch.sh" >/dev/null 2>&1 </dev/null &
        else
            nohup sh "$MODDIR/scripts/netwatch.sh" >/dev/null 2>&1 </dev/null &
        fi
        _npid=$!
        echo "$_npid" > "$NW_PID"
        escape_cgroup "$_npid"
    fi
}

restart_active_z2() {
    if [ "$ENGINE_MODE" = "hybrid" ]; then start_hybrid "$@"
    elif z2_running; then start_z2 "$@"
    fi
}

stop_all() {
    stop_wd
    set_conf ENGINE_MODE none 0
    ENGINE_MODE=none
    stop_mh
    stop_z2
    echo "[OK] All engines stopped."
}

wait_mh_up() {
    _mp="$1"
    _w=0
    while [ "$_w" -lt 10 ]; do
        kill -0 "$_mp" 2>/dev/null || return 1
        sleep 0.2 2>/dev/null || { sleep 1; break; }
        _w=$((_w + 1))
    done
    kill -0 "$_mp" 2>/dev/null
}

start_mh() {
    FROM_WD=0
    [ "$1" = "--from-wd" ] && FROM_WD=1
    [ "$FROM_WD" = 0 ] && stop_wd
    stop_z2
    stop_mh
    set_conf ENGINE_MODE none 0
    ENGINE_MODE=none
    rotate_log "$MH_LOG" 262144
    render_mh_cfg || return 1
    echo "Checking Mihomo config..."
    if ! "$MH_BIN" -t -d "$CFG_DIR" -f "$RUNTIME_CFG" >"$MH_LOG" 2>&1; then
        echo "[ERR] Mihomo config check failed:"
        cat "$MH_LOG"
        return 1
    fi
    VER=$("$MH_BIN" -v 2>/dev/null | head -n 1 | grep -oE 'v[0-9]+\.[0-9]+\.[0-9]+' | head -n 1)
    echo "Starting Mihomo ${VER:-v1.19.34} (TUN system + GSO)..."
    : > "$MH_LOG"
    nohup "$MH_BIN" -d "$CFG_DIR" -f "$RUNTIME_CFG" >>"$MH_LOG" 2>&1 </dev/null &
    _pid=$!
    echo "$_pid" > "$MH_PID"
    escape_cgroup "$_pid"
    if wait_mh_up "$_pid"; then
        sh "$FW" tether-start >/dev/null 2>&1 || true
        set_conf ENGINE_MODE mihomo 0
        ENGINE_MODE=mihomo
        start_wd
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

start_z2_core() {
    [ -x "$Z2_BIN" ] || { echo "[ERR] nfqws2 binary missing"; return 1; }
    resolve_preset
    PRESET_PATH="$Z2_DIR/presets/$ACTIVE_PRESET"
    [ -f "$PRESET_PATH" ] || { echo "[ERR] Preset not found: $ACTIVE_PRESET"; return 1; }

    ARGFILE="$RUN_DIR/nfqws2.args"
    preset_argv "$PRESET_PATH" > "$ARGFILE"
    set -- --qnum="$QNUM" --fwmark="$FWMARK" --uid="$NFQWS_UID" --lua-gc=60 --ctrack-timeouts=60:300:60:60
    n_opts=0
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        set -- "$@" "$line"
        n_opts=$((n_opts + 1))
    done < "$ARGFILE"
    [ "$n_opts" -gt 0 ] || { echo "[ERR] Empty preset: $ACTIVE_PRESET"; return 1; }

    if ! (cd "$Z2_DIR" && "$Z2_BIN" --dry-run "$@") > "$RUN_DIR/dryrun.log" 2>&1; then
        echo "[ERR] Dry-run failed for $ACTIVE_PRESET:"
        tail -n 5 "$RUN_DIR/dryrun.log"
        return 1
    fi

    OUT_TARGET="/dev/null"
    if [ "$LOG_ENABLED" = 1 ]; then
        rotate_log "$Z2_LOG" 262144
        OUT_TARGET="$Z2_LOG"
    fi
    rm -f "$Z2_PID"
    (cd "$Z2_DIR" && "$Z2_BIN" --daemon --pidfile="$Z2_PID" "$@") >> "$OUT_TARGET" 2>&1

    n=0
    while [ "$n" -lt 30 ]; do
        [ -f "$Z2_PID" ] && kill -0 "$(cat "$Z2_PID" 2>/dev/null)" 2>/dev/null && break
        n=$((n + 1))
        sleep 0.1 2>/dev/null || sleep 1
    done
    z2_running || { echo "[ERR] nfqws2 failed to start"; return 1; }
    escape_cgroup "$(cat "$Z2_PID" 2>/dev/null || pidof nfqws2)"

    if ! sh "$FW" start; then
        stop_z2
        echo "[ERR] Firewall setup failed"
        return 1
    fi
    return 0
}

start_z2() {
    NO_NW=0
    FROM_NW=0
    FROM_WD=0
    for a in "$@"; do
        [ "$a" = "--no-netwatch" ] && NO_NW=1
        [ "$a" = "--from-netwatch" ] && FROM_NW=1
        [ "$a" = "--from-wd" ] && FROM_WD=1
    done
    [ "$FROM_WD" = 0 ] && [ "$FROM_NW" = 0 ] && stop_wd
    stop_mh
    if [ "$FROM_NW" = 1 ]; then
        stop_z2 --keep-nw
    else
        stop_z2
    fi
    set_conf ENGINE_MODE none 0
    ENGINE_MODE=none

    start_z2_core || return 1

    if [ "$Z2_DOH" = 1 ] && [ -f "$DNS_TPL" ]; then
        rotate_log "$MH_LOG" 262144
        : > "$MH_LOG"
        nohup "$MH_BIN" -d "$CFG_DIR" -f "$DNS_TPL" >>"$MH_LOG" 2>&1 </dev/null &
        _dpid=$!
        echo "$_dpid" > "$MH_PID"
        escape_cgroup "$_dpid"
        if wait_mh_up "$_dpid"; then
            if ! sh "$FW" dns-start >/dev/null 2>&1; then
                sh "$FW" dns-stop >/dev/null 2>&1 || true
                stop_mh
                echo "[WARN] DoH NAT redirect failed"
            fi
        else
            rm -f "$MH_PID"
            echo "[WARN] Mihomo DoH DNS failed to start"
        fi
    fi

    set_conf ENGINE_MODE zapret2 0
    ENGINE_MODE=zapret2
    _ACTUAL_DOH=0
    [ "$Z2_DOH" = 1 ] && alive_pid "$MH_PID" mihomo && _ACTUAL_DOH=1
    [ "$NO_NW" = 0 ] && start_wd
    echo "[OK] Zapret2 RUNNING (PID $(cat "$Z2_PID" 2>/dev/null), $NET_TYPE: $ACTIVE_PRESET, DoH=$_ACTUAL_DOH)"
    [ "$NO_NW" = 0 ] && [ "$FROM_NW" = 0 ] && start_nw
}

start_hybrid() {
    FROM_WD=0
    FROM_NW=0
    for a in "$@"; do
        [ "$a" = "--from-wd" ] && FROM_WD=1
        [ "$a" = "--from-netwatch" ] && FROM_NW=1
    done
    [ "$FROM_WD" = 0 ] && [ "$FROM_NW" = 0 ] && stop_wd
    stop_mh
    if [ "$FROM_NW" = 1 ]; then
        stop_z2 --keep-nw
    else
        stop_z2
    fi
    set_conf ENGINE_MODE none 0
    ENGINE_MODE=none
    rotate_log "$MH_LOG" 262144
    render_hybrid_cfg || return 1
    if ! "$MH_BIN" -t -d "$CFG_DIR" -f "$HYBRID_CFG" >"$MH_LOG" 2>&1; then
        echo "[ERR] Hybrid Mihomo config check failed:"
        cat "$MH_LOG"
        return 1
    fi
    start_z2_core || return 1
    : > "$MH_LOG"
    nohup "$MH_BIN" -d "$CFG_DIR" -f "$HYBRID_CFG" >>"$MH_LOG" 2>&1 </dev/null &
    _pid=$!
    echo "$_pid" > "$MH_PID"
    escape_cgroup "$_pid"
    if wait_mh_up "$_pid"; then
        sh "$FW" tether-start >/dev/null 2>&1 || true
        set_conf ENGINE_MODE hybrid 0
        ENGINE_MODE=hybrid
        start_wd
        [ "$FROM_NW" = 0 ] && start_nw
        echo "[OK] Hybrid RUNNING (MH=$_pid + Z2=$(cat "$Z2_PID" 2>/dev/null), $NET_TYPE: $ACTIVE_PRESET)"
    else
        echo "[ERR] Hybrid Mihomo exited early:"
        tail -n 20 "$MH_LOG"
        stop_z2
        rm -f "$MH_PID"
        return 1
    fi
}

case "$1" in
    mihomo|start)
        shift
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        [ -f "$CONF" ] && . "$CONF"
        if [ "$1" = "--from-wd" ] && [ "$ENGINE_MODE" != "mihomo" ]; then exit 0; fi
        start_mh "$@"
        ;;
    zapret2)
        shift
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        [ -f "$CONF" ] && . "$CONF"
        for _a in "$@"; do
            if [ "$_a" = "--from-wd" ] || [ "$_a" = "--from-netwatch" ]; then
                [ "$ENGINE_MODE" != "zapret2" ] && exit 0
            fi
        done
        start_z2 "$@"
        ;;
    hybrid)
        shift
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        [ -f "$CONF" ] && . "$CONF"
        for _a in "$@"; do
            if [ "$_a" = "--from-wd" ] || [ "$_a" = "--from-netwatch" ]; then
                [ "$ENGINE_MODE" != "hybrid" ] && exit 0
            fi
        done
        start_hybrid "$@"
        ;;
    stop)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        stop_all
        ;;
    status)
        resolve_preset
        WD_STR="Off"
        wd_running && WD_STR="On"
        MOD_VER=$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null)
        MOD_VER="${MOD_VER:-v2.2}"
        _DOH_STR="$Z2_DOH"
        if [ "$ENGINE_MODE" = "hybrid" ] && mh_running && z2_running; then
            echo "HYBRID (MH=$(cat "$MH_PID" 2>/dev/null || pidof mihomo) Z2=$(cat "$Z2_PID" 2>/dev/null || pidof nfqws2)) | Boot: $BOOT_MODE | Net: $NET_TYPE | Preset: $ACTIVE_PRESET | WD: $WD_STR | Ver: $MOD_VER"
        elif mh_running && [ "$ENGINE_MODE" != "zapret2" ]; then
            echo "MIHOMO (PID $(cat "$MH_PID" 2>/dev/null || pidof mihomo)) | Boot: $BOOT_MODE | Net: $NET_TYPE | WD: $WD_STR | Ver: $MOD_VER"
        elif z2_running; then
            [ "$Z2_DOH" = 1 ] && ! alive_pid "$MH_PID" mihomo && _DOH_STR="0"
            echo "ZAPRET2 (PID $(cat "$Z2_PID" 2>/dev/null || pidof nfqws2)) | Boot: $BOOT_MODE | Net: $NET_TYPE | Preset: $ACTIVE_PRESET | DoH: $_DOH_STR | WD: $WD_STR | Ver: $MOD_VER"
        else
            echo "STOPPED | Boot: $BOOT_MODE | Net: $NET_TYPE | Preset: $ACTIVE_PRESET | DoH: $Z2_DOH | WD: $WD_STR | Ver: $MOD_VER"
        fi
        ;;
    sub-clear)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        rm -f "$SUB_FILE"
        if [ ! -s "$NODES_FILE" ]; then
            if [ "$ENGINE_MODE" = "hybrid" ]; then
                echo "[OK] Подписка удалена (переключаюсь на Zapret2 — нет нод для Mihomo)"
                start_z2
                exit 0
            elif mh_running && [ "$ENGINE_MODE" != "zapret2" ]; then
                stop_all >/dev/null 2>&1 || true
                echo "[OK] Подписка удалена (Mihomo остановлен — добавьте подписку или ноду)"
                exit 0
            fi
        fi
        echo "[OK] Подписка удалена"
        if [ "$ENGINE_MODE" = "hybrid" ]; then start_hybrid
        elif mh_running && [ "$ENGINE_MODE" != "zapret2" ]; then start_mh
        fi
        ;;
    sub)
        if [ -z "$2" ]; then
            [ -f "$SUB_FILE" ] && cat "$SUB_FILE" 2>/dev/null || echo ""
            exit 0
        fi
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        NEW_URL=$(printf '%s' "$2" | tr -d '\r\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
        case "$NEW_URL" in
            http://*|https://*) ;;
            *) echo "[ERR] URL must start with http:// or https://"; exit 1 ;;
        esac
        OLD_URL=$(cat "$SUB_FILE" 2>/dev/null)
        printf '%s\n' "$NEW_URL" > "$SUB_FILE"
        if ! render_mh_cfg || ! "$MH_BIN" -t -d "$CFG_DIR" -f "$RUNTIME_CFG" >"$MH_LOG" 2>&1; then
            echo "[ERR] Config validation failed, reverting subscription!"
            if [ -n "$OLD_URL" ]; then
                printf '%s\n' "$OLD_URL" > "$SUB_FILE" && render_mh_cfg >/dev/null 2>&1
            else
                rm -f "$SUB_FILE"
            fi
            cat "$MH_LOG"
            exit 1
        fi
        echo "[OK] Subscription saved to $SUB_FILE"
        if [ "$ENGINE_MODE" = "hybrid" ]; then start_hybrid
        elif mh_running && [ "$ENGINE_MODE" != "zapret2" ]; then start_mh
        fi
        ;;
    nodes-read)
        [ -f "$NODES_FILE" ] && tr -d '\r' < "$NODES_FILE" 2>/dev/null || true
        ;;
    nodes-save)
        B64="$2"
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        TMP_N="$RUN_DIR/nodes.tmp.$$"
        if [ -n "$B64" ]; then
            if command -v base64 >/dev/null 2>&1; then
                printf '%s' "$B64" | base64 -d 2>/dev/null | tr -d '\r' > "$TMP_N"
            else
                _bb=$(find_busybox || true)
                [ -n "$_bb" ] || { rm -f "$TMP_N"; echo "[ERR] base64 не найден"; exit 1; }
                printf '%s' "$B64" | "$_bb" base64 -d 2>/dev/null | tr -d '\r' > "$TMP_N"
            fi
        else
            : > "$TMP_N"
        fi
        _bad_line=""
        while IFS= read -r _nl || [ -n "$_nl" ]; do
            _nl=$(printf '%s' "$_nl" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
            [ -n "$_nl" ] || continue
            case "$_nl" in
                \#*) continue ;;
                vless://*|vmess://*|trojan://*|ss://*|ssr://*|hy2://*|hysteria2://*|hysteria://*|tuic://*|socks5://*|http://*|wireguard://*) ;;
                *) _bad_line="$_nl"; break ;;
            esac
        done < "$TMP_N"
        if [ -n "$_bad_line" ]; then
            rm -f "$TMP_N"
            echo "[ERR] Некорректная ссылка ноды: $_bad_line"
            exit 1
        fi
        grep -E '^(vless|vmess|trojan|ss|ssr|hy2|hysteria2|hysteria|tuic|socks5|http|wireguard)://' "$TMP_N" > "$TMP_N.clean" 2>/dev/null || : > "$TMP_N.clean"
        rm -f "$TMP_N"
        if [ ! -s "$TMP_N.clean" ] && [ ! -s "$SUB_FILE" ]; then
            rm -f "$TMP_N.clean" "$NODES_FILE" "$NODES_CFG"
            if [ "$ENGINE_MODE" = "hybrid" ]; then
                echo "[OK] Все ноды удалены (переключаюсь на Zapret2 — нет подписки)"
                start_z2
                exit 0
            elif mh_running && [ "$ENGINE_MODE" != "zapret2" ]; then
                stop_all >/dev/null 2>&1 || true
                echo "[OK] Все ноды удалены (Mihomo остановлен — добавьте подписку или ноду)"
                exit 0
            fi
            echo "[OK] Все ноды удалены"
            exit 0
        fi
        OLD_N="$RUN_DIR/nodes.bak.$$"
        [ -f "$NODES_FILE" ] && cp -f "$NODES_FILE" "$OLD_N" || : > "$OLD_N"
        if [ -s "$TMP_N.clean" ]; then
            mv -f "$TMP_N.clean" "$NODES_FILE"
        else
            rm -f "$TMP_N.clean" "$NODES_FILE"
        fi
        if ! render_mh_cfg || ! "$MH_BIN" -t -d "$CFG_DIR" -f "$RUNTIME_CFG" >"$MH_LOG" 2>&1; then
            echo "[ERR] Ошибка в ссылке ноды, откат изменений!"
            if [ -s "$OLD_N" ]; then mv -f "$OLD_N" "$NODES_FILE"; else rm -f "$OLD_N" "$NODES_FILE"; fi
            render_mh_cfg >/dev/null 2>&1 || true
            tail -n 10 "$MH_LOG"
            exit 1
        fi
        rm -f "$OLD_N"
        _ncnt=0
        [ -s "$NODES_FILE" ] && _ncnt=$(wc -l < "$NODES_FILE" 2>/dev/null || echo 0)
        echo "[OK] Сохранено нод: $_ncnt"
        if [ "$ENGINE_MODE" = "hybrid" ]; then start_hybrid
        elif mh_running && [ "$ENGINE_MODE" != "zapret2" ]; then start_mh
        fi
        ;;
    reload-sub)
        if ! mh_running || [ "$ENGINE_MODE" = "zapret2" ]; then
            echo "[ERR] Mihomo не запущен"
            exit 1
        fi
        if command -v curl >/dev/null 2>&1; then
            curl -fsS -X PUT "http://127.0.0.1:9090/providers/proxies/main-sub" >/dev/null 2>&1 && { echo "[OK] Узлы подписки обновлены"; exit 0; }
        fi
        _bb=$(find_busybox || true)
        if [ -n "$_bb" ]; then
            _resp=$( (printf 'PUT /providers/proxies/main-sub HTTP/1.1\r\nHost: 127.0.0.1:9090\r\nContent-Length: 0\r\nConnection: close\r\n\r\n'; sleep 2) | "$_bb" nc 127.0.0.1 9090 2>/dev/null )
            if printf '%s' "$_resp" | grep -qE 'HTTP/1\.[01] 20[04]'; then
                echo "[OK] Узлы подписки обновлены"
                exit 0
            fi
        fi
        echo "[ERR] Не удалось обновить узлы (API 127.0.0.1:9090 недоступен)"
        exit 1
        ;;
    open-ui)
        if ! mh_running || [ "$ENGINE_MODE" = "zapret2" ]; then
            echo "[ERR] Сначала запустите Mihomo или Гибрид"
            exit 1
        fi
        if am start --user 0 -a android.intent.action.VIEW -d "http://localhost:9090/ui/" >/dev/null 2>&1 \
            || cmd activity start-activity --user 0 -a android.intent.action.VIEW -d "http://localhost:9090/ui/" >/dev/null 2>&1 \
            || am start -a android.intent.action.VIEW -d "http://localhost:9090/ui/" >/dev/null 2>&1; then
            echo "[OK] Открываю панель Zashboard: http://localhost:9090/ui/"
        else
            echo "[ERR] Не удалось открыть браузер. Откройте вручную: http://localhost:9090/ui/"
            exit 1
        fi
        ;;
    diag)
        DIAG_OUT="/sdcard/Download/netbypass_diag.txt"
        MOD_VER=$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null)
        _diag_dump() {
            echo "=== NetBypass KSU ${MOD_VER:-v2.2} Diagnostics ($(date)) ==="
            echo "Device: $(getprop ro.product.manufacturer) $(getprop ro.product.model) | Android $(getprop ro.build.version.release) | $(uname -r) ($(uname -m))"
            echo "Status: $(sh "$0" status 2>&1)"
            echo "Sub saved: $([ -s "$SUB_FILE" ] && echo YES || echo NO)"
            echo "--- ip rule (5000/5100) ---"
            ip rule show 2>/dev/null | grep -E "5000:|5100:" || true
            ip -6 rule show 2>/dev/null | grep -E "5000:|5100:" || true
            echo "--- mangle ZAPRET2_POST ---"
            iptables -w 2 -t mangle -L ZAPRET2_POST -v -n 2>/dev/null || true
            echo "--- nat Z2_DNS / MH_TETHER_DNS ---"
            iptables -w 2 -t nat -S Z2_DNS 2>/dev/null || true
            iptables -w 2 -t nat -S MH_TETHER_DNS 2>/dev/null || true
            echo "--- mihomo.log (last 15) ---"
            tail -n 15 "$MH_LOG" 2>/dev/null || true
            echo "--- zapret2.log (last 15) ---"
            tail -n 15 "$Z2_LOG" 2>/dev/null || true
            echo "--- watchdog.log (last 10) ---"
            tail -n 10 "$RUN_DIR/watchdog.log" 2>/dev/null || true
        }
        if ! _diag_dump > "$DIAG_OUT" 2>&1; then
            DIAG_OUT="$RUN_DIR/diag.txt"
            _diag_dump > "$DIAG_OUT" 2>&1 || true
        fi
        echo "[OK] Отчёт сохранён: $DIAG_OUT"
        cat "$DIAG_OUT"
        ;;
    preset-temp)
        NEW_P="$2"
        case "$NEW_P" in ""|*/*|*..*|.*) exit 1 ;; esac
        [ -f "$Z2_DIR/presets/$NEW_P" ] || exit 1
        acquire_lock || exit 1
        AUTO_NET=0
        ACTIVE_PRESET="$NEW_P"
        kill_proc "$Z2_PID" nfqws2
        start_z2_core
        ;;
    preset-bench)
        NEW_P="$2"
        case "$NEW_P" in ""|*/*|*..*|.*) exit 1 ;; esac
        [ -f "$Z2_DIR/presets/$NEW_P" ] || exit 1
        acquire_lock || exit 1
        if [ -f "$Z2_PID" ]; then
            IFS= read -r _zp < "$Z2_PID" 2>/dev/null
            [ -n "$_zp" ] && kill -9 "$_zp" 2>/dev/null
            rm -f "$Z2_PID"
        fi
        for _zp in $(pidof nfqws2 2>/dev/null); do kill -9 "$_zp" 2>/dev/null; done
        PRESET_PATH="$Z2_DIR/presets/$NEW_P"
        ARGFILE="$RUN_DIR/nfqws2.args"
        preset_argv "$PRESET_PATH" > "$ARGFILE"
        set -- --qnum="$QNUM" --fwmark="$FWMARK" --uid="$NFQWS_UID" --lua-gc=60 --ctrack-timeouts=60:300:60:60
        n_opts=0
        while IFS= read -r line; do
            [ -n "$line" ] || continue
            set -- "$@" "$line"
            n_opts=$((n_opts + 1))
        done < "$ARGFILE"
        [ "$n_opts" -gt 0 ] || exit 1
        OUT_TARGET="/dev/null"
        [ "$LOG_ENABLED" = 1 ] && OUT_TARGET="$Z2_LOG"
        (cd "$Z2_DIR" && "$Z2_BIN" --daemon --pidfile="$Z2_PID" "$@") >> "$OUT_TARGET" 2>&1
        _bw=0
        while [ "$_bw" -lt 15 ]; do
            [ -f "$Z2_PID" ] && kill -0 "$(cat "$Z2_PID" 2>/dev/null)" 2>/dev/null && break
            _bw=$((_bw + 1))
            sleep 0.1 2>/dev/null || sleep 1
        done
        z2_running || exit 1
        escape_cgroup "$(cat "$Z2_PID" 2>/dev/null || pidof nfqws2)"
        ;;
    ui-state)
        echo "STATUS=$(sh "$0" status 2>&1)"
        _sub=""
        [ -f "$SUB_FILE" ] && _sub=$(tr -d '\r\n' < "$SUB_FILE" 2>/dev/null)
        echo "SUB=$_sub"
        _ncnt=0
        [ -s "$NODES_FILE" ] && _ncnt=$(grep -c '://' "$NODES_FILE" 2>/dev/null || echo 0)
        echo "NODES_CNT=$_ncnt"
        echo "AUTO_NET=$AUTO_NET"
        echo "WIFI_PRESET=$WIFI_PRESET"
        echo "MOBILE_PRESET=$MOBILE_PRESET"
        echo "Z2_DOH=$Z2_DOH"
        echo "WATCHDOG=$WATCHDOG"
        if alive_pid "$TEST_PID"; then
            echo "TEST_STATE=RUNNING"
        else
            echo "TEST_STATE=IDLE"
        fi
        echo "===PRESETS==="
        for _pf in "$Z2_DIR/presets"/*.txt; do
            [ -f "$_pf" ] && echo "${_pf##*/}"
        done
        echo "===TESTLOG==="
        tail -n 90 "$TEST_LOG" 2>/dev/null || true
        ;;
    preset-quiet)
        NEW_P="$2"
        [ -n "$NEW_P" ] && [ -f "$Z2_DIR/presets/$NEW_P" ] || exit 1
        acquire_lock || exit 1
        set_conf ACTIVE_PRESET "$NEW_P" 1
        ;;
    preset-read)
        NEW_P="$2"
        case "$NEW_P" in ""|*/*|*..*|.*) echo "[ERR] Invalid preset name"; exit 1 ;; esac
        [ -f "$Z2_DIR/presets/$NEW_P" ] || { echo "[ERR] Preset not found: $NEW_P"; exit 1; }
        tr -d '\r' < "$Z2_DIR/presets/$NEW_P"
        ;;
    preset-save)
        NEW_P=$(printf '%s' "$2" | tr -d '\r\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
        B64="$3"
        case "$NEW_P" in ""|*/*|*..*|.*) echo "[ERR] Некорректное имя файла"; exit 1 ;; esac
        case "$NEW_P" in *.txt) ;; *) NEW_P="${NEW_P}.txt" ;; esac
        [ -n "$B64" ] || { echo "[ERR] Пустой текст стратегии"; exit 1; }
        TMP_P="$RUN_DIR/custom_pre.tmp.$$"
        if command -v base64 >/dev/null 2>&1; then
            printf '%s' "$B64" | base64 -d 2>/dev/null | tr -d '\r' > "$TMP_P"
        else
            _bb=$(find_busybox || true)
            [ -n "$_bb" ] || { rm -f "$TMP_P"; echo "[ERR] base64 не найден"; exit 1; }
            printf '%s' "$B64" | "$_bb" base64 -d 2>/dev/null | tr -d '\r' > "$TMP_P"
        fi
        [ -s "$TMP_P" ] || { rm -f "$TMP_P"; echo "[ERR] Ошибка декодирования или пустой файл"; exit 1; }
        ARGFILE="$RUN_DIR/custom_dry.args.$$"
        preset_argv "$TMP_P" > "$ARGFILE"
        set -- --qnum="$QNUM" --fwmark="$FWMARK" --uid="$NFQWS_UID" --lua-gc=60 --ctrack-timeouts=60:300:60:60
        n_opts=0
        while IFS= read -r line; do
            [ -n "$line" ] || continue
            set -- "$@" "$line"
            n_opts=$((n_opts + 1))
        done < "$ARGFILE"
        rm -f "$ARGFILE"
        if [ "$n_opts" -eq 0 ]; then
            rm -f "$TMP_P"
            echo "[ERR] В стратегии нет рабочих аргументов (--filter-*, --lua-desync=...)"
            exit 1
        fi
        if ! (cd "$Z2_DIR" && "$Z2_BIN" --dry-run "$@") > "$RUN_DIR/custom_dry.log.$$" 2>&1; then
            echo "[ERR] Проверка nfqws2 --dry-run не пройдена:"
            tail -n 8 "$RUN_DIR/custom_dry.log.$$"
            rm -f "$TMP_P" "$RUN_DIR/custom_dry.log.$$"
            exit 1
        fi
        rm -f "$RUN_DIR/custom_dry.log.$$"
        mv -f "$TMP_P" "$Z2_DIR/presets/$NEW_P"
        chmod 644 "$Z2_DIR/presets/$NEW_P" 2>/dev/null || true
        echo "[OK] Стратегия проверена и сохранена: $NEW_P"
        ;;
    preset)
        NEW_P="$2"
        case "$NEW_P" in ""|*/*|*..*|.*) echo "Usage: $0 preset <name.txt>"; exit 1 ;; esac
        [ -f "$Z2_DIR/presets/$NEW_P" ] || { echo "[ERR] Preset not found: $NEW_P"; exit 1; }
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        set_conf ACTIVE_PRESET "$NEW_P" 1
        if [ "$AUTO_NET" = 1 ]; then
            if wifi_active; then
                set_conf WIFI_PRESET "$NEW_P" 1
                WIFI_PRESET="$NEW_P"
            else
                set_conf MOBILE_PRESET "$NEW_P" 1
                MOBILE_PRESET="$NEW_P"
            fi
        fi
        ACTIVE_PRESET="$NEW_P"
        echo "[OK] Preset set to: $NEW_P"
        restart_active_z2 "$3"
        ;;
    netpreset-quiet)
        TARGET="$2"; NEW_P="$3"
        case "$NEW_P" in ""|*/*|*..*|.*) exit 1 ;; esac
        [ -f "$Z2_DIR/presets/$NEW_P" ] || exit 1
        acquire_lock || exit 1
        case "$TARGET" in
            wifi)   set_conf WIFI_PRESET "$NEW_P" 1 ;;
            mobile) set_conf MOBILE_PRESET "$NEW_P" 1 ;;
        esac
        ;;
    netpreset)
        TARGET="$2"; NEW_P="$3"
        case "$NEW_P" in ""|*/*|*..*|.*) echo "Usage: $0 netpreset {wifi|mobile} <name.txt>"; exit 1 ;; esac
        [ -f "$Z2_DIR/presets/$NEW_P" ] || { echo "[ERR] Preset not found: $NEW_P"; exit 1; }
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        case "$TARGET" in
            wifi)   set_conf WIFI_PRESET "$NEW_P" 1; WIFI_PRESET="$NEW_P"; echo "[OK] Wi-Fi preset: $NEW_P" ;;
            mobile) set_conf MOBILE_PRESET "$NEW_P" 1; MOBILE_PRESET="$NEW_P"; echo "[OK] Mobile preset: $NEW_P" ;;
            *) echo "Usage: $0 netpreset {wifi|mobile} <name.txt>"; exit 1 ;;
        esac
        restart_active_z2
        ;;
    netpreset-both)
        W_P="$2"; M_P="$3"
        case "$W_P" in ""|*/*|*..*|.*) echo "Usage: $0 netpreset-both <wifi.txt> <mobile.txt>"; exit 1 ;; esac
        case "$M_P" in ""|*/*|*..*|.*) echo "Usage: $0 netpreset-both <wifi.txt> <mobile.txt>"; exit 1 ;; esac
        [ -f "$Z2_DIR/presets/$W_P" ] || { echo "[ERR] Wi-Fi preset not found: $W_P"; exit 1; }
        [ -f "$Z2_DIR/presets/$M_P" ] || { echo "[ERR] Mobile preset not found: $M_P"; exit 1; }
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        set_conf WIFI_PRESET "$W_P" 1
        set_conf MOBILE_PRESET "$M_P" 1
        WIFI_PRESET="$W_P"
        MOBILE_PRESET="$M_P"
        echo "[OK] Wi-Fi: $W_P | Mobile: $M_P"
        restart_active_z2
        ;;
    autonet)
        case "$2" in
            0|1)
                acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
                set_conf AUTO_NET "$2" 0
                AUTO_NET="$2"
                echo "[OK] AUTO_NET=$2"
                if [ "$2" = 1 ] && [ "$ENGINE_MODE" != "none" ]; then start_nw; fi
                ;;
            *) echo "Usage: $0 autonet {0|1}"; exit 1 ;;
        esac
        ;;
    doh)
        case "$2" in
            0|1)
                acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
                set_conf Z2_DOH "$2" 0
                Z2_DOH="$2"
                echo "[OK] Z2_DOH=$2"
                if [ "$ENGINE_MODE" = "zapret2" ] && z2_running; then start_z2; fi
                ;;
            *) echo "Usage: $0 doh {0|1}"; exit 1 ;;
        esac
        ;;
    watchdog)
        case "$2" in
            0|1)
                acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
                set_conf WATCHDOG "$2" 0
                WATCHDOG="$2"
                echo "[OK] WATCHDOG=$2"
                if [ "$2" = 0 ]; then stop_wd; elif [ "$ENGINE_MODE" != "none" ]; then start_wd; fi
                ;;
            *) echo "Usage: $0 watchdog {0|1}"; exit 1 ;;
        esac
        ;;
    netconf)
        echo "AUTO_NET=$AUTO_NET"
        echo "WIFI_PRESET=$WIFI_PRESET"
        echo "MOBILE_PRESET=$MOBILE_PRESET"
        echo "Z2_DOH=$Z2_DOH"
        echo "WATCHDOG=$WATCHDOG"
        ;;
    boot)
        case "$2" in
            none|mihomo|zapret2|hybrid)
                acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
                set_conf BOOT_MODE "$2" 0
                echo "[OK] Автозапуск: $2"
                ;;
            *) echo "Usage: $0 boot {none|mihomo|zapret2|hybrid}"; exit 1 ;;
        esac
        ;;
    test)
        shift
        sh "$MODDIR/scripts/test_strategies.sh" "$@"
        ;;
    test-bg)
        shift
        if alive_pid "$TEST_PID" test_strategies.sh; then
            echo "[BUSY] Test already running (PID $(cat "$TEST_PID" 2>/dev/null))"
            exit 0
        fi
        : > "$TEST_LOG"
        if command -v setsid >/dev/null 2>&1; then
            setsid sh "$MODDIR/scripts/test_strategies.sh" "$@" >"$TEST_LOG" 2>&1 </dev/null &
        else
            nohup sh "$MODDIR/scripts/test_strategies.sh" "$@" >"$TEST_LOG" 2>&1 </dev/null &
        fi
        _tpid=$!
        echo "$_tpid" > "$TEST_PID"
        escape_cgroup "$_tpid"
        echo "[OK] Test started in background (PID $_tpid)"
        ;;
    test-stop)
        for _wp in $(ps -ef 2>/dev/null | awk '(/busybox wget/ || /curl -sS/) && !/awk/ {print $2}'); do kill -9 "$_wp" 2>/dev/null; done
        rm -f "$RUN_DIR"/wget.tmp.* "$RUN_DIR"/wbody.* "$RUN_DIR"/chk_*.* 2>/dev/null
        if [ -f "$TEST_PID" ]; then
            IFS= read -r _tp < "$TEST_PID" 2>/dev/null
            _was_alive=0
            if [ -n "$_tp" ] && kill -0 "$_tp" 2>/dev/null; then
                _was_alive=1
                kill -TERM "$_tp" 2>/dev/null
                _w=0
                while [ "$_w" -lt 30 ]; do
                    kill -0 "$_tp" 2>/dev/null || break
                    _w=$((_w + 1))
                    sleep 0.5 2>/dev/null || sleep 1
                done
                kill -9 "$_tp" 2>/dev/null
                for _wp in $(ps -ef 2>/dev/null | awk '(/busybox wget/ || /curl -sS/) && !/awk/ {print $2}'); do kill -9 "$_wp" 2>/dev/null; done
            fi
            rm -f "$TEST_PID"
            [ "$_was_alive" = 1 ] && echo "[OK] Test stopped (PID $_tp)" >> "$TEST_LOG"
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
        tail -n 90 "$TEST_LOG" 2>/dev/null
        ;;
    update)
        shift
        sh "$MODDIR/update.sh" "$@"
        ;;
    update-bg)
        shift
        UPD_PID="$RUN_DIR/update.pid"
        UPD_LOG="$RUN_DIR/update.log"
        if alive_pid "$UPD_PID" update.sh; then
            echo "[BUSY] Обновление уже выполняется (PID $(cat "$UPD_PID" 2>/dev/null))"
            exit 0
        fi
        : > "$UPD_LOG"
        if command -v setsid >/dev/null 2>&1; then
            setsid sh "$MODDIR/update.sh" "$@" >"$UPD_LOG" 2>&1 </dev/null &
        else
            nohup sh "$MODDIR/update.sh" "$@" >"$UPD_LOG" 2>&1 </dev/null &
        fi
        _upid=$!
        echo "$_upid" > "$UPD_PID"
        escape_cgroup "$_upid"
        echo "[OK] Обновление запущено в фоне (PID $_upid)"
        ;;
    update-status)
        UPD_PID="$RUN_DIR/update.pid"
        UPD_LOG="$RUN_DIR/update.log"
        if alive_pid "$UPD_PID" update.sh; then
            echo "RUNNING"
        else
            echo "IDLE"
        fi
        tail -n 60 "$UPD_LOG" 2>/dev/null || true
        ;;
    ""|toggle)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        if mh_running || z2_running; then
            stop_all
        else
            case "$BOOT_MODE" in
                hybrid)  start_hybrid ;;
                mihomo)  start_mh ;;
                zapret2) start_z2 ;;
                *)
                    if [ -s "$SUB_FILE" ] || [ -s "$NODES_FILE" ]; then
                        start_mh
                    else
                        start_z2
                    fi
                    ;;
            esac
        fi
        ;;
    *)
        echo "Usage: $0 {mihomo|zapret2|hybrid|stop|toggle|status|sub|preset|netpreset|autonet|doh|watchdog|boot|test|update}"
        exit 1
        ;;
esac
