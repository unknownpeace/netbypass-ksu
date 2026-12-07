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
VK_BIN="$MODDIR/bin/vkturn"
HEV_BIN="$MODDIR/bin/hev-socks5-tunnel"
VK_CONF="$RUN_DIR/vkturn.conf"
VK_PID="$RUN_DIR/vkturn.pid"
VK_LOG="$RUN_DIR/vkturn.log"
HEV_CFG="$RUN_DIR/hev.yml"
HEV_PID="$RUN_DIR/hev.pid"
HEV_LOG="$RUN_DIR/hev.log"
VK_SOCKS_PORT=10808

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
    echo "$$" > "$LOCK_DIR/pid"
    LOCK_HELD=1
    return 0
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
    _vk_only=0
    [ "$1" = "vk_only" ] && _vk_only=1
    [ -f "$TPL" ] || { echo "[ERR] Missing $TPL"; return 1; }
    SUB_URL=""
    HAS_NODES=0
    if [ "$_vk_only" = 0 ]; then
        [ -f "$SUB_FILE" ] && SUB_URL=$(tr -d '\r\n' < "$SUB_FILE" 2>/dev/null | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
        if [ -s "$NODES_FILE" ] && grep -qE '^[a-zA-Z0-9+.-]+://' "$NODES_FILE" 2>/dev/null; then
            grep -E '^[a-zA-Z0-9+.-]+://' "$NODES_FILE" | tr -d '\r' > "$NODES_CFG"
            [ -s "$NODES_CFG" ] && HAS_NODES=1
        else
            rm -f "$NODES_CFG"
        fi
    else
        rm -f "$NODES_CFG"
    fi
    VK_ENABLED=0; VK_PEER=""; VK_PASS=""; VK_CALL=""; VK_WORKERS=16; VK_AUTH="teams"; VK_DIALER=0
    [ -f "$VK_CONF" ] && . "$VK_CONF"
    HAS_VK=0
    [ "$VK_ENABLED" = 1 ] && [ -n "$VK_PEER" ] && [ -n "$VK_PASS" ] && [ -x "$VK_BIN" ] && HAS_VK=1
    [ "$HAS_VK" = 1 ] || VK_DIALER=0
    if [ "$_vk_only" = 1 ] && [ "$HAS_VK" = 0 ]; then
        echo "[ERR] Сначала настройте и сохраните VK-TURN!"
        return 1
    fi
    if [ -z "$SUB_URL" ] && [ "$HAS_NODES" = 0 ] && [ "$HAS_VK" = 0 ]; then
        echo "[ERR] Не заданы ни подписка, ни свои ноды, ни VK-TURN!"
        return 1
    fi
    ESC_URL=$(printf '%s' "$SUB_URL" | sed 's/[&|\\]/\\&/g')
    SUB_HOST=""
    [ -n "$SUB_URL" ] && SUB_HOST=$(printf '%s' "$SUB_URL" | sed -nE 's|^https?://([^/:]*).*|\1|p')
    sed "s|__SUB_URL__|$ESC_URL|g" "$TPL" | awk -v has_sub="$([ -n "$SUB_URL" ] && echo 1 || echo 0)" -v has_nodes="$HAS_NODES" -v has_vk="$HAS_VK" -v vk_port="$VK_SOCKS_PORT" -v vk_only="$_vk_only" -v vk_dialer="${VK_DIALER:-0}" '
    BEGIN { in_main = 0; in_use = 0; cur_grp = ""; saw_proxies = 0 }
    has_sub == 0 && has_nodes == 0 && $0 == "proxy-providers:" {
        in_main = 2; next
    }
    in_main == 2 {
        if ($0 ~ /^proxy-groups:/) { in_main = 0 }
        else { next }
    }
    has_sub == 0 && $0 == "  main-sub:" {
        in_main = 1
        if (has_nodes == 1) {
            print "  custom-nodes:"
            print "    type: file"
            print "    path: ./custom_nodes.txt"
            if (has_vk == 1 && vk_dialer == 1) {
                print "    override:"
                print "      udp: false"
                print "      dialer-proxy: \"📞 VK-TURN\""
            }
        }
        next
    }
    in_main == 1 {
        if ($0 ~ /^[^ ]/) { in_main = 0 }
        else { next }
    }
    has_sub == 1 && has_vk == 1 && vk_dialer == 1 && $0 == "  main-sub:" {
        print
        print "    proxy: \"📞 VK-TURN\""
        next
    }
    has_sub == 1 && has_vk == 1 && vk_dialer == 1 && $0 == "      udp: true" {
        print "      udp: false"
        print "      dialer-proxy: \"📞 VK-TURN\""
        next
    }
    has_sub == 1 && has_nodes == 1 && $0 == "proxy-groups:" {
        print "  custom-nodes:"
        print "    type: file"
        print "    path: ./custom_nodes.txt"
        if (has_vk == 1 && vk_dialer == 1) {
            print "    override:"
            print "      udp: false"
            print "      dialer-proxy: \"📞 VK-TURN\""
        }
    }
    has_vk == 1 && $0 == "proxy-groups:" {
        print "proxies:"
        print "  - name: \"📞 VK-TURN\""
        print "    type: socks5"
        print "    server: 127.0.0.1"
        print "    port: " vk_port
        print "    udp: false"
        print ""
    }
    $0 ~ /^  - name:/ {
        cur_grp = $0
        saw_proxies = 0
        print
        next
    }
    $0 ~ /^rule-providers:/ {
        cur_grp = ""
        saw_proxies = 0
    }
    $0 == "    proxies:" {
        saw_proxies = 1
        print
        if (has_vk == 1 && cur_grp !~ /Фильтр/) {
            print "      - \"📞 VK-TURN\""
        }
        next
    }
    $0 == "      - main-sub" {
        if (has_sub == 1) print "      - main-sub"
        if (has_nodes == 1) print "      - custom-nodes"
        next
    }
    has_sub == 0 && has_nodes == 0 && $0 == "    use:" {
        if (saw_proxies == 0) {
            print "    proxies:"
            print "      - \"📞 VK-TURN\""
        }
        in_use = 1; next
    }
    in_use == 1 {
        if ($0 ~ /^      - /) { next }
        in_use = 0
    }
    { print }
    ' > "$RUNTIME_CFG"
    if [ -n "$SUB_HOST" ] && [ "${VK_DIALER:-0}" != 1 ]; then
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
    if [ "$HAS_VK" = 1 ]; then
        _vk_ip="${VK_PEER%%:*}"
        if [ -n "$_vk_ip" ]; then
            case "$_vk_ip" in
                *[!0-9.]*) _vk_rule="  - DOMAIN,$_vk_ip,DIRECT" ;;
                *)         _vk_rule="  - IP-CIDR,$_vk_ip/32,DIRECT,no-resolve" ;;
            esac
            awk -v r="$_vk_rule" '{print} $0 == "  - RULE-SET,geosite-private,DIRECT" {print r}' "$RUNTIME_CFG" > "$RUNTIME_CFG.tmp.$$" && mv -f "$RUNTIME_CFG.tmp.$$" "$RUNTIME_CFG"
        fi
    fi
}

