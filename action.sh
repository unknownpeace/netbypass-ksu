#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}" 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR="."
CFG_DIR="$MODDIR/config"
CONF="$CFG_DIR/zapret2.conf"
TPL="$CFG_DIR/config.template.yaml"
DNS_TPL="$CFG_DIR/config.dns.yaml"
Z2_DIR="$MODDIR/zapret2"
FW="$MODDIR/scripts/firewall.sh"

MH_BIN="$MODDIR/bin/mihomo"
Z2_BIN="$MODDIR/bin/nfqws2"

RUN_DIR="/data/adb/netbypass_ksu"
RUNTIME_CFG="$RUN_DIR/config.yaml"
HYBRID_CFG="$RUN_DIR/config.hybrid.yaml"
SUB_FILE="$RUN_DIR/sub.url"
MH_PID="$RUN_DIR/mihomo.pid"
MH_LOG="$RUN_DIR/mihomo.log"
Z2_PID="$RUN_DIR/nfqws2.pid"
Z2_LOG="$RUN_DIR/zapret2.log"
NW_PID="$RUN_DIR/netwatch.pid"
WD_PID="$RUN_DIR/watchdog.pid"
TEST_PID="$RUN_DIR/test.pid"
TEST_LOG="$RUN_DIR/test.log"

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

escape_cgroup() {
    [ -n "$1" ] && [ -w /sys/fs/cgroup/cgroup.procs ] && echo "$1" > /sys/fs/cgroup/cgroup.procs 2>/dev/null || true
}

LOCK_DIR="$RUN_DIR/action.lock"
LOCK_HELD=0
acquire_lock() {
    _i=0
    while ! mkdir "$LOCK_DIR" 2>/dev/null; do
        _lpid=$(cat "$LOCK_DIR/pid" 2>/dev/null)
        if [ -n "$_lpid" ] && ! kill -0 "$_lpid" 2>/dev/null; then
            rm -rf "$LOCK_DIR" 2>/dev/null
            continue
        fi
        _i=$((_i + 1))
        [ "$_i" -ge 30 ] && rm -rf "$LOCK_DIR" 2>/dev/null && continue
        sleep 0.5 2>/dev/null || sleep 1
    done
    echo "$$" > "$LOCK_DIR/pid"
    LOCK_HELD=1
}
release_lock() {
    if [ "$LOCK_HELD" = 1 ]; then
        rm -rf "$LOCK_DIR" 2>/dev/null
        LOCK_HELD=0
    fi
}
trap 'release_lock' EXIT INT TERM

set_conf() {
    KEY="$1"; VAL="$2"; QUOTED="${3:-0}"
    if [ "$QUOTED" = 1 ]; then
        _ESC=$(printf '%s' "$VAL" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\$/\\$/g; s/`/\\`/g')
        LINE="$KEY=\"$_ESC\""
    else
        LINE="$KEY=$VAL"
    fi
    grep -v "^$KEY=" "$CONF" 2>/dev/null > "$CONF.tmp.$$" || : > "$CONF.tmp.$$"
    printf '%s\n' "$LINE" >> "$CONF.tmp.$$"
    mv -f "$CONF.tmp.$$" "$CONF"
}

mh_running() {
    [ -f "$MH_PID" ] && kill -0 "$(cat "$MH_PID" 2>/dev/null)" 2>/dev/null && return 0
    pidof mihomo >/dev/null 2>&1
}

z2_running() {
    [ -f "$Z2_PID" ] && kill -0 "$(cat "$Z2_PID" 2>/dev/null)" 2>/dev/null && return 0
    pidof nfqws2 >/dev/null 2>&1
}

wd_running() {
    [ -f "$WD_PID" ] && kill -0 "$(cat "$WD_PID" 2>/dev/null)" 2>/dev/null
}

wifi_active() {
    [ "$(cat /sys/class/net/wlan0/operstate 2>/dev/null)" = "up" ] && [ "$(cat /sys/class/net/wlan0/carrier 2>/dev/null)" = "1" ] && return 0
    ip route get 1.1.1.1 2>/dev/null | grep -q 'dev wlan0' && return 0
    return 1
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
    SUB_HOST=$(printf '%s' "$SUB_URL" | sed -nE 's|^https?://([^/:]*).*|\1|p')
    sed "s|__SUB_URL__|$ESC_URL|g" "$TPL" > "$RUNTIME_CFG"
    if [ -n "$SUB_HOST" ]; then
        case "$SUB_HOST" in
            *[!0-9.]*) _sub_rule="  - DOMAIN,$SUB_HOST,DIRECT" ;;
            *)         _sub_rule="  - IP-CIDR,$SUB_HOST/32,DIRECT,no-resolve" ;;
        esac
        awk -v r="$_sub_rule" '{print} $0 == "  - RULE-SET,geosite-private,DIRECT" {print r}' "$RUNTIME_CFG" > "$RUNTIME_CFG.tmp.$$" && mv -f "$RUNTIME_CFG.tmp.$$" "$RUNTIME_CFG"
    fi
}

