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
MCP_BIN="$MODDIR/bin/netbypass-mcp"
RUNTIME_CFG="$RUN_DIR/config.yaml"
SUB_FILE="$RUN_DIR/sub.url"
NODES_FILE="$RUN_DIR/nodes.txt"
UI_PREFS_FILE="$RUN_DIR/ui_prefs.json"
MCP_PID="$RUN_DIR/mcp.pid"
MCP_TOKEN_FILE="$RUN_DIR/mcp.token"
NODES_CFG="$CFG_DIR/custom_nodes.txt"

BOOT_MODE=none
ENGINE_MODE=none
ACTIVE_PRESET="general ALT2.txt"
AUTO_NET=1
WIFI_PRESET="general ALT2.txt"
MOBILE_PRESET="general ALT.txt"
WATCHDOG=1
Z2_ENABLED=1
Z2_VOICE_UDP=0
Z2_QUIC_BLOCK=0
SUB_UA="default"
QNUM=200
FWMARK=0x40000000
NFQWS_UID=0:0
DNS_PORT=10553
LOCAL_PROXY_ENABLED=0
LOCAL_PROXY_ADDR="127.0.0.1:1080"
LOCAL_PROXY_PKG=""
LOCAL_PROXY_USER=""
LOCAL_PROXY_PASS=""
LOG_ENABLED=1
MCP_ENABLED=0
MCP_PORT=8791
[ -f "$CONF" ] && . "$CONF"

mkdir -p "$RUN_DIR"
trap 'release_lock' EXIT
trap 'release_lock; exit 1' INT TERM

. "$MODDIR/scripts/mihomo.sh"
. "$MODDIR/scripts/zapret2.sh"

stop_wd() {
    kill_pidfile "$WD_PID"
}

mcp_running() {
    alive_pid "$MCP_PID" netbypass-mcp
}

ensure_mcp_token() {
    if [ ! -s "$MCP_TOKEN_FILE" ]; then
        _tok=$(head -c 24 /dev/urandom 2>/dev/null | od -An -tx1 2>/dev/null | tr -d ' \n' || true)
        [ -n "$_tok" ] || { echo "[ERR] Cannot generate secure MCP token from /dev/urandom"; return 1; }
        ( umask 077; printf '%s' "$_tok" > "$MCP_TOKEN_FILE" )
        chmod 600 "$MCP_TOKEN_FILE" 2>/dev/null || true
    fi
}

stop_mcp() {
    kill_pidfile "$MCP_PID"
    for _mp in $(pidof netbypass-mcp 2>/dev/null); do
        kill -TERM "$_mp" 2>/dev/null || true
    done
    rm -f "$MCP_PID" 2>/dev/null || true
}

start_mcp() {
    [ -x "$MCP_BIN" ] || { echo "[ERR] netbypass-mcp binary missing: $MCP_BIN"; return 1; }
    mcp_running && return 0
    ensure_mcp_token || return 1
    _port="${MCP_PORT:-8791}"
    if command -v setsid >/dev/null 2>&1; then
        setsid "$MCP_BIN" --http "127.0.0.1:${_port}" --token-file "$MCP_TOKEN_FILE" >/dev/null 2>&1 </dev/null &
    else
        nohup "$MCP_BIN" --http "127.0.0.1:${_port}" --token-file "$MCP_TOKEN_FILE" >/dev/null 2>&1 </dev/null &
    fi
    _mcp_pid=$!
    echo "$_mcp_pid" > "$MCP_PID"
    escape_cgroup "$_mcp_pid"
    sleep 0.5 2>/dev/null || sleep 1
    mcp_running || { rm -f "$MCP_PID"; echo "[ERR] netbypass-mcp failed to start"; return 1; }
    return 0
}

start_wd() {
    [ "$WATCHDOG" = 1 ] || [ "$AUTO_NET" = 1 ] || return 0
    wd_running() { alive_pid "$WD_PID" watchdog.sh; }
    wd_running && return 0
    if command -v setsid >/dev/null 2>&1; then
        setsid /system/bin/sh "$MODDIR/scripts/watchdog.sh" >/dev/null 2>&1 </dev/null &
    else
        nohup /system/bin/sh "$MODDIR/scripts/watchdog.sh" >/dev/null 2>&1 </dev/null &
    fi
    _wpid=$!
    echo "$_wpid" > "$WD_PID"
    escape_cgroup "$_wpid"
}

stop_all() {
    stop_wd
    conf_set ENGINE_MODE none 0
    ENGINE_MODE=none
    stop_mh
    stop_z2
    update_ksu_desc "Остановлен — откройте WebUI или нажмите Действие"
    echo "[OK] All engines stopped."
}

start_engine() {
    FROM_WD=0
    for a in "$@"; do
        [ "$a" = "--from-wd" ] && FROM_WD=1
    done
    [ "$FROM_WD" = 0 ] && stop_wd
    stop_mh
    stop_z2

    _z2_ok=1
    if [ "${Z2_ENABLED:-1}" = "1" ]; then
        if ! start_z2_core; then
            _z2_ok=0
            stop_z2
            echo "[WARN] Zapret2 недоступен (проверьте xt_NFQUEUE) — запускаю только Mihomo TUN"
        fi
    fi
    if ! start_mh_core; then
        [ "$_z2_ok" = "1" ] && stop_z2
        return 1
    fi

    resolve_preset
    if [ "${Z2_ENABLED:-1}" != "1" ] || [ "$_z2_ok" != "1" ]; then
        /system/bin/sh "$FW" start >/dev/null 2>&1 || echo "[WARN] firewall start failed"
    else
        /system/bin/sh "$FW" fwmark-sync >/dev/null 2>&1 || echo "[WARN] fwmark-sync failed"
    fi
    /system/bin/sh "$FW" tether-start >/dev/null 2>&1 || true
    conf_set ENGINE_MODE running 0
    ENGINE_MODE=running
    start_wd
    _kd_z2="Zapret2: ${ACTIVE_PRESET%.txt}"
    [ "${Z2_ENABLED:-1}" != 1 ] || [ "$_z2_ok" != 1 ] && _kd_z2="Zapret2: Выкл"
    update_ksu_desc "Активен: Mihomo + ${_kd_z2} | ${NET_TYPE}"
    if [ "${Z2_ENABLED:-1}" = 1 ] && [ "$_z2_ok" = 1 ]; then
        echo "[OK] NetBypass RUNNING (MH=$(cat "$MH_PID" 2>/dev/null), Z2=$(cat "$Z2_PID" 2>/dev/null), $NET_TYPE: $ACTIVE_PRESET) | http://127.0.0.1:9090/ui"
    else
        echo "[OK] NetBypass RUNNING (MH=$(cat "$MH_PID" 2>/dev/null), Z2=Off, $NET_TYPE) | http://127.0.0.1:9090/ui"
    fi
}

bench_prep() {
    stop_wd
    stop_mh
    if ! z2_running; then
        start_z2_core || return 1
    else
        /system/bin/sh "$FW" fwmark-sync >/dev/null 2>&1 || true
    fi
    echo "[OK] Benchmark environment ready (Z2=$(cat "$Z2_PID" 2>/dev/null || pidof nfqws2))"
}

check_from_wd() {
    for _a in "$@"; do
        if [ "$_a" = "--from-wd" ] && [ "$ENGINE_MODE" != "running" ]; then
            exit 0
        fi
    done
}

print_status() {
    resolve_preset
    WD_STR="Off"
    alive_pid "$WD_PID" watchdog.sh && WD_STR="On"
    MOD_VER=$(get_mod_ver)
    if mh_running || z2_running; then
        MHP=$(cat "$MH_PID" 2>/dev/null || pidof mihomo || echo "-")
        Z2P=$(cat "$Z2_PID" 2>/dev/null || pidof nfqws2 || echo "-")
        _PR="$ACTIVE_PRESET"
        [ "$Z2_ENABLED" != 1 ] && _PR="Off"
        echo "RUNNING (MH=$MHP Z2=$Z2P) | Boot: $BOOT_MODE | Net: $NET_TYPE | Preset: $_PR | WD: $WD_STR | Ver: $MOD_VER"
    else
        echo "STOPPED | Boot: $BOOT_MODE | Net: $NET_TYPE | Preset: $ACTIVE_PRESET | WD: $WD_STR | Ver: $MOD_VER"
    fi
}