render_hybrid_cfg() {
    render_mh_cfg || return 1
    awk '
    BEGIN { skip_vid = 0; added_z2 = 0 }
    $0 == "proxies:" {
        print
        print "  - name: DIRECT-Z2"
        print "    type: direct"
        print "    udp: true"
        print "    routing-mark: 268435456"
        added_z2 = 1
        next
    }
    $0 == "proxy-groups:" && added_z2 == 0 {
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
    escape_cgroup "$!"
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

stop_vk() {
    [ -s "$RUN_DIR/vk_teams.json" ] && [ "$(wc -c < "$RUN_DIR/vk_teams.json" 2>/dev/null || echo 0)" -gt 50 ] && cp -f "$RUN_DIR/vk_teams.json" "$RUN_DIR/vk_teams.json.bak" 2>/dev/null || true
    kill_proc "$VK_PID" vkturn
    kill_proc "$HEV_PID" hev-socks5-tunnel
    sh "$FW" vk-stop >/dev/null 2>&1 || true
}

start_vk() {
    VK_ENABLED=0; VK_PEER=""; VK_PASS=""; VK_CALL=""; VK_WORKERS=16; VK_AUTH="teams"; VK_DIALER=0
    [ -f "$VK_CONF" ] && . "$VK_CONF"
    [ "$VK_ENABLED" = 1 ] && [ -n "$VK_PEER" ] && [ -n "$VK_PASS" ] && [ -x "$VK_BIN" ] || return 0
    stop_vk
    rm -f "$VK_LOG"
    if [ -s "$RUN_DIR/vk_teams.json.bak" ] && [ "$(wc -c < "$RUN_DIR/vk_teams.json" 2>/dev/null || echo 0)" -le 50 ]; then
        cp -f "$RUN_DIR/vk_teams.json.bak" "$RUN_DIR/vk_teams.json" 2>/dev/null || true
    fi
    _did=$(settings get secure android_id 2>/dev/null | tr -cd 'a-zA-Z0-9')
    [ -n "$_did" ] || _did="netbypass_ksu"
    _sys_dns=$(dumpsys connectivity 2>/dev/null | grep 'DnsAddresses:' | grep -v '\[ \]' | head -n 1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' | grep -vE '^(0\.0\.0\.0|127\.)' | awk '!seen[$0]++' | tr '\n' ',' | sed 's/,$//')
    if [ -n "$_sys_dns" ]; then
        set -- -mode socks -socks "127.0.0.1:$VK_SOCKS_PORT" -peer "$VK_PEER" -password "$VK_PASS" -n "${VK_WORKERS:-16}" -go-dns operator -dns-fallback "$_sys_dns,77.88.8.8" -device-id "$_did"
    else
        set -- -mode socks -socks "127.0.0.1:$VK_SOCKS_PORT" -peer "$VK_PEER" -password "$VK_PASS" -n "${VK_WORKERS:-16}" -go-dns yandex -device-id "$_did"
    fi
    if [ "$VK_AUTH" = "teams" ] || [ -z "$VK_CALL" ]; then
        set -- "$@" -vk-auth teams -vk vkteams -teams-cache "$RUN_DIR/vk_teams.json"
    else
        set -- "$@" -vk-auth anonymous -vk "$VK_CALL"
    fi
    (cd "$RUN_DIR" && nohup "$VK_BIN" "$@" >/dev/null 2>&1 </dev/null &)
    _vkpid=$(pidof vkturn 2>/dev/null | awk '{print $1}')
    [ -n "$_vkpid" ] && echo "$_vkpid" > "$VK_PID" && escape_cgroup "$_vkpid"
}

stop_mh() {
    stop_vk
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
        nohup sh "$MODDIR/scripts/netwatch.sh" >/dev/null 2>&1 </dev/null &
        escape_cgroup "$!"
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
    start_vk
    nohup "$MH_BIN" -d "$CFG_DIR" -f "$RUNTIME_CFG" >"$MH_LOG" 2>&1 </dev/null &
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

start_vk_mode() {
    FROM_WD=0
    [ "$1" = "--from-wd" ] && FROM_WD=1
    [ "$FROM_WD" = 0 ] && stop_wd
    stop_z2
    stop_mh
    set_conf ENGINE_MODE none 0
    ENGINE_MODE=none
    VK_ENABLED=0; VK_PEER=""; VK_PASS=""; VK_CALL=""; VK_WORKERS=16; VK_AUTH="teams"
    [ -f "$VK_CONF" ] && . "$VK_CONF"
    [ "$VK_ENABLED" = 1 ] && [ -n "$VK_PEER" ] && [ -n "$VK_PASS" ] && [ -x "$VK_BIN" ] || {
        echo "[ERR] Сначала настройте и сохраните VK-TURN!"
        return 1
    }
    [ -x "$HEV_BIN" ] || { echo "[ERR] Бинарник bin/hev-socks5-tunnel отсутствует"; return 1; }
    echo "Starting VK-Звонок (vkturn + hev-socks5-tunnel, без Mihomo и Zapret2)..."
    start_vk
    sleep 1
    if ! pidof vkturn >/dev/null 2>&1; then
        echo "[ERR] vkturn exited early"
        return 1
    fi
    cat > "$HEV_CFG" << EOF
tunnel:
  name: vktun0
  mtu: 1500
  multi-queue: false
  ipv4: 198.18.0.1
socks5:
  port: $VK_SOCKS_PORT
  address: 127.0.0.1
mapdns:
  address: 198.18.0.2
  port: 53
  network: 198.18.0.0
  netmask: 255.255.0.0
  cache-size: 10000
misc:
  log-file: $HEV_LOG
  log-level: warn
EOF
    rotate_log "$HEV_LOG" 131072
    nohup "$HEV_BIN" "$HEV_CFG" >/dev/null 2>&1 </dev/null &
    _hpid=$!
    echo "$_hpid" > "$HEV_PID"
    escape_cgroup "$_hpid"
    _i=0
    while [ "$_i" -lt 25 ]; do
        ip link show vktun0 >/dev/null 2>&1 && break
        sleep 0.2
        _i=$((_i + 1))
    done
    if ! ip link show vktun0 >/dev/null 2>&1 || ! pidof hev-socks5-tunnel >/dev/null 2>&1; then
        echo "[ERR] vktun0 не поднялся:"
        cat "$HEV_LOG" 2>/dev/null
        stop_vk
        return 1
    fi
    if ! sh "$FW" vk-start; then
        echo "[ERR] Ошибка маршрутизации vktun0"
        stop_vk
        return 1
    fi
    _vkpid=$(pidof vkturn 2>/dev/null | awk '{print $1}')
    set_conf ENGINE_MODE vkturn 0
    ENGINE_MODE=vkturn
    start_wd
    start_nw
    echo "[OK] VK-Звонок RUNNING (VK=$_vkpid TUN=$_hpid) | Без Mihomo и Zapret2"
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
        nohup "$MH_BIN" -d "$CFG_DIR" -f "$DNS_TPL" >"$MH_LOG" 2>&1 </dev/null &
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
    start_vk
    nohup "$MH_BIN" -d "$CFG_DIR" -f "$HYBRID_CFG" >"$MH_LOG" 2>&1 </dev/null &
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
    vkturn)
        shift
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        [ -f "$CONF" ] && . "$CONF"
        for _a in "$@"; do
            if [ "$_a" = "--from-wd" ] || [ "$_a" = "--from-netwatch" ]; then
                [ "$ENGINE_MODE" != "vkturn" ] && exit 0
            fi
        done
        start_vk_mode "$@"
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
        MOD_VER="${MOD_VER:-v2.1}"
        _DOH_STR="$Z2_DOH"
        if [ "$ENGINE_MODE" = "hybrid" ] && mh_running && z2_running; then
            echo "HYBRID (MH=$(cat "$MH_PID" 2>/dev/null || pidof mihomo) Z2=$(cat "$Z2_PID" 2>/dev/null || pidof nfqws2)) | Boot: $BOOT_MODE | Net: $NET_TYPE | Preset: $ACTIVE_PRESET | WD: $WD_STR | Ver: $MOD_VER"
        elif [ "$ENGINE_MODE" = "vkturn" ] && pidof vkturn >/dev/null 2>&1 && pidof hev-socks5-tunnel >/dev/null 2>&1; then
            echo "VKTURN (VK=$(pidof vkturn 2>/dev/null | awk '{print $1}') TUN=$(pidof hev-socks5-tunnel 2>/dev/null | awk '{print $1}')) | Boot: $BOOT_MODE | Net: $NET_TYPE | WD: $WD_STR | Ver: $MOD_VER"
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
    vkturn-read)
        if [ -f "$VK_CONF" ]; then
            cat "$VK_CONF" 2>/dev/null
        fi
        ;;
    vkturn-save)
        B64_URI="$2"
        B64_CALL="$3"
        VK_AUTH_MODE="${4:-teams}"
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        [ -x "$VK_BIN" ] || { echo "[ERR] Бинарник bin/vkturn отсутствует"; exit 1; }
        _dec() {
            if command -v base64 >/dev/null 2>&1; then
                printf '%s' "$1" | base64 -d 2>/dev/null | tr -d '\r\n'
            else
                _bb=$(find_busybox || true)
                [ -n "$_bb" ] && printf '%s' "$1" | "$_bb" base64 -d 2>/dev/null | tr -d '\r\n'
            fi
        }
        _uri=$(_dec "$B64_URI")
        _call=$(_dec "$B64_CALL")
        case "$_uri" in
            qwdtt://*) ;;
            *) echo "[ERR] Ссылка должна начинаться с qwdtt://"; exit 1 ;;
        esac
        _qs="${_uri#*\?}"
        _peer=""; _pass=""; _workers="16"
        _oifs="$IFS"; IFS='&'
        for _kv in $_qs; do
            IFS="$_oifs"
            _k="${_kv%%=*}"
            _v="${_kv#*=}"
            _v=$(printf '%s' "$_v" | sed 's/%3A/:/g; s/%3a/:/g; s/%2F/\//g; s/%2f/\//g')
            case "$_k" in
                peer) _peer="$_v" ;;
                pass|password) _pass="$_v" ;;
                workers) [ -n "$_v" ] && _workers="$_v" ;;
            esac
            IFS='&'
        done
        IFS="$_oifs"
        [ -n "$_peer" ] && [ -n "$_pass" ] || { echo "[ERR] В qwdtt:// не найдены peer или pass"; exit 1; }
        if [ "$VK_AUTH_MODE" = "anonymous" ] && [ -z "$_call" ]; then
            echo "[ERR] Укажите ссылку на звонок VK (или выберите режим VK Teams)"
            exit 1
        fi
        VK_DIALER=0
        [ -f "$VK_CONF" ] && . "$VK_CONF"
        cat > "$VK_CONF" << EOF
