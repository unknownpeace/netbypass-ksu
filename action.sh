#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}" 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR="."
CFG_DIR="$MODDIR/config"
CONF="$CFG_DIR/zapret2.conf"
TPL="$CFG_DIR/config.template.yaml"
Z2_DIR="$MODDIR/zapret2"
FW="$MODDIR/scripts/firewall.sh"
. "$MODDIR/scripts/common.sh"

MH_BIN="$MODDIR/bin/mihomo"
Z2_BIN="$MODDIR/bin/nfqws2"
VK_BIN="$MODDIR/bin/vkturn"
VK_CONF="$RUN_DIR/vkturn.conf"
VK_PID="$RUN_DIR/vkturn.pid"
VK_SOCKS_PORT=10808

RUNTIME_CFG="$RUN_DIR/config.yaml"
SUB_FILE="$RUN_DIR/sub.url"
NODES_FILE="$RUN_DIR/nodes.txt"
NODES_CFG="$CFG_DIR/custom_nodes.txt"

BOOT_MODE=none
ENGINE_MODE=none
Z2_ENABLED=1
ACTIVE_PRESET="general ALT2.txt"
AUTO_NET=1
WIFI_PRESET="general ALT2.txt"
MOBILE_PRESET="general ALT.txt"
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

vk_running() {
    alive_pid "$VK_PID" vkturn && return 0
    pidof vkturn >/dev/null 2>&1
}

load_vk_conf() {
    VK_ENABLED=0
    VK_PEER=""
    VK_PASS=""
    VK_CALL=""
    VK_WORKERS=16
    VK_AUTH="teams"
    VK_DIALER=0
    [ -f "$VK_CONF" ] && . "$VK_CONF"
}