render_hybrid_cfg() {
    render_mh_cfg || return 1
    awk '
    $0 == "proxy-groups:" {
        print "proxies:"
        print "  - name: DIRECT-Z2"
        print "    type: direct"
        print "    udp: true"
        print "    routing-mark: 268435456"
        print ""
    }
    { print }
    ' "$RUNTIME_CFG" | sed \
        -e 's|  - RULE-SET,youtube,📺 Видео|  - RULE-SET,youtube,DIRECT-Z2|' \
        -e 's|  - RULE-SET,twitch,📺 Видео|  - RULE-SET,twitch,DIRECT-Z2|' \
        -e 's|  - RULE-SET,discord,🌍 Мир|  - RULE-SET,discord,DIRECT-Z2|' \
        > "$HYBRID_CFG"
    if ! grep -q 'RULE-SET,youtube,DIRECT-Z2' "$HYBRID_CFG" || ! grep -q 'RULE-SET,twitch,DIRECT-Z2' "$HYBRID_CFG" || ! grep -q 'RULE-SET,discord,DIRECT-Z2' "$HYBRID_CFG"; then
        echo "[ERR] Failed to render Hybrid rules from $TPL"
        return 1
    fi
}

stop_wd() {
    if [ -f "$WD_PID" ]; then
        kill "$(cat "$WD_PID" 2>/dev/null)" 2>/dev/null
        rm -f "$WD_PID"
    fi
}

start_wd() {
    [ "$WATCHDOG" = 1 ] || return 0
    wd_running && return 0
    if command -v setsid >/dev/null 2>&1; then
        setsid sh "$MODDIR/scripts/watchdog.sh" >/dev/null 2>&1 </dev/null &
    else
        nohup sh "$MODDIR/scripts/watchdog.sh" >/dev/null 2>&1 </dev/null &
    fi
    escape_cgroup "$!"
}

stop_mh() {
    sh "$FW" tether-stop >/dev/null 2>&1 || true
    if [ -f "$MH_PID" ]; then
        kill "$(cat "$MH_PID" 2>/dev/null)" 2>/dev/null
        sleep 1
        kill -0 "$(cat "$MH_PID" 2>/dev/null)" 2>/dev/null && kill -9 "$(cat "$MH_PID" 2>/dev/null)" 2>/dev/null
        rm -f "$MH_PID"
    fi
    for p in $(pidof mihomo 2>/dev/null); do kill "$p" 2>/dev/null; done
    sleep 1
    for p in $(pidof mihomo 2>/dev/null); do kill -9 "$p" 2>/dev/null; done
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
    stop_wd
    set_conf ENGINE_MODE none 0
    ENGINE_MODE=none
    stop_mh
    stop_z2
    echo "[OK] All engines stopped."
}