save_custom_preset() {
    _pn="$1"; _b64="$2"
    _pn=$(printf '%s' "$_pn" | sed 's/[^a-zA-Z0-9._ -]//g; s/^[. ]*//; s/[. ]*$//')
    case "$_pn" in
        "") echo "[ERR] Укажите имя стратегии"; return 1 ;;
        *.txt) ;;
        *) _pn="${_pn}.txt" ;;
    esac
    case "$_pn" in *..*|*/*) echo "[ERR] Недопустимое имя файла"; return 1 ;; esac
    [ -n "$_b64" ] || { echo "[ERR] Пустой текст стратегии"; return 1; }
    mkdir -p "$CUSTOM_PRESETS_DIR"
    _tmp_p="$RUN_DIR/custom_save.$$.txt"
    _tmp_a="$RUN_DIR/custom_save.$$.args"
    _tmp_l="$RUN_DIR/custom_save.$$.log"
    if ! printf '%s' "$_b64" | base64 -d > "$_tmp_p" 2>/dev/null; then
        rm -f "$_tmp_p"
        echo "[ERR] Ошибка декодирования Base64"
        return 1
    fi
    if ! grep -q -- '--lua-init=' "$_tmp_p" 2>/dev/null; then
        _body=$(cat "$_tmp_p")
        {
            echo "# Custom NetBypass Preset: $_pn"
            echo "--lua-init=@lua/zapret-lib.lua"
            echo "--lua-init=@lua/zapret-antidpi.lua"
            echo "--lua-init=@lua/zapret-auto.lua"
            echo "--lua-init=@lua/custom_funcs.lua"
            echo "--lua-init=@lua/custom_diag.lua"
            echo "--lua-init=@lua/zapret-multishake.lua"
            echo "--ctrack-disable=0"
            echo "--ipcache-lifetime=8400"
            echo "--ipcache-hostname=1"
            echo "--blob=fake_tls:@bin/fake_tls_1.bin"
            echo "--blob=fake_quic:@bin/fake_quic.bin"
            echo "--blob=tls_google:@bin/tls_clienthello_www_google_com.bin"
            echo "--blob=quic_google:@bin/quic_initial_www_google_com.bin"
            printf '%s\n' "$_body"
        } > "$_tmp_p"
    fi
    if ! z2_dry_run "$_tmp_p" "$_tmp_a" "$_tmp_l"; then
        echo "[ERR] Проверка --dry-run не пройдена ($_pn):"
        tail -n 6 "$_tmp_l" 2>/dev/null || true
        rm -f "$_tmp_p" "$_tmp_a" "$_tmp_l"
        return 1
    fi
    rm -f "$_tmp_a" "$_tmp_l"
    mv -f "$_tmp_p" "$CUSTOM_PRESETS_DIR/$_pn"
    chmod 0644 "$CUSTOM_PRESETS_DIR/$_pn" 2>/dev/null || true
    echo "[OK] Стратегия сохранена: $_pn"
    return 0
}

case "$1" in
    start|restart)
        shift
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        check_from_wd "$@"
        start_engine "$@"
        ;;
    reload-z2)
        shift
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        check_from_wd "$@"
        reload_z2
        resolve_preset
        _kd_z2="Zapret2: ${ACTIVE_PRESET%.txt}"
        [ "${Z2_ENABLED:-1}" != 1 ] && _kd_z2="Zapret2: Выкл"
        update_ksu_desc "Активен: Mihomo + ${_kd_z2} | ${NET_TYPE}"
        ;;
    fwmark-sync)
        shift
        acquire_lock || exit 1
        check_from_wd "$@"
        /system/bin/sh "$FW" fwmark-sync
        ;;
    tether-ensure)
        shift
        acquire_lock || exit 1
        check_from_wd "$@"
        /system/bin/sh "$FW" tether-ensure
        ;;
    tether-stop)
        shift
        acquire_lock || exit 1
        check_from_wd "$@"
        /system/bin/sh "$FW" tether-stop
        ;;
    bench-prep)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        bench_prep
        ;;
    stop)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        stop_all
        ;;
    fix-private-dns)
        if settings put global private_dns_mode off 2>/dev/null; then
            echo "[OK] Частный DNS отключён (off)"
        else
            echo "[ERR] Не удалось изменить private_dns_mode"
            exit 1
        fi
        ;;
    net-reset)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        stop_all >/dev/null 2>&1 || true
        /system/bin/sh "$FW" stop >/dev/null 2>&1 || true
        /system/bin/sh "$FW" tether-stop >/dev/null 2>&1 || true
        echo "[OK] Сетевые правила и службы полностью сброшены"
        ;;
    status)
        print_status
        ;;
    sub-clear)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        rm -f "$SUB_FILE"
        echo "[OK] Подписка удалена"
        if [ "$ENGINE_MODE" = "running" ] || mh_running; then
            mh_hot_reload
        fi
        ;;
    geo-sync)
        geo_tags_sync
        ;;
    geo-search)
        geo_tags_search "${2:-}"
        ;;
    rules-list)
        custom_rules_list
        ;;
    rules-add)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        custom_rules_add "${2:-}" "${3:-}" "${4:-}" || exit 1
        if [ "$ENGINE_MODE" = "running" ] || mh_running; then
            mh_hot_reload --skip-render
        fi
        ;;
    rules-del)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        custom_rules_del "${2:-}" "${3:-}"
        if [ "$ENGINE_MODE" = "running" ] || mh_running; then
            mh_hot_reload --skip-render
        fi
        ;;
    groups-list)
        custom_groups_list
        ;;
    groups-add)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        custom_groups_add "${2:-}" "${3:-select}" "${4:-}" || exit 1
        if [ "$ENGINE_MODE" = "running" ] || mh_running; then
            mh_hot_reload --skip-render
        fi
        ;;
    rules-add-batch)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        custom_rules_add_batch "${2:-}" "${3:-}" || exit 1
        if [ "$ENGINE_MODE" = "running" ] || mh_running; then
            mh_hot_reload --skip-render
        fi
        ;;
    groups-del)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        custom_groups_del "${2:-}" "${3:-}" || exit 1
        if [ "$ENGINE_MODE" = "running" ] || mh_running; then
            mh_hot_reload --skip-render
        fi
        ;;
    app-rules-list)
        app_rules_list
        ;;
    app-rules-add)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        app_rules_add "${2:-}" "${3:-}" || exit 1
        if [ "$ENGINE_MODE" = "running" ] || mh_running; then
            mh_hot_reload --skip-render
        fi
        ;;
    app-rules-add-batch)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        app_rules_add_batch "${2:-}" "${3:-}" || exit 1
        if [ "$ENGINE_MODE" = "running" ] || mh_running; then
            mh_hot_reload --skip-render
        fi
        ;;
    app-rules-del)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        app_rules_del "${2:-}"
        if [ "$ENGINE_MODE" = "running" ] || mh_running; then
            mh_hot_reload --skip-render
        fi
        ;;
    domain-rules-list)
        domain_rules_list
        ;;
    domain-rules-add-batch)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        domain_rules_add_batch "${2:-}" "${3:-}" || exit 1
        if [ "$ENGINE_MODE" = "running" ] || mh_running; then
            mh_hot_reload --skip-render
        fi
        ;;
    domain-rules-del)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        domain_rules_del "${2:-}"
        if [ "$ENGINE_MODE" = "running" ] || mh_running; then
            mh_hot_reload --skip-render
        fi
        ;;
    sub-ua)
        NEW_UA=$(printf '%s' "${2:-default}" | tr -d '\r\n"' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | head -c 128)
        [ -n "$NEW_UA" ] || NEW_UA="default"
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        OLD_UA="$SUB_UA"
        conf_set SUB_UA "$NEW_UA" 1
        SUB_UA="$NEW_UA"
        _chk_log="$RUN_DIR/mihomo_check.log"
        if ! render_mh_cfg || ! "$MH_BIN" -t -d "$CFG_DIR" -f "$RUNTIME_CFG" >"$_chk_log" 2>&1; then
            conf_set SUB_UA "${OLD_UA:-default}" 1
            SUB_UA="${OLD_UA:-default}"
            render_mh_cfg >/dev/null 2>&1 || true
            echo "[ERR] Ошибка конфигурации при смене User-Agent"
            tail -n 10 "$_chk_log"
            exit 1
        fi
        rm -f "$CFG_DIR/cache.db" "$CFG_DIR/proxy_providers"/* 2>/dev/null || true
        echo "[OK] User-Agent подписки: $SUB_UA"
        if [ "$ENGINE_MODE" = "running" ] || mh_running; then
            mh_hot_reload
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
            *[\"\'\\[:space:]]*) echo "[ERR] URL contains invalid characters"; exit 1 ;;
            http://*|https://*) ;;
            *) echo "[ERR] URL must start with http:// or https://"; exit 1 ;;
        esac
        OLD_URL=$(cat "$SUB_FILE" 2>/dev/null)
        printf '%s\n' "$NEW_URL" > "$SUB_FILE"
        chmod 0600 "$SUB_FILE" 2>/dev/null || true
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
            mh_hot_reload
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
                mh_hot_reload
            fi
            exit 0
        fi
        OLD_N="$RUN_DIR/nodes.bak.$$"
        [ -f "$NODES_FILE" ] && cp -f "$NODES_FILE" "$OLD_N" || : > "$OLD_N"
        if [ -s "$TMP_N.clean" ]; then
            mv -f "$TMP_N.clean" "$NODES_FILE"
            chmod 0600 "$NODES_FILE" 2>/dev/null || true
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
            mh_hot_reload
        fi
        ;;
    app-list)
        _sys_pkgs=$(pm list packages -s --user 0 2>/dev/null | sed 's/^package://' | tr '\n' ' ')
        _users=$(pm list users 2>/dev/null | sed -n 's/.*UserInfo{\([0-9][0-9]*\):.*/\1/p')
        [ -n "$_users" ] || _users="0"
        for _u in $_users; do
            pm list packages -U --user "$_u" 2>/dev/null | awk -v u="$_u" -v sys="$_sys_pkgs" '
                BEGIN {
                    n = split(sys, sa, " ")
                    for (i = 1; i <= n; i++) if (sa[i] != "") is_sys[sa[i]] = 1
                }
                /^package:/ {
                    pkg = $1; sub(/^package:/, "", pkg)
                    uid = $2; sub(/^uid:/, "", uid)
                    if (pkg != "" && uid ~ /^[0-9]+$/) {
                        printf "%s|%s|%s|%d\n", u, uid, pkg, (pkg in is_sys ? 1 : 0)
                    }
                }
            '
        done
        ;;
    app-filter)
        _af_mode="$2"
        _af_list="${3:-}"
        case "$_af_mode" in
            off|exclude|include) ;;
            *) echo "Usage: $0 app-filter {off|exclude|include} [pkg1,10:pkg2]"; exit 1 ;;
        esac
        _af_list=$(printf '%s' "$_af_list" | tr -d '\r\n[:space:]')
        case "$_af_list" in
            *[!A-Za-z0-9._,:]*) echo "[ERR] Некорректный список пакетов"; exit 1 ;;
        esac
        _af_clean=$(printf '%s' "$_af_list" | awk -F',' '{
            out = ""
            for (i = 1; i <= NF; i++) {
                t = $i
                if (t == "" || seen[t]) continue
                if (t ~ /^([0-9]+:)?[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)+$/) {
                    seen[t] = 1
                    out = (out == "" ? t : out "," t)
                }
            }
            print out
        }')
        if [ "$_af_mode" = "include" ] && [ -z "$_af_clean" ]; then
            echo "[ERR] Для режима «Только выбранные» выберите хотя бы одно приложение"
            exit 1
        fi
        if [ "$_af_mode" = "exclude" ] && [ -z "$_af_clean" ]; then
            _af_mode="off"
        fi
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        conf_set APP_FILTER_MODE "$_af_mode" 0
        conf_set APP_FILTER_LIST "$_af_clean" 1
        APP_FILTER_MODE="$_af_mode"
        APP_FILTER_LIST="$_af_clean"
        echo "[OK] Фильтр приложений: $_af_mode${_af_clean:+ ($_af_clean)}"
        if [ "$ENGINE_MODE" = "running" ] || mh_running; then
            mh_hot_reload
        fi
        ;;
    local-proxy)
        _lp_en="$2"
        _lp_addr="${3:-$LOCAL_PROXY_ADDR}"
        _lp_pkg="${4:-}"
        _lp_user="${5:-}"
        _lp_pass="${6:-}"
        case "$_lp_en" in
            0|1) ;;
            *) echo "Usage: $0 local-proxy {0|1} [host:port] [pkg1,pkg2] [user] [pass]"; exit 1 ;;
        esac
        _lp_addr=$(printf '%s' "$_lp_addr" | tr -d '\r\n[:space:]')
        [ -n "$_lp_addr" ] || _lp_addr="127.0.0.1:1080"
        case "$_lp_addr" in
            *:*)
                _lp_h="${_lp_addr%:*}"
                _lp_p="${_lp_addr##*:}"
                case "$_lp_p" in
                    ''|*[!0-9]*) echo "[ERR] Некорректный порт: $_lp_p"; exit 1 ;;
                esac
                [ -n "$_lp_h" ] || { echo "[ERR] Некорректный адрес: $_lp_addr"; exit 1; }
                ;;
            *)
                echo "[ERR] Адрес должен быть в формате host:port"
                exit 1
                ;;
        esac
        _lp_pkg=$(printf '%s' "$_lp_pkg" | tr -d '\r\n[:space:]')
        case "$_lp_pkg" in
            *[!A-Za-z0-9._,]*) echo "[ERR] Некорректное имя пакета: $_lp_pkg"; exit 1 ;;
        esac
        _lp_user=$(printf '%s' "$_lp_user" | tr -d '\r\n')
        _lp_pass=$(printf '%s' "$_lp_pass" | tr -d '\r\n')
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        conf_set LOCAL_PROXY_ENABLED "$_lp_en" 0
        conf_set LOCAL_PROXY_ADDR "$_lp_addr" 1
        conf_set LOCAL_PROXY_PKG "$_lp_pkg" 1
        conf_set LOCAL_PROXY_USER "$_lp_user" 1
        conf_set LOCAL_PROXY_PASS "$_lp_pass" 1
        LOCAL_PROXY_ENABLED="$_lp_en"
        LOCAL_PROXY_ADDR="$_lp_addr"
        LOCAL_PROXY_PKG="$_lp_pkg"
        LOCAL_PROXY_USER="$_lp_user"
        LOCAL_PROXY_PASS="$_lp_pass"
        echo "[OK] Local proxy: $([ "$_lp_en" = 1 ] && echo "ON ($_lp_addr)" || echo "OFF")${_lp_pkg:+ | exclude: $_lp_pkg}"
        if [ "$ENGINE_MODE" = "running" ] || mh_running; then
            mh_hot_reload
        fi
        ;;
    dns-get)
        echo "PROXY_DOH=${PROXY_DOH:-}"
        echo "DIRECT_DOH=${DIRECT_DOH:-}"
        ;;
    dns-set)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        _old_pd="${PROXY_DOH:-}"
        _old_dd="${DIRECT_DOH:-}"
        _new_pd=$(printf '%s' "${2:-}" | tr -d '\r\n"' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
        _new_dd=$(printf '%s' "${3:-}" | tr -d '\r\n"' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
        conf_set PROXY_DOH "$_new_pd" 1
        conf_set DIRECT_DOH "$_new_dd" 1
        PROXY_DOH="$_new_pd"
        DIRECT_DOH="$_new_dd"
        _chk_log="$RUN_DIR/mihomo_check.log"
        if ! render_mh_cfg || ! "$MH_BIN" -t -d "$CFG_DIR" -f "$RUNTIME_CFG" >"$_chk_log" 2>&1; then
            conf_set PROXY_DOH "$_old_pd" 1
            conf_set DIRECT_DOH "$_old_dd" 1
            PROXY_DOH="$_old_pd"
            DIRECT_DOH="$_old_dd"
            render_mh_cfg >/dev/null 2>&1 || true
            echo "[ERR] Ошибка валидации Mihomo для DNS/DoH"
            tail -n 6 "$_chk_log" 2>/dev/null || true
            exit 1
        fi
        echo "[OK] DNS / DoH обновлён"
        if [ "$ENGINE_MODE" = "running" ] || mh_running; then
            mh_hot_reload --skip-render
        fi
        ;;
    adblock-get)
        echo "ADBLOCK_LIST=${ADBLOCK_LIST:-hagezi-pro}"
        _ab_cached=""
        for _ab_k in hagezi-pro hagezi-proplus hagezi-ultimate adblock-full adblock-lite oisd-big adguard-dns 1hosts-lite; do
            if [ -s "$CFG_DIR/rules/adblock_${_ab_k}.mrs" ]; then
                _ab_cached="${_ab_cached:+${_ab_cached},}${_ab_k}"
            elif [ "$_ab_k" = "hagezi-pro" ] && [ -s "$CFG_DIR/rules/fc3ba5b73f7465f74aa6940189b2f638" ]; then
                _ab_cached="${_ab_cached:+${_ab_cached},}${_ab_k}"
            fi
        done
        echo "CACHED=${_ab_cached}"
        ;;
    adblock-set)
        _ab_new="${2:-hagezi-pro}"
        case "$_ab_new" in
            off|hagezi-pro|hagezi-proplus|hagezi-ultimate|adblock-full|adblock-lite|oisd-big|adguard-dns|1hosts-lite) ;;
            *) echo "[ERR] Unknown AdBlock preset: $_ab_new"; exit 1 ;;
        esac
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        case "$_ab_new" in
            oisd-big|adguard-dns|1hosts-lite)
                if [ ! -s "$CFG_DIR/rules/adblock_${_ab_new}.mrs" ] || [ "${3:-}" = "force" ]; then
                    adblock_convert_build "$_ab_new" || exit 1
                else
                    echo "[OK] Using cached adblock_${_ab_new}.mrs"
                fi
                ;;
        esac
        _ab_old="${ADBLOCK_LIST:-hagezi-pro}"
        conf_set ADBLOCK_LIST "$_ab_new" 1
        ADBLOCK_LIST="$_ab_new"
        _chk_log="$RUN_DIR/mihomo_check.log"
        if ! render_mh_cfg || ! "$MH_BIN" -t -d "$CFG_DIR" -f "$RUNTIME_CFG" >"$_chk_log" 2>&1; then
            conf_set ADBLOCK_LIST "$_ab_old" 1
            ADBLOCK_LIST="$_ab_old"
            render_mh_cfg >/dev/null 2>&1 || true
            echo "[ERR] Ошибка валидации Mihomo для AdBlock: $_ab_new"
            tail -n 6 "$_chk_log" 2>/dev/null || true
            exit 1
        fi
        echo "[OK] AdBlock: $_ab_new"
        if [ "$ENGINE_MODE" = "running" ] || mh_running; then
            mh_hot_reload --skip-render
        fi
        ;;
    reload-sub)
        mh_reload_sub
        ;;
    open-ui)
        mh_open_ui
        ;;
    diag)
        . "$MODDIR/scripts/diag.sh"
        run_diag
        ;;
    logs-tail)
        . "$MODDIR/scripts/diag.sh"
        run_logs_tail
        ;;
    logs-clear)
        . "$MODDIR/scripts/diag.sh"
        run_logs_clear
        ;;
    tether-info)
        . "$MODDIR/scripts/diag.sh"
        run_tether_info
        ;;
    bench-z2)
        NEW_P="$2"
        case "$NEW_P" in ""|*/*|*..*|.*) exit 1 ;; esac
        PRESET_PATH=$(find_preset_file "$NEW_P" || true)
        [ -n "$PRESET_PATH" ] && [ -f "$PRESET_PATH" ] || exit 1
        _bz_pid="$RUN_DIR/nfqws2_bench.pid"
        _bz_args="$RUN_DIR/nfqws2_bench.args"
        if [ -f "$_bz_pid" ]; then
            IFS= read -r _zp < "$_bz_pid" 2>/dev/null || true
            [ -n "$_zp" ] && kill -9 "$_zp" 2>/dev/null || true
            rm -f "$_bz_pid"
        fi
        QNUM=201 z2_prep_args "$PRESET_PATH" "$_bz_args" || exit 1
        sed -i "s/^--qnum=.*/--qnum=201/" "$_bz_args" 2>/dev/null || true
        z2_exec "$_bz_args" --daemon --pidfile="$_bz_pid" >/dev/null 2>&1
        _bw=0
        while [ "$_bw" -lt 15 ]; do
            [ -f "$_bz_pid" ] && kill -0 "$(cat "$_bz_pid" 2>/dev/null)" 2>/dev/null && break
            _bw=$((_bw + 1))
            sleep 0.1 2>/dev/null || sleep 1
        done
        [ -f "$_bz_pid" ] && kill -0 "$(cat "$_bz_pid" 2>/dev/null)" 2>/dev/null || exit 1
        ;;
    bench-z2-stop)
        _bz_pid="$RUN_DIR/nfqws2_bench.pid"
        if [ -f "$_bz_pid" ]; then
            IFS= read -r _zp < "$_bz_pid" 2>/dev/null || true
            [ -n "$_zp" ] && kill -9 "$_zp" 2>/dev/null || true
            rm -f "$_bz_pid"
        fi
        rm -f "$RUN_DIR/nfqws2_bench.args"
        ;;
    bridge-check)
        _bc_addr=$(printf '%s' "${2:-${LOCAL_PROXY_ADDR:-127.0.0.1:1080}}" | tr -d '[:space:]')
        _bc_h="${_bc_addr%:*}"
        _bc_p="${_bc_addr##*:}"
        case "$_bc_p" in ''|*[!0-9]*) echo "[ERR] Некорректный порт в адресе: $_bc_addr"; exit 1 ;; esac
        [ -n "$_bc_h" ] || { echo "[ERR] Не указан хост"; exit 1; }
        _bc_bb=$(find_busybox || true)
        if [ -n "$_bc_bb" ]; then
            if "$_bc_bb" nc -z -w 2 "$_bc_h" "$_bc_p" >/dev/null 2>&1; then
                echo "[OK] Мост доступен: ${_bc_addr}"
                exit 0
            fi
            echo "[ERR] Мост не отвечает: ${_bc_addr} (проверьте, запущено ли приложение-мост)"
            exit 1
        fi
        echo "[ERR] busybox недоступен для проверки порта"
        exit 1
        ;;
    preset-bench)
        NEW_P="$2"
        case "$NEW_P" in ""|*/*|*..*|.*) exit 1 ;; esac
        find_preset_file "$NEW_P" >/dev/null 2>&1 || exit 1
        acquire_lock || exit 1
        if [ -f "$Z2_PID" ]; then
            IFS= read -r _zp < "$Z2_PID" 2>/dev/null
            [ -n "$_zp" ] && kill -9 "$_zp" 2>/dev/null
            rm -f "$Z2_PID"
        fi
        for _zp in $(pidof nfqws2 2>/dev/null); do kill -9 "$_zp" 2>/dev/null; done
        PRESET_PATH=$(find_preset_file "$NEW_P" || true)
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
        echo "STATUS=$(print_status)"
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
        echo "Z2_ENABLED=$Z2_ENABLED"
        echo "Z2_VOICE_UDP=$Z2_VOICE_UDP"
        echo "Z2_QUIC_BLOCK=$Z2_QUIC_BLOCK"
        echo "SUB_UA=$SUB_UA"
        echo "DNS_PORT=$DNS_PORT"
        echo "LOCAL_PROXY_ENABLED=$LOCAL_PROXY_ENABLED"
        echo "LOCAL_PROXY_ADDR=$LOCAL_PROXY_ADDR"
        echo "LOCAL_PROXY_PKG=$LOCAL_PROXY_PKG"
        echo "LOCAL_PROXY_USER=$LOCAL_PROXY_USER"
        echo "LOCAL_PROXY_PASS=$LOCAL_PROXY_PASS"
        echo "APP_FILTER_MODE=${APP_FILTER_MODE:-off}"
        echo "APP_FILTER_LIST=${APP_FILTER_LIST:-}"
        _pdns=$(settings get global private_dns_mode 2>/dev/null | tr -d '\r\n[:space:]')
        [ -n "$_pdns" ] && [ "$_pdns" != "null" ] || _pdns="off"
        echo "PRIVATE_DNS=$_pdns"
        _uip_b64=""
        if [ -s "$UI_PREFS_FILE" ]; then
            _uip_b64=$(base64 < "$UI_PREFS_FILE" 2>/dev/null | tr -d '\r\n' || true)
        fi
        echo "UI_PREFS_B64=$_uip_b64"
        _nfq=0
        if [ -r /proc/net/ip_tables_targets ] && grep -qE '^[[:space:]]*NFQUEUE[[:space:]]*$' /proc/net/ip_tables_targets 2>/dev/null; then
            _nfq=1
        elif command -v iptables >/dev/null 2>&1; then
            if iptables -w 2 -t mangle -C ZAPRET2_POST -j NFQUEUE >/dev/null 2>&1 \
                || iptables -w 2 -t mangle -S ZAPRET2_POST 2>/dev/null | grep -q 'NFQUEUE'; then
                _nfq=1
            fi
        fi
        echo "NFQUEUE_OK=$_nfq"
        _mp=$(cat "$MH_PID" 2>/dev/null || pidof mihomo || true)
        _zp=$(cat "$Z2_PID" 2>/dev/null || pidof nfqws2 || true)
        echo "MH_RSS_KB=$(proc_rss_kb "$_mp")"
        echo "Z2_RSS_KB=$(proc_rss_kb "$_zp")"
        echo "MCP_ENABLED=${MCP_ENABLED:-0}"
        echo "MCP_PORT=${MCP_PORT:-8791}"
        echo "ADBLOCK_LIST=${ADBLOCK_LIST:-hagezi-pro}"
        if [ -d /sys/class/net/MetaTun ]; then
            echo "TUN_UP=1"
            echo "TUN_MTU=$(cat /sys/class/net/MetaTun/mtu 2>/dev/null || echo '')"
        else
            echo "TUN_UP=0"
            echo "TUN_MTU="
        fi
        if mcp_running; then
            echo "MCP_RUNNING=1"
            echo "MCP_PID=$(cat "$MCP_PID" 2>/dev/null || pidof netbypass-mcp || true)"
        else
            echo "MCP_RUNNING=0"
            echo "MCP_PID="
        fi
        [ -s "$MCP_TOKEN_FILE" ] && echo "MCP_HAS_TOKEN=1" || echo "MCP_HAS_TOKEN=0"
        if alive_pid "$TEST_PID"; then
            echo "TEST_STATE=RUNNING"
        else
            echo "TEST_STATE=IDLE"
        fi
        echo "===PRESETS==="
        {
            [ -d "$CUSTOM_PRESETS_DIR" ] && for _pf in "$CUSTOM_PRESETS_DIR"/*.txt; do
                [ -f "$_pf" ] && echo "${_pf##*/}"
            done
            for _pf in "$Z2_DIR/presets"/*.txt; do
                [ -f "$_pf" ] && echo "${_pf##*/}"
            done
        } | sort -u
        echo "===CUSTOM_PRESETS==="
        if [ -d "$CUSTOM_PRESETS_DIR" ]; then
            for _pf in "$CUSTOM_PRESETS_DIR"/*.txt; do
                [ -f "$_pf" ] && echo "${_pf##*/}"
            done
        fi
        echo "===TESTLOG==="
        tail -n 90 "$TEST_LOG" 2>/dev/null || true
        ;;
    ui-prefs-get)
        if [ -s "$UI_PREFS_FILE" ]; then
            cat "$UI_PREFS_FILE" 2>/dev/null || echo '{}'
        else
            echo '{}'
        fi
        ;;
    ui-prefs-set)
        _b64="$2"
        [ -n "$_b64" ] || { echo "[ERR] Пустые настройки UI"; exit 1; }
        _tmp_uip="$RUN_DIR/.ui_prefs.tmp.$$"
        if ! printf '%s' "$_b64" | base64 -d | tr -d '\r' > "$_tmp_uip" 2>/dev/null; then
            rm -f "$_tmp_uip"
            echo "[ERR] Ошибка декодирования Base64"
            exit 1
        fi
        _sz=$(wc -c < "$_tmp_uip" 2>/dev/null | tr -d '[:space:]')
        if [ -z "$_sz" ] || [ "$_sz" -le 0 ] || [ "$_sz" -gt 65536 ]; then
            rm -f "$_tmp_uip"
            echo "[ERR] Недопустимый размер ui_prefs.json"
            exit 1
        fi
        _first=$(tr -d ' \t\n' < "$_tmp_uip" | cut -c1)
        if [ "$_first" != "{" ]; then
            rm -f "$_tmp_uip"
            echo "[ERR] Ожидался JSON-объект"
            exit 1
        fi
        chmod 0600 "$_tmp_uip" 2>/dev/null || true
        mv -f "$_tmp_uip" "$UI_PREFS_FILE"
        echo "[OK] Настройки UI сохранены"
        ;;
    preset-quiet)
        NEW_P="$2"
        case "$NEW_P" in ""|*/*|*..*|.*) exit 1 ;; esac
        find_preset_file "$NEW_P" >/dev/null 2>&1 || exit 1
        acquire_lock || exit 1
        conf_set ACTIVE_PRESET "$NEW_P" 1
        ;;
    preset)
        NEW_P="$2"
        case "$NEW_P" in ""|*/*|*..*|.*) echo "Usage: $0 preset <name.txt>"; exit 1 ;; esac
        find_preset_file "$NEW_P" >/dev/null 2>&1 || { echo "[ERR] Preset not found: $NEW_P"; exit 1; }
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        conf_set ACTIVE_PRESET "$NEW_P" 1
        if [ "$AUTO_NET" = 1 ]; then
            if wifi_active; then
                conf_set WIFI_PRESET "$NEW_P" 1
                WIFI_PRESET="$NEW_P"
            else
                conf_set MOBILE_PRESET "$NEW_P" 1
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
        find_preset_file "$NEW_P" >/dev/null 2>&1 || exit 1
        acquire_lock || exit 1
        case "$TARGET" in
            wifi)   conf_set WIFI_PRESET "$NEW_P" 1 ;;
            mobile) conf_set MOBILE_PRESET "$NEW_P" 1 ;;
            *) exit 1 ;;
        esac
        ;;
    netpreset)
        TARGET="$2"; NEW_P="$3"
        case "$NEW_P" in ""|*/*|*..*|.*) echo "Usage: $0 netpreset {wifi|mobile} <name.txt>"; exit 1 ;; esac
        find_preset_file "$NEW_P" >/dev/null 2>&1 || { echo "[ERR] Preset not found: $NEW_P"; exit 1; }
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        case "$TARGET" in
            wifi)   conf_set WIFI_PRESET "$NEW_P" 1; WIFI_PRESET="$NEW_P"; echo "[OK] Wi-Fi preset: $NEW_P" ;;
            mobile) conf_set MOBILE_PRESET "$NEW_P" 1; MOBILE_PRESET="$NEW_P"; echo "[OK] Mobile preset: $NEW_P" ;;
            *) echo "Usage: $0 netpreset {wifi|mobile} <name.txt>"; exit 1 ;;
        esac
        reload_z2
        ;;
    netpreset-both)
        W_P="$2"; M_P="$3"
        case "$W_P" in ""|*/*|*..*|.*) echo "Usage: $0 netpreset-both <wifi.txt> <mobile.txt>"; exit 1 ;; esac
        case "$M_P" in ""|*/*|*..*|.*) echo "Usage: $0 netpreset-both <wifi.txt> <mobile.txt>"; exit 1 ;; esac
        find_preset_file "$W_P" >/dev/null 2>&1 || { echo "[ERR] Wi-Fi preset not found: $W_P"; exit 1; }
        find_preset_file "$M_P" >/dev/null 2>&1 || { echo "[ERR] Mobile preset not found: $M_P"; exit 1; }
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        conf_set WIFI_PRESET "$W_P" 1
        conf_set MOBILE_PRESET "$M_P" 1
        WIFI_PRESET="$W_P"
        MOBILE_PRESET="$M_P"
        echo "[OK] Wi-Fi: $W_P | Mobile: $M_P"
        reload_z2
        ;;
    preset-read)
        _pn="$2"
        _pf=$(find_preset_file "$_pn" || true)
        [ -n "$_pf" ] && [ -f "$_pf" ] || { echo "[ERR] Preset not found: $_pn"; exit 1; }
        cat "$_pf"
        ;;
    preset-validate)
        _b64="$2"
        [ -n "$_b64" ] || { echo "[ERR] Пустой текст стратегии"; exit 1; }
        _tmp_p="$RUN_DIR/custom_val.$$.txt"
        _tmp_a="$RUN_DIR/custom_val.$$.args"
        _tmp_l="$RUN_DIR/custom_val.$$.log"
        printf '%s' "$_b64" | base64 -d > "$_tmp_p" 2>/dev/null || { rm -f "$_tmp_p"; echo "[ERR] Ошибка декодирования Base64"; exit 1; }
        if [ ! -s "$_tmp_p" ] || [ -z "$(tr -d '[:space:]' < "$_tmp_p" 2>/dev/null)" ]; then
            rm -f "$_tmp_p"
            echo "[ERR] Ошибка декодирования Base64 или пустой текст стратегии"
            exit 1
        fi
        if ! grep -q -- '--lua-init=' "$_tmp_p" 2>/dev/null; then
            _body=$(cat "$_tmp_p")
            {
                echo "--lua-init=@lua/zapret-lib.lua"
                echo "--lua-init=@lua/zapret-antidpi.lua"
                echo "--lua-init=@lua/zapret-auto.lua"
                echo "--lua-init=@lua/custom_funcs.lua"
                echo "--lua-init=@lua/custom_diag.lua"
                echo "--lua-init=@lua/zapret-multishake.lua"
                echo "--ctrack-disable=0"
                echo "--ipcache-lifetime=8400"
                echo "--ipcache-hostname=1"
                echo "--blob=fake_tls:@bin/fake_tls_1.bin"
                echo "--blob=fake_quic:@bin/fake_quic.bin"
                echo "--blob=tls_google:@bin/tls_clienthello_www_google_com.bin"
                echo "--blob=quic_google:@bin/quic_initial_www_google_com.bin"
                printf '%s\n' "$_body"
            } > "$_tmp_p"
        fi
        if z2_dry_run "$_tmp_p" "$_tmp_a" "$_tmp_l"; then
            rm -f "$_tmp_p" "$_tmp_a" "$_tmp_l"
            echo "[OK] Синтаксис стратегии корректен (--dry-run)"
        else
            _rc=$?
            echo "[ERR] Ошибка синтаксиса (код $_rc):"
            tail -n 6 "$_tmp_l" 2>/dev/null || true
            rm -f "$_tmp_p" "$_tmp_a" "$_tmp_l"
            exit 1
        fi
        ;;
    preset-save)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        save_custom_preset "$2" "$3" || exit 1
        ;;
    preset-delete)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        _pn="$2"
        case "$_pn" in ""|*/*|*..*|.*) echo "[ERR] Недопустимое имя"; exit 1 ;; esac
        [ -f "$CUSTOM_PRESETS_DIR/$_pn" ] || { echo "[ERR] Пользовательская стратегия не найдена: $_pn"; exit 1; }
        rm -f "$CUSTOM_PRESETS_DIR/$_pn"
        _fb=$(ls -1 "$Z2_DIR/presets"/*.txt 2>/dev/null | head -n 1)
        _fb="${_fb##*/}"
        [ -n "$_fb" ] || _fb="Default.txt"
        [ "$ACTIVE_PRESET" = "$_pn" ] && conf_set ACTIVE_PRESET "$_fb" 1
        [ "$WIFI_PRESET" = "$_pn" ] && conf_set WIFI_PRESET "$_fb" 1
        [ "$MOBILE_PRESET" = "$_pn" ] && conf_set MOBILE_PRESET "$_fb" 1
        echo "[OK] Удалена стратегия: $_pn"
        ;;
    backup-apply)
        _b64="$2"
        [ -n "$_b64" ] || { echo "[ERR] Пустой payload резервной копии"; exit 1; }
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        _tmp_bk="$RUN_DIR/bk_apply.$$.txt"
        printf '%s' "$_b64" | base64 -d > "$_tmp_bk" 2>/dev/null || { rm -f "$_tmp_bk"; echo "[ERR] Ошибка декодирования резервной копии"; exit 1; }
        while IFS= read -r _line <&3 || [ -n "$_line" ]; do
            [ -n "$_line" ] || continue
            _k="${_line%%=*}"
            _v="${_line#*=}"
            case "$_k" in
                SUB_UA)
                    case "$_v" in default|v2rayng|happ|clashmeta|flclash|mihomo|clash-verge|hiddify) conf_set SUB_UA "$_v" 1; SUB_UA="$_v" ;; esac
                    ;;
                SUB_URL)
                    if [ -n "$_v" ]; then
                        printf '%s\n' "$_v" > "$SUB_FILE"
                        chmod 0600 "$SUB_FILE" 2>/dev/null || true
                    else
                        rm -f "$SUB_FILE"
                    fi
                    ;;
                NODES_B64)
                    if [ -n "$_v" ]; then
                        _btmp="$RUN_DIR/.bk_nodes.tmp.$$"
                        if b64_decode_file "$_v" "$_btmp" && [ -s "$_btmp" ]; then
                            tr -d '\r' < "$_btmp" > "${_btmp}.lf" && mv -f "${_btmp}.lf" "$NODES_FILE" && chmod 0600 "$NODES_FILE" 2>/dev/null || true
                        else
                            echo "[WARN] NODES_B64 decode failed — keeping existing file"
                        fi
                        rm -f "$_btmp" "${_btmp}.lf"
                    else
                        rm -f "$NODES_FILE"
                    fi
                    ;;
                CUSTOM_GROUPS_B64)
                    _cg_dst="${CUSTOM_GROUPS_FILE:-$RUN_DIR/custom_groups.conf}"
                    if [ -n "$_v" ]; then
                        _btmp="$RUN_DIR/.bk_groups.tmp.$$"
                        if b64_decode_file "$_v" "$_btmp" && [ -s "$_btmp" ]; then
                            tr -d '\r' < "$_btmp" > "${_btmp}.lf" && mv -f "${_btmp}.lf" "$_cg_dst" && chmod 0600 "$_cg_dst" 2>/dev/null || true
                        else
                            echo "[WARN] CUSTOM_GROUPS_B64 decode failed — keeping existing file"
                        fi
                        rm -f "$_btmp" "${_btmp}.lf"
                    else
                        rm -f "$_cg_dst"
                    fi
                    ;;
                CUSTOM_RULES_B64)
                    _cr_dst="${CUSTOM_RULES_FILE:-$RUN_DIR/custom_rules.conf}"
                    if [ -n "$_v" ]; then
                        _btmp="$RUN_DIR/.bk_crules.tmp.$$"
                        if b64_decode_file "$_v" "$_btmp" && [ -s "$_btmp" ]; then
                            tr -d '\r' < "$_btmp" > "${_btmp}.lf" && mv -f "${_btmp}.lf" "$_cr_dst" && chmod 0600 "$_cr_dst" 2>/dev/null || true
                        else
                            echo "[WARN] CUSTOM_RULES_B64 decode failed — keeping existing file"
                        fi
                        rm -f "$_btmp" "${_btmp}.lf"
                    else
                        rm -f "$_cr_dst"
                    fi
                    ;;
                APP_RULES_B64)
                    _ar_dst="${APP_RULES_FILE:-$RUN_DIR/app_rules.conf}"
                    if [ -n "$_v" ]; then
                        _btmp="$RUN_DIR/.bk_arules.tmp.$$"
                        if b64_decode_file "$_v" "$_btmp" && [ -s "$_btmp" ]; then
                            tr -d '\r' < "$_btmp" > "${_btmp}.lf" && mv -f "${_btmp}.lf" "$_ar_dst" && chmod 0600 "$_ar_dst" 2>/dev/null || true
                        else
                            echo "[WARN] APP_RULES_B64 decode failed — keeping existing file"
                        fi
                        rm -f "$_btmp" "${_btmp}.lf"
                    else
                        rm -f "$_ar_dst"
                    fi
                    ;;
                DOMAIN_RULES_B64)
                    _dr_dst="${DOMAIN_RULES_FILE:-$RUN_DIR/domain_rules.conf}"
                    if [ -n "$_v" ]; then
                        _btmp="$RUN_DIR/.bk_drules.tmp.$$"
                        if b64_decode_file "$_v" "$_btmp" && [ -s "$_btmp" ]; then
                            tr -d '\r' < "$_btmp" > "${_btmp}.lf" && mv -f "${_btmp}.lf" "$_dr_dst" && chmod 0600 "$_dr_dst" 2>/dev/null || true
                        else
                            echo "[WARN] DOMAIN_RULES_B64 decode failed — keeping existing file"
                        fi
                        rm -f "$_btmp" "${_btmp}.lf"
                    else
                        rm -f "$_dr_dst"
                    fi
                    ;;
                UI_PREFS_B64)
                    if [ -n "$_v" ]; then
                        _tmp_uip="$RUN_DIR/.ui_prefs.tmp.$$"
                        if printf '%s' "$_v" | base64 -d | tr -d '\r' > "$_tmp_uip" 2>/dev/null; then
                            _sz=$(wc -c < "$_tmp_uip" 2>/dev/null | tr -d '[:space:]')
                            _first=$(tr -d ' \t\n' < "$_tmp_uip" | cut -c1)
                            if [ -n "$_sz" ] && [ "$_sz" -gt 0 ] && [ "$_sz" -le 65536 ] && [ "$_first" = "{" ]; then
                                chmod 0600 "$_tmp_uip" 2>/dev/null || true
                                mv -f "$_tmp_uip" "$UI_PREFS_FILE"
                            else
                                rm -f "$_tmp_uip"
                            fi
                        else
                            rm -f "$_tmp_uip"
                        fi
                    fi
                    ;;
                BOOT_MODE)
                    case "$_v" in auto|none) conf_set BOOT_MODE "$_v" 0; BOOT_MODE="$_v" ;; esac
                    ;;
                AUTO_NET)
                    case "$_v" in 0|1) conf_set AUTO_NET "$_v" 0; AUTO_NET="$_v" ;; esac
                    ;;
                WATCHDOG)
                    case "$_v" in 0|1) conf_set WATCHDOG "$_v" 0; WATCHDOG="$_v" ;; esac
                    ;;
                Z2_ENABLED)
                    case "$_v" in 0|1) conf_set Z2_ENABLED "$_v" 0; Z2_ENABLED="$_v" ;; esac
                    ;;
                Z2_VOICE_UDP)
                    case "$_v" in 0|1) conf_set Z2_VOICE_UDP "$_v" 0; Z2_VOICE_UDP="$_v" ;; esac
                    ;;
                Z2_QUIC_BLOCK)
                    case "$_v" in 0|1) conf_set Z2_QUIC_BLOCK "$_v" 0; Z2_QUIC_BLOCK="$_v" ;; esac
                    ;;
                WIFI_PRESET)
                    if find_preset_file "$_v" >/dev/null 2>&1; then
                        conf_set WIFI_PRESET "$_v" 1; WIFI_PRESET="$_v"
                    fi
                    ;;
                MOBILE_PRESET)
                    if find_preset_file "$_v" >/dev/null 2>&1; then
                        conf_set MOBILE_PRESET "$_v" 1; MOBILE_PRESET="$_v"
                    fi
                    ;;
                LP_EN)
                    case "$_v" in 0|1) conf_set LOCAL_PROXY_ENABLED "$_v" 0; LOCAL_PROXY_ENABLED="$_v" ;; esac
                    ;;
                LP_ADDR)
                    [ -n "$_v" ] && { conf_set LOCAL_PROXY_ADDR "$_v" 1; LOCAL_PROXY_ADDR="$_v"; }
                    ;;
                LP_PKG)
                    conf_set LOCAL_PROXY_PKG "$_v" 1; LOCAL_PROXY_PKG="$_v"
                    ;;
                LP_USER)
                    conf_set LOCAL_PROXY_USER "$_v" 1; LOCAL_PROXY_USER="$_v"
                    ;;
                LP_PASS)
                    conf_set LOCAL_PROXY_PASS "$_v" 1; LOCAL_PROXY_PASS="$_v"
                    ;;
                AF_MODE)
                    case "$_v" in off|exclude|include) conf_set APP_FILTER_MODE "$_v" 0; APP_FILTER_MODE="$_v" ;; esac
                    ;;
                AF_LIST)
                    conf_set APP_FILTER_LIST "$_v" 1; APP_FILTER_LIST="$_v"
                    ;;
                PROXY_DOH)
                    conf_set PROXY_DOH "$_v" 1; PROXY_DOH="$_v"
                    ;;
                DIRECT_DOH)
                    conf_set DIRECT_DOH "$_v" 1; DIRECT_DOH="$_v"
                    ;;
                ADBLOCK_LIST)
                    case "$_v" in
                        off|hagezi-pro|hagezi-proplus|hagezi-ultimate|adblock-full|adblock-lite|oisd-big|adguard-dns|1hosts-lite)
                            conf_set ADBLOCK_LIST "$_v" 1; ADBLOCK_LIST="$_v"
                            ;;
                    esac
                    ;;
                CP_SAVE)
                    _cp_name=$(printf "%s" "$_v" | cut -d"|" -f1)
                    _cp_b64=$(printf "%s" "$_v" | cut -d"|" -f2-)
                    save_custom_preset "$_cp_name" "$_cp_b64" || true
                    ;;
            esac
        done 3< "$_tmp_bk"
        rm -f "$_tmp_bk"
        if [ "$APP_FILTER_MODE" != "off" ] && [ -z "$APP_FILTER_LIST" ]; then
            conf_set APP_FILTER_MODE "off" 0
            APP_FILTER_MODE="off"
        fi
        echo "[OK] Настройки из резервной копии применены"
        if [ "$ENGINE_MODE" = "running" ] || mh_running || z2_running; then
            start_engine
        fi
        ;;
    autonet)
        case "$2" in
            0|1)
                acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
                conf_set AUTO_NET "$2" 0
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
    z2-enabled)
        case "$2" in
            0|1)
                acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
                conf_set Z2_ENABLED "$2" 0
                Z2_ENABLED="$2"
                echo "[OK] Z2_ENABLED=$2"
                if [ "$ENGINE_MODE" = "running" ] || mh_running || z2_running; then
                    if [ "$2" = 1 ]; then
                        start_z2_core && echo "[OK] Zapret2 started ($NET_TYPE: $ACTIVE_PRESET)"
                    else
                        kill_proc "$Z2_PID" nfqws2
                        /system/bin/sh "$FW" z2-stop >/dev/null 2>&1 || true
                        echo "[OK] Zapret2 stopped"
                    fi
                    mh_running && mh_hot_reload >/dev/null 2>&1 || true
                fi
                ;;
            *) echo "Usage: $0 z2-enabled {0|1}"; exit 1 ;;
        esac
        ;;
    voice-udp)
        case "$2" in
            0|1)
                acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
                conf_set Z2_VOICE_UDP "$2" 0
                Z2_VOICE_UDP="$2"
                echo "[OK] Z2_VOICE_UDP=$2"
                if [ "$ENGINE_MODE" = "running" ] || z2_running; then
                    reload_z2
                fi
                ;;
            *) echo "Usage: $0 voice-udp {0|1}"; exit 1 ;;
        esac
        ;;
    quic-block)
        case "$2" in
            0|1)
                acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
                conf_set Z2_QUIC_BLOCK "$2" 0
                Z2_QUIC_BLOCK="$2"
                echo "[OK] Z2_QUIC_BLOCK=$2"
                if [ "$ENGINE_MODE" = "running" ] || z2_running || mh_running; then
                    /system/bin/sh "$FW" quic-sync >/dev/null 2>&1 || true
                    if [ "$Z2_ENABLED" = 1 ] && z2_running; then
                        reload_z2
                    fi
                fi
                ;;
            *) echo "Usage: $0 quic-block {0|1}"; exit 1 ;;
        esac
        ;;
    net-probe)
        . "$MODDIR/scripts/diag.sh"
        net_probe_block
        ;;

    watchdog)
        case "$2" in
            0|1)
                acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
                conf_set WATCHDOG "$2" 0
                WATCHDOG="$2"
                echo "[OK] WATCHDOG=$2"
                if [ "$2" = 0 ]; then
                    [ "$AUTO_NET" = 0 ] && stop_wd || true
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
                conf_set BOOT_MODE none 0
                echo "[OK] Автозапуск: none"
                ;;
            auto)
                acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
                conf_set BOOT_MODE auto 0
                echo "[OK] Автозапуск: auto"
                ;;
            *) echo "Usage: $0 boot {none|auto}"; exit 1 ;;
        esac
        ;;
    test)
        shift
        /system/bin/sh "$MODDIR/scripts/test_strategies.sh" "$@"
        ;;
    test-bg)
        shift
        if alive_pid "$TEST_PID" test_strategies.sh; then
            echo "[BUSY] Test already running (PID $(cat "$TEST_PID" 2>/dev/null))"
            exit 0
        fi
        _is_resume=0
        for _ta in "$@"; do
            [ "$_ta" = "--resume" ] && _is_resume=1
        done
        if [ "$_is_resume" = 1 ] && [ -s "$TEST_LOG" ]; then
            echo "=== RESUME REQUESTED ($(date)) ===" >> "$TEST_LOG"
            if command -v setsid >/dev/null 2>&1; then
                setsid /system/bin/sh "$MODDIR/scripts/test_strategies.sh" "$@" >>"$TEST_LOG" 2>&1 </dev/null &
            else
                nohup /system/bin/sh "$MODDIR/scripts/test_strategies.sh" "$@" >>"$TEST_LOG" 2>&1 </dev/null &
            fi
        else
            : > "$TEST_LOG"
            if command -v setsid >/dev/null 2>&1; then
                setsid /system/bin/sh "$MODDIR/scripts/test_strategies.sh" "$@" >"$TEST_LOG" 2>&1 </dev/null &
            else
                nohup /system/bin/sh "$MODDIR/scripts/test_strategies.sh" "$@" >"$TEST_LOG" 2>&1 </dev/null &
            fi
        fi
        _tpid=$!
        echo "$_tpid" > "$TEST_PID"
        escape_cgroup "$_tpid"
        echo "[OK] Test started in background (PID $_tpid)"
        ;;
    test-stop)
        if [ -f "$TEST_PID" ]; then
            IFS= read -r _tp < "$TEST_PID" 2>/dev/null
            _was_alive=0
            if [ -n "$_tp" ] && kill -0 "$_tp" 2>/dev/null; then
                _was_alive=1
                for _cp in $(ps -ef 2>/dev/null | awk -v p="$_tp" '$3 == p && !/awk/ {print $2}'); do
                    kill -TERM "$_cp" 2>/dev/null || true
                done
                kill -TERM "$_tp" 2>/dev/null || true
                _w=0
                while [ "$_w" -lt 80 ]; do
                    kill -0 "$_tp" 2>/dev/null || break
                    _w=$((_w + 1))
                    sleep 0.5 2>/dev/null || sleep 1
                done
                if kill -0 "$_tp" 2>/dev/null; then
                    kill -9 -"$_tp" 2>/dev/null || true
                    kill -9 "$_tp" 2>/dev/null || true
                fi
            fi
            rm -f "$TEST_PID" "$RUN_DIR"/wget.tmp.* "$RUN_DIR"/wbody.* "$RUN_DIR"/chk_*.* 2>/dev/null
            [ "$_was_alive" = 1 ] && echo "[OK] Test stopped (PID $_tp)" >> "$TEST_LOG"
            if [ "$ENGINE_MODE" = "running" ] && ! mh_running; then
                acquire_lock && start_engine >/dev/null 2>&1 || true
            fi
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
        [ -f "$TEST_LOG" ] && cat "$TEST_LOG" 2>/dev/null || true
        ;;
    update)
        shift
        /system/bin/sh "$MODDIR/update.sh" "$@"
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
            setsid /system/bin/sh "$MODDIR/update.sh" "$@" >"$UPD_LOG" 2>&1 </dev/null &
        else
            nohup /system/bin/sh "$MODDIR/update.sh" "$@" >"$UPD_LOG" 2>&1 </dev/null &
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
    mcp-enabled)
        case "${2:-}" in
            0)
                acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
                conf_set MCP_ENABLED 0 0
                MCP_ENABLED=0
                stop_mcp
                echo "[OK] MCP-сервер остановлен (MCP_ENABLED=0)"
                ;;
            1)
                acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
                conf_set MCP_ENABLED 1 0
                MCP_ENABLED=1
                if start_mcp; then
                    echo "[OK] MCP-сервер запущен (127.0.0.1:${MCP_PORT:-8791}, PID $(cat "$MCP_PID" 2>/dev/null))"
                else
                    conf_set MCP_ENABLED 0 0
                    exit 1
                fi
                ;;
            *) echo "Usage: $0 mcp-enabled {0|1}"; exit 1 ;;
        esac
        ;;
    mcp-status)
        _mst="STOPPED"
        _mpid=""
        if mcp_running; then
            _mst="RUNNING"
            _mpid=$(cat "$MCP_PID" 2>/dev/null || pidof netbypass-mcp || true)
        fi
        _mtok="missing"
        [ -s "$MCP_TOKEN_FILE" ] && _mtok="set"
        echo "$_mst | Port: ${MCP_PORT:-8791} | PID: ${_mpid:--} | Token: $_mtok | Enabled: ${MCP_ENABLED:-0}"
        ;;
    mcp-port)
        _np="${2:-}"
        case "$_np" in
            ''|*[!0-9]*) echo "[ERR] Invalid port"; exit 1 ;;
        esac
        if [ "$_np" -lt 1024 ] || [ "$_np" -gt 65535 ]; then
            echo "[ERR] Port must be 1024..65535"; exit 1
        fi
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        conf_set MCP_PORT "$_np" 0
        MCP_PORT="$_np"
        if mcp_running; then
            stop_mcp
            start_mcp || exit 1
        fi
        echo "[OK] MCP_PORT=$MCP_PORT"
        ;;
    mcp-token-rotate)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        rm -f "$MCP_TOKEN_FILE" 2>/dev/null || true
        ensure_mcp_token || exit 1
        if mcp_running; then
            stop_mcp
            start_mcp || exit 1
        fi
        echo "[OK] MCP token rotated"
        ;;
    an-capture)
        _ac_sec="${2:-30}"
        case "$_ac_sec" in ''|*[!0-9]*) _ac_sec=30 ;; esac
        [ "$_ac_sec" -lt 5 ] && _ac_sec=5
        [ "$_ac_sec" -gt 120 ] && _ac_sec=120
        _ac_log="$RUN_DIR/an_capture.log"
        _ac_pid="$RUN_DIR/an_capture.pid"
        if [ -f "$_ac_pid" ] && kill -0 "$(cat "$_ac_pid" 2>/dev/null)" 2>/dev/null; then
            kill "$(cat "$_ac_pid" 2>/dev/null)" 2>/dev/null || true
        fi
        _cb="$MODDIR/bin/curl"
        [ -x "$_cb" ] || _cb=$(command -v curl 2>/dev/null || true)
        [ -n "$_cb" ] || { echo "[ERR] curl not found"; exit 1; }
        _mp=$(grep -m1 '^external-controller:' "$RUNTIME_CFG" 2>/dev/null | sed 's/.*://; s/[^0-9]//g')
        [ -n "$_mp" ] || _mp=9090
        _ms=$(grep -m1 '^secret:' "$RUNTIME_CFG" 2>/dev/null | sed 's/^secret:[[:space:]]*//; s/["'\''[:space:]]//g')
        : > "$_ac_log"
        chmod 0600 "$_ac_log" 2>/dev/null || true
        if [ -n "$_ms" ]; then
            nohup "$_cb" -sS -N --max-time "$_ac_sec" -H "Authorization: Bearer $_ms" "http://127.0.0.1:${_mp}/logs?level=info" > "$_ac_log" 2>/dev/null </dev/null &
        else
            nohup "$_cb" -sS -N --max-time "$_ac_sec" "http://127.0.0.1:${_mp}/logs?level=info" > "$_ac_log" 2>/dev/null </dev/null &
        fi
        echo "$!" > "$_ac_pid"
        echo "[OK] Запись запущена на ${_ac_sec} сек (PID $!)"
        ;;
    an-capture-read)
        _ac_log="$RUN_DIR/an_capture.log"
        _ac_pid="$RUN_DIR/an_capture.pid"
        if [ -f "$_ac_pid" ] && kill -0 "$(cat "$_ac_pid" 2>/dev/null)" 2>/dev/null; then
            echo "STATE=RUNNING"
        elif [ -s "$_ac_log" ]; then
            echo "STATE=DONE"
        else
            echo "STATE=IDLE"
        fi
        [ -s "$_ac_log" ] && tail -n 250 "$_ac_log" || true
        ;;
    ""|toggle)
        acquire_lock || { echo "[ERR] Lock busy"; exit 1; }
        if mh_running || z2_running; then
            stop_all
        else
            start_engine
        fi
        ;;
    *)
        echo "Usage: $0 {start|stop|toggle|status|reload-z2|bench-prep|sub|local-proxy|preset|netpreset|autonet|voice-udp|quic-block|net-probe|watchdog|boot|test|update}"
        exit 1
        ;;
esac