write_vk_conf() {
    _tmp="$VK_CONF.tmp.$$"
    {
        printf 'VK_ENABLED=%s\n' "${VK_ENABLED:-0}"
        printf 'VK_PEER="%s"\n' "$(printf '%s' "$VK_PEER" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\$/\\$/g; s/`/\\`/g')"
        printf 'VK_PASS="%s"\n' "$(printf '%s' "$VK_PASS" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\$/\\$/g; s/`/\\`/g')"
        printf 'VK_CALL="%s"\n' "$(printf '%s' "$VK_CALL" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\$/\\$/g; s/`/\\`/g')"
        printf 'VK_WORKERS=%s\n' "${VK_WORKERS:-16}"
        printf 'VK_AUTH="%s"\n' "$(printf '%s' "${VK_AUTH:-teams}" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\$/\\$/g; s/`/\\`/g')"
        printf 'VK_DIALER=%s\n' "${VK_DIALER:-0}"
    } > "$_tmp" && mv -f "$_tmp" "$VK_CONF"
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
    ESC_URL=$(printf '%s' "$SUB_URL" | sed 's/[&|\\]/\\&/g')
    SUB_HOST=""
    [ -n "$SUB_URL" ] && SUB_HOST=$(printf '%s' "$SUB_URL" | sed -nE 's|^https?://([^/:]*).*|\1|p')
    load_vk_conf
    HAS_VK=0
    [ "$VK_ENABLED" = 1 ] && [ -n "$VK_PEER" ] && [ -n "$VK_PASS" ] && [ -x "$VK_BIN" ] && HAS_VK=1
    [ "$HAS_VK" = 0 ] && VK_DIALER=0
    sed "s|__SUB_URL__|$ESC_URL|g" "$TPL" | awk \
        -v has_sub="$([ -n "$SUB_URL" ] && echo 1 || echo 0)" \
        -v has_nodes="$HAS_NODES" \
        -v z2_en="${Z2_ENABLED:-1}" \
        -v has_vk="$HAS_VK" \
        -v vk_port="$VK_SOCKS_PORT" \
        -v vk_dialer="${VK_DIALER:-0}" '
    BEGIN { in_prov = 0; in_main = 0; in_sub_block = 0; in_z2_proxy = 0; skip_grp = 0; cur_grp = "" }
    has_sub == 0 && has_nodes == 0 && $0 == "proxy-providers:" {
        in_prov = 1
        next
    }
    in_prov == 1 {
        if ($0 ~ /^[^ ]/) { in_prov = 0 }
        else { next }
    }
    has_sub == 0 && has_nodes == 1 && $0 == "  main-sub:" {
        in_main = 1
        print "  custom-nodes:"
        print "    type: file"
        print "    path: ./custom_nodes.txt"
        if (has_vk == 1 && vk_dialer == 1) {
            print "    override: { udp: false, dialer-proxy: \"📞 VK-TURN\" }"
        }
        next
    }
    in_main == 1 {
        if ($0 ~ /^[^ ]/) { in_main = 0 }
        else { next }
    }
    has_sub == 1 && $0 == "  main-sub:" {
        in_sub_block = 1
        print
        next
    }
    in_sub_block == 1 && $0 ~ /^[^ ]/ {
        in_sub_block = 0
    }
    in_sub_block == 1 && has_vk == 1 && vk_dialer == 1 && $0 == "    type: http" {
        print
        print "    proxy: \"📞 VK-TURN\""
        next
    }
    in_sub_block == 1 && has_vk == 1 && vk_dialer == 1 && $0 == "      udp: true" {
        print "      udp: false"
        print "      dialer-proxy: \"📞 VK-TURN\""
        next
    }
    $0 == "proxies:" {
        in_sub_block = 0
        if (has_sub == 1 && has_nodes == 1) {
            print "  custom-nodes:"
            print "    type: file"
            print "    path: ./custom_nodes.txt"
            if (has_vk == 1 && vk_dialer == 1) {
                print "    override: { udp: false, dialer-proxy: \"📞 VK-TURN\" }"
            }
            print ""
        }
        if (z2_en == 1 || has_vk == 1) {
            print "proxies:"
            if (has_vk == 1) {
                print "  - name: \"📞 VK-TURN\""
                print "    type: socks5"
                print "    server: 127.0.0.1"
                print "    port: " vk_port
                print "    udp: false"
            }
        }
        if (z2_en == 0) {
            in_z2_proxy = 1
        }
        next
    }
    in_z2_proxy == 1 {
        if ($0 ~ /^[^ ]/) {
            in_z2_proxy = 0
            if (has_vk == 1) print ""
        } else {
            next
        }
    }
    has_sub == 0 && has_nodes == 0 && $0 ~ /^  - name: "(⚡ Auto-Best|🤖 Auto-AI|🧲 Auto-Torrent|🎮 Auto-Game)"$/ {
        skip_grp = 1
        cur_grp = ""
        next
    }
    skip_grp == 1 {
        if ($0 ~ /^  - name:/ || $0 ~ /^[^ ]/) { skip_grp = 0 }
        else { next }
    }
    $0 ~ /^  - name: "/ {
        if ($0 ~ /^  - name: "(🌍 Мир|🤖 ИИ|📺 Видео|🎮 Игры|🧲 Торрент)"$/) {
            cur_grp = $0
        } else {
            cur_grp = ""
        }
    }
    $0 ~ /^[^ ]/ { cur_grp = "" }
    z2_en == 0 && $0 == "      - \"⚡ Zapret2\"" {
        next
    }
    has_sub == 0 && has_nodes == 0 && $0 ~ /^      - "(⚡ Auto-Best|🤖 Auto-AI|🧲 Auto-Torrent|🎮 Auto-Game)"$/ {
        next
    }
    has_sub == 0 && has_nodes == 0 && ($0 == "    use:" || $0 == "      - main-sub") {
        next
    }
    cur_grp != "" && $0 == "    proxies:" {
        print
        if (has_sub == 0 && has_nodes == 0) {
            if (has_vk == 1) {
                print "      - \"📞 VK-TURN\""
            } else if (z2_en == 0 && (cur_grp ~ /"🤖 ИИ"/ || cur_grp ~ /"📺 Видео"/)) {
                print "      - DIRECT"
            }
        }
        next
    }
    cur_grp != "" && (has_sub == 1 || has_nodes == 1) && has_vk == 1 && $0 == "      - \"⚡ Auto-Best\"" {
        print
        print "      - \"📞 VK-TURN\""
        next
    }
    $0 == "      - main-sub" {
        if (has_sub == 1) print "      - main-sub"
        if (has_nodes == 1) print "      - custom-nodes"
        next
    }
    { print }
    ' > "$RUNTIME_CFG"
    if [ "$HAS_VK" = 1 ]; then
        _vk_host="${VK_PEER%%:*}"
        case "$_vk_host" in
            *[!0-9.]*) _vk_rule="  - DOMAIN,$_vk_host,DIRECT" ;;
            *)         _vk_rule="  - IP-CIDR,$_vk_host/32,DIRECT,no-resolve" ;;
        esac
        if ! awk -v r="$_vk_rule" '{print} $0 == "  - RULE-SET,geosite-private,DIRECT" {print r}' "$RUNTIME_CFG" > "$RUNTIME_CFG.tmp.$$"; then
            rm -f "$RUNTIME_CFG.tmp.$$"
            return 1
        fi
        mv -f "$RUNTIME_CFG.tmp.$$" "$RUNTIME_CFG"
    fi
    if [ -n "$SUB_HOST" ] && [ "$VK_DIALER" != 1 ]; then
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
    [ "$WATCHDOG" = 1 ] || [ "$AUTO_NET" = 1 ] || return 0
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
    sh "$FW" stop >/dev/null 2>&1 || true
    kill_proc "$Z2_PID" nfqws2
}