start_mh() {
    FROM_WD=0
    [ "$1" = "--from-wd" ] && FROM_WD=1
    [ "$FROM_WD" = 0 ] && stop_wd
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
    echo "Starting Mihomo ${VER:-v1.19.34} (TUN system + GSO)..."
    nohup "$MH_BIN" -d "$CFG_DIR" -f "$RUNTIME_CFG" >"$MH_LOG" 2>&1 </dev/null &
    _pid=$!
    echo "$_pid" > "$MH_PID"
    escape_cgroup "$_pid"
    sleep 2
    if kill -0 "$_pid" 2>/dev/null; then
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
    set -- --qnum="$QNUM" --fwmark="$FWMARK" --uid="$NFQWS_UID"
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
    [ "$LOG_ENABLED" = 1 ] && OUT_TARGET="$Z2_LOG"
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

    start_z2_core || return 1

    if [ "$Z2_DOH" = 1 ] && [ -f "$DNS_TPL" ]; then
        nohup "$MH_BIN" -d "$CFG_DIR" -f "$DNS_TPL" >"$MH_LOG" 2>&1 </dev/null &
        _dpid=$!
        echo "$_dpid" > "$MH_PID"
        escape_cgroup "$_dpid"
        sleep 2
        if kill -0 "$_dpid" 2>/dev/null; then
            if ! sh "$FW" dns-start >/dev/null 2>&1; then
                sh "$FW" dns-stop >/dev/null 2>&1 || true
                echo "[WARN] DoH NAT redirect failed"
            fi
        else
            rm -f "$MH_PID"
            echo "[WARN] Mihomo DoH DNS failed to start"
        fi
    fi

    set_conf ENGINE_MODE zapret2 0
    ENGINE_MODE=zapret2
    [ "$NO_NW" = 0 ] && start_wd
    echo "[OK] Zapret2 RUNNING (PID $(cat "$Z2_PID" 2>/dev/null), $NET_TYPE: $ACTIVE_PRESET, DoH=$Z2_DOH)"
    if [ "$NO_NW" = 0 ] && [ "$FROM_NW" = 0 ] && [ "$AUTO_NET" = 1 ]; then
        if [ ! -f "$NW_PID" ] || ! kill -0 "$(cat "$NW_PID" 2>/dev/null)" 2>/dev/null; then
            nohup sh "$MODDIR/scripts/netwatch.sh" >/dev/null 2>&1 </dev/null &
            escape_cgroup "$!"
        fi
    fi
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
    render_hybrid_cfg || return 1
    if ! "$MH_BIN" -t -d "$CFG_DIR" -f "$HYBRID_CFG" >"$MH_LOG" 2>&1; then
        echo "[ERR] Hybrid Mihomo config check failed:"
        cat "$MH_LOG"
        return 1
    fi
    start_z2_core || return 1
    nohup "$MH_BIN" -d "$CFG_DIR" -f "$HYBRID_CFG" >"$MH_LOG" 2>&1 </dev/null &
    _pid=$!
    echo "$_pid" > "$MH_PID"
    escape_cgroup "$_pid"
    sleep 2
    if kill -0 "$_pid" 2>/dev/null; then
        sh "$FW" tether-start >/dev/null 2>&1 || true
        set_conf ENGINE_MODE hybrid 0
        ENGINE_MODE=hybrid
        start_wd
        if [ "$FROM_NW" = 0 ] && [ "$AUTO_NET" = 1 ]; then
            if [ ! -f "$NW_PID" ] || ! kill -0 "$(cat "$NW_PID" 2>/dev/null)" 2>/dev/null; then
                nohup sh "$MODDIR/scripts/netwatch.sh" >/dev/null 2>&1 </dev/null &
                escape_cgroup "$!"
            fi
        fi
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
        acquire_lock
        start_mh "$@"
        ;;
    zapret2)
        shift
        acquire_lock
        start_z2 "$@"
        ;;
    hybrid)
        shift
        acquire_lock
        start_hybrid "$@"
        ;;
    stop)
        acquire_lock
        stop_all
        ;;
    status)
        resolve_preset
        WD_STR="Off"
        wd_running && WD_STR="On"
        if [ "$ENGINE_MODE" = "hybrid" ] && mh_running && z2_running; then
            echo "HYBRID (MH=$(cat "$MH_PID" 2>/dev/null || pidof mihomo) Z2=$(cat "$Z2_PID" 2>/dev/null || pidof nfqws2)) | Boot: $BOOT_MODE | Net: $NET_TYPE | Preset: $ACTIVE_PRESET | WD: $WD_STR"
        elif mh_running && [ "$ENGINE_MODE" != "zapret2" ]; then
            echo "MIHOMO (PID $(cat "$MH_PID" 2>/dev/null || pidof mihomo)) | Boot: $BOOT_MODE | Net: $NET_TYPE | WD: $WD_STR"
        elif z2_running; then
            echo "ZAPRET2 (PID $(cat "$Z2_PID" 2>/dev/null || pidof nfqws2)) | Boot: $BOOT_MODE | Net: $NET_TYPE | Preset: $ACTIVE_PRESET | DoH: $Z2_DOH | WD: $WD_STR"
        else
            echo "STOPPED | Boot: $BOOT_MODE | Net: $NET_TYPE | Preset: $ACTIVE_PRESET | DoH: $Z2_DOH | WD: $WD_STR"
        fi
        ;;
    sub)
        if [ -z "$2" ]; then
            cat "$SUB_FILE" 2>/dev/null || echo ""
            exit 0
        fi
        acquire_lock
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
        for b in /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox /data/adb/magisk/busybox /data/adb/modules/busybox-ndk/system/bin/busybox "$(command -v busybox 2>/dev/null)"; do
            [ -n "$b" ] && [ -x "$b" ] || continue
            _resp=$( (printf 'PUT /providers/proxies/main-sub HTTP/1.1\r\nHost: 127.0.0.1:9090\r\nContent-Length: 0\r\nConnection: close\r\n\r\n'; sleep 2) | "$b" nc 127.0.0.1 9090 2>/dev/null )
            if printf '%s' "$_resp" | grep -qE 'HTTP/1\.[01] 20[04]'; then
                echo "[OK] Узлы подписки обновлены"
                exit 0
            fi
        done
        echo "[ERR] Не удалось обновить узлы (API 127.0.0.1:9090 недоступен)"
        exit 1
        ;;
    open-ui)
        if ! mh_running || [ "$ENGINE_MODE" = "zapret2" ]; then
            echo "[ERR] Сначала запустите Mihomo или Гибрид"
            exit 1
        fi
        if am start --user 0 -a android.intent.action.VIEW -d "http://127.0.0.1:9090/ui/" >/dev/null 2>&1 \
            || cmd activity start-activity --user 0 -a android.intent.action.VIEW -d "http://127.0.0.1:9090/ui/" >/dev/null 2>&1 \
            || am start -a android.intent.action.VIEW -d "http://127.0.0.1:9090/ui/" >/dev/null 2>&1; then
            echo "[OK] Открываю панель metacubexd: http://127.0.0.1:9090/ui/"
        else
            echo "[ERR] Не удалось открыть браузер. Откройте вручную: http://127.0.0.1:9090/ui/"
            exit 1
        fi
        ;;
    diag)
        DIAG_OUT="/sdcard/Download/netbypass_diag.txt"
        {
            echo "=== NetBypass KSU v2.0 Diagnostics ($(date)) ==="
            echo "Device: $(getprop ro.product.manufacturer) $(getprop ro.product.model) | Android $(getprop ro.build.version.release) | $(uname -r) ($(uname -m))"
            echo "Status: $(sh "$0" status 2>&1)"
            echo "Sub saved: $([ -s "$SUB_FILE" ] && echo YES || echo NO)"
            echo "--- ip rule (5000/5001/5100) ---"
            ip rule show 2>/dev/null | grep -E "5000:|5001:|5100:" || true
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
        } > "$DIAG_OUT" 2>&1 || DIAG_OUT="$RUN_DIR/diag.txt"
        echo "[OK] Отчёт сохранён: $DIAG_OUT"
        cat "$DIAG_OUT"
        ;;
    preset-quiet)
        NEW_P="$2"
        [ -n "$NEW_P" ] && [ -f "$Z2_DIR/presets/$NEW_P" ] || exit 1
        set_conf ACTIVE_PRESET "$NEW_P" 1
        ;;
    preset)
        NEW_P="$2"
        [ -n "$NEW_P" ] || { echo "Usage: $0 preset <name.txt>"; exit 1; }
        [ -f "$Z2_DIR/presets/$NEW_P" ] || { echo "[ERR] Preset not found: $NEW_P"; exit 1; }
        acquire_lock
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
        if [ "$ENGINE_MODE" = "hybrid" ]; then start_hybrid "$3"
        elif z2_running; then start_z2 "$3"
        fi
        ;;
    netpreset-quiet)
        TARGET="$2"; NEW_P="$3"
        [ -n "$NEW_P" ] && [ -f "$Z2_DIR/presets/$NEW_P" ] || exit 1
        case "$TARGET" in
            wifi)   set_conf WIFI_PRESET "$NEW_P" 1 ;;
            mobile) set_conf MOBILE_PRESET "$NEW_P" 1 ;;
        esac
        ;;
    netpreset)
        TARGET="$2"; NEW_P="$3"
        [ -n "$NEW_P" ] || { echo "Usage: $0 netpreset {wifi|mobile} <name.txt>"; exit 1; }
        [ -f "$Z2_DIR/presets/$NEW_P" ] || { echo "[ERR] Preset not found: $NEW_P"; exit 1; }
        acquire_lock
        case "$TARGET" in
            wifi)   set_conf WIFI_PRESET "$NEW_P" 1; echo "[OK] Wi-Fi preset: $NEW_P" ;;
            mobile) set_conf MOBILE_PRESET "$NEW_P" 1; echo "[OK] Mobile preset: $NEW_P" ;;
            *) echo "Usage: $0 netpreset {wifi|mobile} <name.txt>"; exit 1 ;;
        esac
        if [ "$ENGINE_MODE" = "hybrid" ]; then start_hybrid
        elif z2_running; then start_z2
        fi
        ;;
    netpreset-both)
        W_P="$2"; M_P="$3"
        [ -n "$W_P" ] && [ -n "$M_P" ] || { echo "Usage: $0 netpreset-both <wifi.txt> <mobile.txt>"; exit 1; }
        [ -f "$Z2_DIR/presets/$W_P" ] || { echo "[ERR] Wi-Fi preset not found: $W_P"; exit 1; }
        [ -f "$Z2_DIR/presets/$M_P" ] || { echo "[ERR] Mobile preset not found: $M_P"; exit 1; }
        acquire_lock
        set_conf WIFI_PRESET "$W_P" 1
        set_conf MOBILE_PRESET "$M_P" 1
        echo "[OK] Wi-Fi: $W_P | Mobile: $M_P"
        if [ "$ENGINE_MODE" = "hybrid" ]; then start_hybrid
        elif z2_running; then start_z2
        fi
        ;;
    autonet)
        case "$2" in
            0|1) set_conf AUTO_NET "$2" 0; echo "[OK] AUTO_NET=$2" ;;
            *) echo "Usage: $0 autonet {0|1}"; exit 1 ;;
        esac
        ;;
    doh)
        case "$2" in
            0|1)
                acquire_lock
                set_conf Z2_DOH "$2" 0
                Z2_DOH="$2"
                echo "[OK] Z2_DOH=$2"
                [ "$ENGINE_MODE" = "zapret2" ] && z2_running && start_z2
                ;;
            *) echo "Usage: $0 doh {0|1}"; exit 1 ;;
        esac
        ;;
    watchdog)
        case "$2" in
            0|1)
                acquire_lock
                set_conf WATCHDOG "$2" 0
                WATCHDOG="$2"
                echo "[OK] WATCHDOG=$2"
                [ "$2" = 0 ] && stop_wd || { [ "$ENGINE_MODE" != "none" ] && start_wd; }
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
                acquire_lock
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
        if [ -f "$TEST_PID" ] && kill -0 "$(cat "$TEST_PID" 2>/dev/null)" 2>/dev/null; then
            echo "[BUSY] Test already running (PID $(cat "$TEST_PID"))"
            exit 0
        fi
        : > "$TEST_LOG"
        nohup sh "$MODDIR/scripts/test_strategies.sh" "$@" >"$TEST_LOG" 2>&1 </dev/null &
        _tpid=$!
        echo "$_tpid" > "$TEST_PID"
        escape_cgroup "$_tpid"
        echo "[OK] Test started in background (PID $_tpid)"
        ;;
    test-stop)
        if [ -f "$TEST_PID" ]; then
            _tp=$(cat "$TEST_PID" 2>/dev/null)
            kill -TERM "$_tp" 2>/dev/null
            _w=0
            while [ "$_w" -lt 30 ]; do
                kill -0 "$_tp" 2>/dev/null || break
                _w=$((_w + 1))
                sleep 0.5 2>/dev/null || sleep 1
            done
            kill -9 "$_tp" 2>/dev/null
            rm -f "$TEST_PID"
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
        acquire_lock
        if mh_running || z2_running; then
            stop_all
        else
            case "$BOOT_MODE" in
                hybrid)  start_hybrid ;;
                mihomo)  start_mh ;;
                zapret2) start_z2 ;;
                *)
                    if [ -s "$SUB_FILE" ]; then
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