VK_ENABLED=1
VK_PEER="$_peer"
VK_PASS="$_pass"
VK_WORKERS="$_workers"
VK_AUTH="$VK_AUTH_MODE"
VK_CALL="$_call"
VK_RAW_URI="$_uri"
VK_DIALER="${VK_DIALER:-0}"
EOF
        chmod 600 "$VK_CONF" 2>/dev/null || true
        if ! render_mh_cfg || ! "$MH_BIN" -t -d "$CFG_DIR" -f "$RUNTIME_CFG" >"$MH_LOG" 2>&1; then
            echo "[ERR] Ошибка конфигурации Mihomo с VK-TURN"
            tail -n 10 "$MH_LOG"
            exit 1
        fi
        echo "[OK] VK-TURN сохранён ($VK_AUTH_MODE, peer=$_peer)"
        if [ "$ENGINE_MODE" = "vkturn" ]; then start_vk_mode
        elif [ "$ENGINE_MODE" = "hybrid" ]; then start_hybrid
        elif mh_running && [ "$ENGINE_MODE" != "zapret2" ]; then start_mh
        fi
        ;;
    vkturn-dialer)
        NEW_D="$2"
        case "$NEW_D" in 0|1) ;; *) echo "Usage: $0 vkturn-dialer {0|1}"; exit 1 ;; esac
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        [ -f "$VK_CONF" ] || { echo "[ERR] Сначала настройте VK-TURN (qwdtt://)"; exit 1; }
        cp -f "$VK_CONF" "$VK_CONF.bak.$$"
        if grep -q '^VK_DIALER=' "$VK_CONF" 2>/dev/null; then
            sed -i "s/^VK_DIALER=.*/VK_DIALER=\"$NEW_D\"/" "$VK_CONF"
        else
            printf 'VK_DIALER="%s"\n' "$NEW_D" >> "$VK_CONF"
        fi
        if [ "$ENGINE_MODE" != "vkturn" ] && { [ -s "$SUB_FILE" ] || [ -s "$NODES_FILE" ]; }; then
            if ! render_mh_cfg || ! "$MH_BIN" -t -d "$CFG_DIR" -f "$RUNTIME_CFG" >"$MH_LOG" 2>&1; then
                mv -f "$VK_CONF.bak.$$" "$VK_CONF"
                render_mh_cfg >/dev/null 2>&1 || true
                echo "[ERR] Ошибка конфигурации Mihomo с dialer-proxy"
                tail -n 10 "$MH_LOG"
                exit 1
            fi
        fi
        rm -f "$VK_CONF.bak.$$"
        [ "$NEW_D" = 1 ] && _dlbl="ВКЛ" || _dlbl="ВЫКЛ"
        echo "[OK] Подписка через VK-TURN (dialer-proxy): $_dlbl"
        if [ "$ENGINE_MODE" = "hybrid" ]; then start_hybrid
        elif mh_running && [ "$ENGINE_MODE" != "zapret2" ] && [ "$ENGINE_MODE" != "vkturn" ]; then start_mh
        fi
        ;;
    vkturn-clear)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        rm -f "$VK_CONF"
        stop_vk
        if [ "$ENGINE_MODE" = "vkturn" ]; then
            stop_all >/dev/null 2>&1 || true
            echo "[OK] VK-TURN отключён (режим VK-Звонок остановлен)"
            exit 0
        fi
        if [ ! -s "$SUB_FILE" ] && [ ! -s "$NODES_FILE" ]; then
            if [ "$ENGINE_MODE" = "hybrid" ]; then
                echo "[OK] VK-TURN отключён (переключаюсь на Zapret2)"
                start_z2
                exit 0
            elif mh_running && [ "$ENGINE_MODE" != "zapret2" ]; then
                stop_all >/dev/null 2>&1 || true
                echo "[OK] VK-TURN отключён (Mihomo остановлен)"
                exit 0
            fi
        fi
        echo "[OK] VK-TURN отключён"
        if [ "$ENGINE_MODE" = "hybrid" ]; then start_hybrid
        elif mh_running && [ "$ENGINE_MODE" != "zapret2" ]; then start_mh
        fi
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
            echo "=== NetBypass KSU ${MOD_VER:-v2.1} Diagnostics ($(date)) ==="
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
        [ -n "$NEW_P" ] && [ -f "$Z2_DIR/presets/$NEW_P" ] || exit 1
        acquire_lock || exit 1
        AUTO_NET=0
        ACTIVE_PRESET="$NEW_P"
        kill_proc "$Z2_PID" nfqws2
        start_z2_core
        ;;
    preset-bench)
        NEW_P="$2"
        [ -n "$NEW_P" ] && [ -f "$Z2_DIR/presets/$NEW_P" ] || exit 1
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
        set -- --qnum="$QNUM" --fwmark="$FWMARK" --uid="$NFQWS_UID"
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
        _hvk=0
        [ -f "$VK_CONF" ] && grep -q '^VK_ENABLED=1' "$VK_CONF" 2>/dev/null && _hvk=1
        echo "HAS_VK=$_hvk"
        _vkrun=0
        alive_pid "$VK_PID" vkturn && _vkrun=1
        echo "VK_RUNNING=$_vkrun"
        _vkd=0
        [ -f "$VK_CONF" ] && grep -qE '^VK_DIALER="?1"?' "$VK_CONF" 2>/dev/null && _vkd=1
        echo "VK_DIALER=$_vkd"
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
        set -- --qnum="$QNUM" --fwmark="$FWMARK" --uid="$NFQWS_UID"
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
        [ -n "$NEW_P" ] || { echo "Usage: $0 preset <name.txt>"; exit 1; }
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
        [ -n "$NEW_P" ] && [ -f "$Z2_DIR/presets/$NEW_P" ] || exit 1
        acquire_lock || exit 1
        case "$TARGET" in
            wifi)   set_conf WIFI_PRESET "$NEW_P" 1 ;;
            mobile) set_conf MOBILE_PRESET "$NEW_P" 1 ;;
        esac
        ;;
    netpreset)
        TARGET="$2"; NEW_P="$3"
        [ -n "$NEW_P" ] || { echo "Usage: $0 netpreset {wifi|mobile} <name.txt>"; exit 1; }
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
        [ -n "$W_P" ] && [ -n "$M_P" ] || { echo "Usage: $0 netpreset-both <wifi.txt> <mobile.txt>"; exit 1; }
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
            none|mihomo|zapret2|hybrid|vkturn)
                acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
                set_conf BOOT_MODE "$2" 0
                echo "[OK] Автозапуск: $2"
                ;;
            *) echo "Usage: $0 boot {none|mihomo|zapret2|hybrid|vkturn}"; exit 1 ;;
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
        for _wp in $(ps -ef 2>/dev/null | awk '/busybox wget -S -O \/dev\/null/ && !/awk/ {print $2}'); do kill -9 "$_wp" 2>/dev/null; done
        rm -f "$RUN_DIR"/wget.tmp.* 2>/dev/null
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
                for _wp in $(ps -ef 2>/dev/null | awk '/busybox wget -S -O \/dev\/null/ && !/awk/ {print $2}'); do kill -9 "$_wp" 2>/dev/null; done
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
        acquire_lock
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