stop_vk() {
    if [ -f "$RUN_DIR/vk_teams.json" ]; then
        _vsz=$(wc -c < "$RUN_DIR/vk_teams.json" 2>/dev/null || echo 0)
        [ "$_vsz" -gt 50 ] && cp -f "$RUN_DIR/vk_teams.json" "$RUN_DIR/vk_teams.json.bak" 2>/dev/null || true
    fi
    kill_proc "$VK_PID" vkturn
}

start_vk() {
    load_vk_conf
    [ "$VK_ENABLED" = 1 ] && [ -n "$VK_PEER" ] && [ -n "$VK_PASS" ] || return 0
    [ -x "$VK_BIN" ] || { echo "[ERR] vkturn binary missing"; return 1; }
    _jsz=0
    [ -f "$RUN_DIR/vk_teams.json" ] && _jsz=$(wc -c < "$RUN_DIR/vk_teams.json" 2>/dev/null || echo 0)
    if [ "$_jsz" -le 50 ] && [ -f "$RUN_DIR/vk_teams.json.bak" ]; then
        _bsz=$(wc -c < "$RUN_DIR/vk_teams.json.bak" 2>/dev/null || echo 0)
        [ "$_bsz" -gt 50 ] && cp -f "$RUN_DIR/vk_teams.json.bak" "$RUN_DIR/vk_teams.json" 2>/dev/null || true
    fi
    _did=$(settings get secure android_id 2>/dev/null | tr -d '\r\n')
    [ -n "$_did" ] && [ "$_did" != "null" ] || _did="0000000000000000"
    _sys_dns=$(getprop net.dns1 2>/dev/null | tr -d '\r\n')
    _dns_fb="77.88.8.8"
    [ -n "$_sys_dns" ] && _dns_fb="$_sys_dns,77.88.8.8"
    if [ "$VK_AUTH" = "teams" ] || [ -z "$VK_CALL" ]; then
        nohup "$VK_BIN" -mode socks -socks "127.0.0.1:$VK_SOCKS_PORT" -peer "$VK_PEER" -password "$VK_PASS" -n "${VK_WORKERS:-16}" -go-dns operator -dns-fallback "$_dns_fb" -device-id "$_did" -vk-auth teams -vk vkteams -teams-cache "$RUN_DIR/vk_teams.json" >/dev/null 2>&1 </dev/null &
    else
        _vkh="${VK_CALL##*/}"
        nohup "$VK_BIN" -mode socks -socks "127.0.0.1:$VK_SOCKS_PORT" -peer "$VK_PEER" -password "$VK_PASS" -n "${VK_WORKERS:-16}" -go-dns operator -dns-fallback "$_dns_fb" -device-id "$_did" -vk-auth anonymous -vk "$_vkh" >/dev/null 2>&1 </dev/null &
    fi
    _vpid=$!
    echo "$_vpid" > "$VK_PID"
    escape_cgroup "$_vpid"
    sleep 0.2 2>/dev/null || true
    if ! kill -0 "$_vpid" 2>/dev/null; then
        rm -f "$VK_PID"
        echo "[ERR] vkturn failed to start"
        return 1
    fi
    return 0
}

reload_z2() {
    [ "${Z2_ENABLED:-1}" = 1 ] || return 0
    if ! z2_running && [ "$ENGINE_MODE" != "running" ]; then
        return 0
    fi
    kill_proc "$Z2_PID" nfqws2
    if ! start_z2_core; then
        stop_z2
        return 1
    fi
    echo "[OK] Zapret2 reloaded ($NET_TYPE: $ACTIVE_PRESET)"
}

stop_all() {
    stop_wd
    set_conf ENGINE_MODE none 0
    ENGINE_MODE=none
    stop_mh
    stop_z2
    stop_vk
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

start_engine() {
    FROM_WD=0
    for a in "$@"; do
        [ "$a" = "--from-wd" ] && FROM_WD=1
    done
    [ "$FROM_WD" = 0 ] && stop_wd
    stop_mh
    stop_z2
    stop_vk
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
    if [ "${Z2_ENABLED:-1}" = 1 ]; then
        start_z2_core || return 1
    else
        sh "$FW" stop >/dev/null 2>&1 || true
    fi
    if [ "$HAS_VK" = 1 ]; then
        start_vk || { stop_z2; return 1; }
    fi
    VER=$("$MH_BIN" -v 2>/dev/null | head -n 1 | grep -oE 'v[0-9]+\.[0-9]+\.[0-9]+' | head -n 1)
    echo "Starting Mihomo ${VER:-v1.19.34}..."
    : > "$MH_LOG"
    nohup "$MH_BIN" -d "$CFG_DIR" -f "$RUNTIME_CFG" >>"$MH_LOG" 2>&1 </dev/null &
    _pid=$!
    echo "$_pid" > "$MH_PID"
    escape_cgroup "$_pid"
    if wait_mh_up "$_pid"; then
        sh "$FW" tether-start >/dev/null 2>&1 || true
        set_conf ENGINE_MODE running 0
        ENGINE_MODE=running
        start_wd
        _z2_info="Off"
        [ "${Z2_ENABLED:-1}" = 1 ] && _z2_info="$(cat "$Z2_PID" 2>/dev/null || echo -)"
        _vk_info="Off"
        [ "$HAS_VK" = 1 ] && _vk_info="$(cat "$VK_PID" 2>/dev/null || echo -)"
        echo "[OK] NetBypass RUNNING (MH=$_pid, Z2=$_z2_info, VK=$_vk_info, $NET_TYPE: $ACTIVE_PRESET) | http://127.0.0.1:9090/ui"
    else
        echo "[ERR] Mihomo exited early:"
        tail -n 20 "$MH_LOG"
        stop_z2
        stop_vk
        rm -f "$MH_PID"
        return 1
    fi
}

bench_prep() {
    stop_wd
    stop_mh
    if ! z2_running; then
        start_z2_core || return 1
    fi
    echo "[OK] Benchmark environment ready (Z2=$(cat "$Z2_PID" 2>/dev/null || pidof nfqws2))"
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

b64_decode_file() {
    _b64="$1"; _out="$2"
    if [ -z "$_b64" ]; then
        : > "$_out"
        return 0
    fi
    if command -v base64 >/dev/null 2>&1; then
        printf '%s' "$_b64" | base64 -d 2>/dev/null | tr -d '\r' > "$_out"
    else
        _bb=$(find_busybox || true)
        [ -n "$_bb" ] || { rm -f "$_out"; echo "[ERR] base64 не найден"; return 1; }
        printf '%s' "$_b64" | "$_bb" base64 -d 2>/dev/null | tr -d '\r' > "$_out"
    fi
}

z2_prep_args() {
    _pf="$1"; _af="$2"
    _body="$_af.body.$$"
    preset_argv "$_pf" > "$_body"
    if [ ! -s "$_body" ]; then
        rm -f "$_body"
        return 1
    fi
    {
        printf '%s\n' "--qnum=$QNUM" "--fwmark=$FWMARK" "--uid=$NFQWS_UID" "--lua-gc=60" "--ctrack-timeouts=60:300:60:60"
        cat "$_body"
    } > "$_af"
    rm -f "$_body"
    return 0
}

z2_exec() {
    _af="$1"; shift
    while IFS= read -r _line; do
        [ -n "$_line" ] || continue
        set -- "$@" "$_line"
    done < "$_af"
    (cd "$Z2_DIR" && "$Z2_BIN" "$@")
}

z2_dry_run() {
    _pf="$1"; _af="$2"; _log="$3"
    z2_prep_args "$_pf" "$_af" || return 2
    z2_exec "$_af" --dry-run > "$_log" 2>&1
}

start_z2_core() {
    [ -x "$Z2_BIN" ] || { echo "[ERR] nfqws2 binary missing"; return 1; }
    resolve_preset
    PRESET_PATH="$Z2_DIR/presets/$ACTIVE_PRESET"
    [ -f "$PRESET_PATH" ] || { echo "[ERR] Preset not found: $ACTIVE_PRESET"; return 1; }

    ARGFILE="$RUN_DIR/nfqws2.args"
    if ! z2_dry_run "$PRESET_PATH" "$ARGFILE" "$RUN_DIR/dryrun.log"; then
        _rc=$?
        if [ "$_rc" = 2 ]; then
            echo "[ERR] Empty preset: $ACTIVE_PRESET"
        else
            echo "[ERR] Dry-run failed for $ACTIVE_PRESET:"
            tail -n 5 "$RUN_DIR/dryrun.log"
        fi
        return 1
    fi

    OUT_TARGET="/dev/null"
    if [ "$LOG_ENABLED" = 1 ]; then
        rotate_log "$Z2_LOG" 262144
        OUT_TARGET="$Z2_LOG"
    fi
    rm -f "$Z2_PID"
    z2_exec "$ARGFILE" --daemon --pidfile="$Z2_PID" >> "$OUT_TARGET" 2>&1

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

case "$1" in
    start|mihomo|zapret2|hybrid)
        shift
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        for _a in "$@"; do
            if [ "$_a" = "--from-wd" ]; then
                [ "$ENGINE_MODE" != "running" ] && exit 0
            fi
        done
        start_engine "$@"
        ;;
    reload-z2)
        shift
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        for _a in "$@"; do
            if [ "$_a" = "--from-wd" ]; then
                [ "$ENGINE_MODE" != "running" ] && exit 0
            fi
        done
        reload_z2
        ;;
    bench-prep)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        bench_prep
        ;;
    stop)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        stop_all
        ;;
    status)
        resolve_preset
        load_vk_conf
        WD_STR="Off"
        wd_running && WD_STR="On"
        VK_RUNNING=0
        vk_running && VK_RUNNING=1
        MOD_VER=$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null)
        MOD_VER="${MOD_VER:-v2.2}"
        if mh_running || z2_running || [ "$VK_RUNNING" = 1 ]; then
            MHP=$(cat "$MH_PID" 2>/dev/null || pidof mihomo || echo "-")
            Z2P=$(cat "$Z2_PID" 2>/dev/null || pidof nfqws2 || echo "-")
            VKP=$(cat "$VK_PID" 2>/dev/null || pidof vkturn || echo "-")
            echo "RUNNING (MH=$MHP Z2=$Z2P VK=$VKP) | Boot: $BOOT_MODE | Net: $NET_TYPE | Preset: $ACTIVE_PRESET | WD: $WD_STR | Z2_EN: ${Z2_ENABLED:-1} | VK_EN: $VK_ENABLED | VK_DIALER: $VK_DIALER | Ver: $MOD_VER"
        else
            echo "STOPPED | Boot: $BOOT_MODE | Net: $NET_TYPE | Preset: $ACTIVE_PRESET | WD: $WD_STR | Z2_EN: ${Z2_ENABLED:-1} | VK_EN: $VK_ENABLED | VK_DIALER: $VK_DIALER | Ver: $MOD_VER"
        fi
        ;;
    sub-clear)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        rm -f "$SUB_FILE"
        echo "[OK] Подписка удалена"
        if [ "$ENGINE_MODE" = "running" ] || mh_running; then
            start_engine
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
        rm -f "$CFG_DIR/cache.db"
        echo "[OK] Subscription saved to $SUB_FILE"
        if [ "$ENGINE_MODE" = "running" ] || mh_running; then
            start_engine
        fi
        ;;
    nodes-read)
        [ -f "$NODES_FILE" ] && tr -d '\r' < "$NODES_FILE" 2>/dev/null || true
        ;;
    nodes-save)
        B64="$2"
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        TMP_N="$RUN_DIR/nodes.tmp.$$"
        b64_decode_file "$B64" "$TMP_N" || exit 1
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
            echo "[OK] Все ноды удалены"
            if [ "$ENGINE_MODE" = "running" ] || mh_running; then
                start_engine
            fi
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
        if [ "$ENGINE_MODE" = "running" ] || mh_running; then
            start_engine
        fi
        ;;
    reload-sub)
        if ! mh_running; then
            echo "[ERR] Mihomo не запущен"
            exit 1
        fi
        _cb=""
        [ -x "$MODDIR/bin/curl" ] && _cb="$MODDIR/bin/curl" || { command -v curl >/dev/null 2>&1 && _cb="$(command -v curl)"; }
        if [ -n "$_cb" ]; then
            "$_cb" -fsS -X PUT "http://127.0.0.1:9090/providers/proxies/main-sub" >/dev/null 2>&1 && { echo "[OK] Узлы подписки обновлены"; exit 0; }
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
        if ! mh_running; then
            echo "[ERR] Сначала запустите NetBypass"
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
            echo "--- nat MH_TETHER_DNS ---"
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
        z2_prep_args "$PRESET_PATH" "$ARGFILE" || exit 1
        OUT_TARGET="/dev/null"
        if [ "$LOG_ENABLED" = 1 ]; then
            rotate_log "$Z2_LOG" 262144
            OUT_TARGET="$Z2_LOG"
        fi
        z2_exec "$ARGFILE" --daemon --pidfile="$Z2_PID" >> "$OUT_TARGET" 2>&1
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
        load_vk_conf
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
        echo "WATCHDOG=$WATCHDOG"
        echo "Z2_ENABLED=${Z2_ENABLED:-1}"
        echo "VK_ENABLED=$VK_ENABLED"
        echo "VK_DIALER=$VK_DIALER"
        echo "VK_PEER=$VK_PEER"
        echo "VK_CALL=$VK_CALL"
        echo "VK_AUTH=$VK_AUTH"
        _vk_run=0
        vk_running && _vk_run=1
        echo "VK_RUNNING=$_vk_run"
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
        b64_decode_file "$B64" "$TMP_P" || exit 1
        [ -s "$TMP_P" ] || { rm -f "$TMP_P"; echo "[ERR] Ошибка декодирования или пустой файл"; exit 1; }
        ARGFILE="$RUN_DIR/custom_dry.args.$$"
        DRYLOG="$RUN_DIR/custom_dry.log.$$"
        if ! z2_dry_run "$TMP_P" "$ARGFILE" "$DRYLOG"; then
            _rc=$?
            if [ "$_rc" = 2 ]; then
                echo "[ERR] В стратегии нет рабочих аргументов (--filter-*, --lua-desync=...)"
            else
                echo "[ERR] Проверка nfqws2 --dry-run не пройдена:"
                tail -n 8 "$DRYLOG"
            fi
            rm -f "$TMP_P" "$ARGFILE" "$DRYLOG"
            exit 1
        fi
        rm -f "$ARGFILE" "$DRYLOG"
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
        reload_z2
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
        reload_z2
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
        reload_z2
        ;;
    autonet)
        case "$2" in
            0|1)
                acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
                set_conf AUTO_NET "$2" 0
                AUTO_NET="$2"
                echo "[OK] AUTO_NET=$2"
                if [ "$2" = 1 ] && [ "$ENGINE_MODE" != "none" ]; then
                    start_wd
                elif [ "$2" = 0 ] && [ "$WATCHDOG" = 0 ]; then
                    stop_wd
                fi
                ;;
            *) echo "Usage: $0 autonet {0|1}"; exit 1 ;;
        esac
        ;;
    watchdog)
        case "$2" in
            0|1)
                acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
                set_conf WATCHDOG "$2" 0
                WATCHDOG="$2"
                echo "[OK] WATCHDOG=$2"
                if [ "$2" = 0 ]; then
                    [ "$AUTO_NET" = 0 ] && stop_wd
                elif [ "$ENGINE_MODE" != "none" ]; then
                    start_wd
                fi
                ;;
            *) echo "Usage: $0 watchdog {0|1}"; exit 1 ;;
        esac
        ;;
    boot)
        case "$2" in
            none)
                acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
                set_conf BOOT_MODE none 0
                echo "[OK] Автозапуск: none"
                ;;
            auto|mihomo|zapret2|hybrid)
                acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
                set_conf BOOT_MODE auto 0
                echo "[OK] Автозапуск: auto"
                ;;
            *) echo "Usage: $0 boot {none|auto}"; exit 1 ;;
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
    z2)
        case "$2" in
            0|1)
                acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
                set_conf Z2_ENABLED "$2" 0
                Z2_ENABLED="$2"
                echo "[OK] Z2_ENABLED=$2"
                if [ "$ENGINE_MODE" = "running" ] || mh_running || z2_running; then
                    start_engine
                fi
                ;;
            *) echo "Usage: $0 z2 {0|1}"; exit 1 ;;
        esac
        ;;
    vk-toggle)
        case "$2" in
            0|1)
                acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
                load_vk_conf
                if [ "$2" = 1 ]; then
                    [ -n "$VK_PEER" ] && [ -n "$VK_PASS" ] || { echo "[ERR] Сначала настройте VK_PEER и VK_PASS"; exit 1; }
                fi
                VK_ENABLED="$2"
                write_vk_conf
                echo "[OK] VK_ENABLED=$2"
                if [ "$ENGINE_MODE" = "running" ] || mh_running || vk_running; then
                    start_engine
                fi
                ;;
            *) echo "Usage: $0 vk-toggle {0|1}"; exit 1 ;;
        esac
        ;;
    vk-dialer)
        case "$2" in
            0|1)
                acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
                load_vk_conf
                VK_DIALER="$2"
                write_vk_conf
                echo "[OK] VK_DIALER=$2"
                if [ "$ENGINE_MODE" = "running" ] || mh_running || vk_running; then
                    start_engine
                fi
                ;;
            *) echo "Usage: $0 vk-dialer {0|1}"; exit 1 ;;
        esac
        ;;
    vk-read)
        load_vk_conf
        echo "VK_ENABLED=$VK_ENABLED"
        echo "VK_PEER=$VK_PEER"
        echo "VK_PASS=$VK_PASS"
        echo "VK_CALL=$VK_CALL"
        echo "VK_WORKERS=$VK_WORKERS"
        echo "VK_AUTH=$VK_AUTH"
        echo "VK_DIALER=$VK_DIALER"
        ;;
    vk-save)
        B64="$2"
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        TMP_VK="$RUN_DIR/vk.tmp.$$"
        b64_decode_file "$B64" "$TMP_VK" || exit 1
        load_vk_conf
        _parse_url_dec() {
            printf '%s' "$1" | sed 's/+/ /g' | awk '
            BEGIN { for (i = 0; i < 256; i++) hex[sprintf("%02X", i)] = sprintf("%c", i) }
            {
                out = ""; n = length($0)
                for (i = 1; i <= n; i++) {
                    c = substr($0, i, 1)
                    if (c == "%" && i + 2 <= n) {
                        code = toupper(substr($0, i + 1, 2))
                        if (code in hex) { out = out hex[code]; i += 2; continue }
                    }
                    out = out c
                }
                printf "%s", out
            }'
        }
        _parse_qwdtt() {
            _qs="${1#*\?}"
            [ "$_qs" = "$1" ] && return 0
            _old_ifs="$IFS"; IFS='&'
            for _kv in $_qs; do
                _k="${_kv%%=*}"
                _v="${_kv#*=}"
                [ "$_k" = "$_kv" ] && _v=""
                _v=$(_parse_url_dec "$_v")
                case "$_k" in
                    peer) VK_PEER="$_v" ;;
                    pass|password) VK_PASS="$_v" ;;
                    call|vk|link) VK_CALL="$_v" ;;
                    workers|n) VK_WORKERS="$_v" ;;
                    auth|vk_auth) VK_AUTH="$_v" ;;
                    dialer) VK_DIALER="$_v" ;;
                    enabled) VK_ENABLED="$_v" ;;
                esac
            done
            IFS="$_old_ifs"
        }
        while IFS= read -r _vl || [ -n "$_vl" ]; do
            _vl=$(printf '%s' "$_vl" | tr -d '\r' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
            [ -n "$_vl" ] || continue
            case "$_vl" in
                \#*) continue ;;
                qwdtt://*) _parse_qwdtt "$_vl"; continue ;;
            esac
            _k="${_vl%%=*}"
            _v="${_vl#*=}"
            [ "$_k" = "$_vl" ] && continue
            case "$_v" in
                \"*\") _v="${_v#\"}"; _v="${_v%\"}" ;;
                \'*\') _v="${_v#\'}"; _v="${_v%\'}" ;;
            esac
            case "$_k" in
                QWDTT_URL) _parse_qwdtt "$_v" ;;
                VK_PEER) VK_PEER="$_v" ;;
                VK_PASS) VK_PASS="$_v" ;;
                VK_CALL) VK_CALL="$_v" ;;
                VK_WORKERS) VK_WORKERS="$_v" ;;
                VK_AUTH) VK_AUTH="$_v" ;;
                VK_ENABLED) VK_ENABLED="$_v" ;;
                VK_DIALER) VK_DIALER="$_v" ;;
            esac
        done < "$TMP_VK"
        rm -f "$TMP_VK"
        case "$VK_WORKERS" in
            ""|*[!0-9]*) VK_WORKERS=16 ;;
        esac
        [ -n "$VK_AUTH" ] || VK_AUTH="anonymous"
        case "$VK_ENABLED" in 0|1) ;; *) VK_ENABLED=0 ;; esac
        case "$VK_DIALER" in 0|1) ;; *) VK_DIALER=0 ;; esac
        if [ "$VK_ENABLED" = 1 ] && { [ -z "$VK_PEER" ] || [ -z "$VK_PASS" ]; }; then
            VK_ENABLED=0
        fi
        write_vk_conf
        echo "[OK] Настройки VK-TURN сохранены"
        if [ "$ENGINE_MODE" = "running" ] || mh_running || vk_running; then
            start_engine
        fi
        ;;
    ""|toggle)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        if mh_running || z2_running || vk_running; then
            stop_all
        else
            start_engine
        fi
        ;;
    *)
        echo "Usage: $0 {start|stop|toggle|status|reload-z2|bench-prep|sub|preset|netpreset|autonet|watchdog|boot|z2|vk-toggle|vk-dialer|vk-read|vk-save|test|update}"
        exit 1
        ;;
esac
