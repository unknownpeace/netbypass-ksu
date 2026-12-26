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
RUNTIME_CFG="$RUN_DIR/config.yaml"
SUB_FILE="$RUN_DIR/sub.url"
NODES_FILE="$RUN_DIR/nodes.txt"
UI_PREFS_FILE="$RUN_DIR/ui_prefs.json"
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
[ -f "$CONF" ] && . "$CONF"

mkdir -p "$RUN_DIR"
trap 'release_lock' EXIT
trap 'release_lock; exit 1' INT TERM

. "$MODDIR/scripts/mihomo.sh"
. "$MODDIR/scripts/zapret2.sh"

stop_wd() {
    kill_pidfile "$WD_PID"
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
    echo "[OK] NetBypass RUNNING (MH=$(cat "$MH_PID" 2>/dev/null), Z2=$(cat "$Z2_PID" 2>/dev/null), $NET_TYPE: $ACTIVE_PRESET) | http://127.0.0.1:9090/ui"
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

net_probe_block() {
    resolve_preset
    _cb=$(find_curl || true)
    [ -n "$_cb" ] && [ -x "$_cb" ] || { echo "NET_PROBE: NO_CURL | curl не найден"; return 0; }
    _p_bb=$(find_busybox || true)
    _p_uid=9996
    _p_gid=3003
    _p_pref=8988
    _p_curl="/data/local/tmp/.nb_probe_curl.$$"
    _p_mode="CURRENT"
    _p_cmd_prefix=""
    _p_bin="$_cb"

    probe_cleanup() {
        if [ "$_p_mode" = "ISP_RAW" ]; then
            iptables -w 5 -t mangle -D ZAPRET2_POST -m owner --uid-owner "$_p_uid" -j RETURN 2>/dev/null || true
            ip rule del pref "$_p_pref" uidrange "${_p_uid}-${_p_uid}" goto 9010 2>/dev/null || true
            rm -f "$_p_curl"
        fi
    }

    if [ -n "$_p_bb" ] && "$_p_bb" setuidgid "${_p_uid}:${_p_gid}" true 2>/dev/null; then
        if cp "$_cb" "$_p_curl" 2>/dev/null && chmod 0755 "$_p_curl" 2>/dev/null; then
            ip rule del pref "$_p_pref" uidrange "${_p_uid}-${_p_uid}" goto 9010 2>/dev/null || true
            iptables -w 5 -t mangle -D ZAPRET2_POST -m owner --uid-owner "$_p_uid" -j RETURN 2>/dev/null || true
            if ip rule add pref "$_p_pref" uidrange "${_p_uid}-${_p_uid}" goto 9010 2>/dev/null; then
                iptables -w 5 -t mangle -I ZAPRET2_POST 1 -m owner --uid-owner "$_p_uid" -j RETURN 2>/dev/null || true
                _p_mode="ISP_RAW"
                _p_bin="$_p_curl"
            else
                rm -f "$_p_curl"
            fi
        fi
    fi

    _p_run() {
        if [ "$_p_mode" = "ISP_RAW" ]; then
            "$_p_bb" setuidgid "${_p_uid}:${_p_gid}" "$_p_bin" "$@"
        else
            "$_p_bin" "$@"
        fi
    }

    _ru_code=$(_p_run --resolve ya.ru:443:77.88.55.242 -sS -o /dev/null -w "%{http_code}" --connect-timeout 3 --max-time 4 "https://ya.ru/" 2>/dev/null || true)
    [ -n "$_ru_code" ] || _ru_code="000"
    _ru_ok=0
    case "$_ru_code" in 200|204|301|302) _ru_ok=1 ;; esac
    if [ "$_ru_ok" -eq 0 ]; then
        _ru2_code=$(_p_run --resolve ya.ru:443:5.255.255.242 -sS -o /dev/null -w "%{http_code}" --connect-timeout 2 --max-time 3 "https://ya.ru/" 2>/dev/null || true)
        [ -n "$_ru2_code" ] || _ru2_code="000"
        case "$_ru2_code" in 200|204|301|302) _ru_ok=1; _ru_code="$_ru2_code" ;; esac
    fi

    _cf_res=$(_p_run --doh-url https://dns.google/dns-query --resolve dns.google:443:8.8.8.8 -sS -o /dev/null -w "%{http_code} %{size_download} %{time_total}" --connect-timeout 3 --max-time 5 "https://speed.cloudflare.com/__down?bytes=40960" 2>/dev/null || true)
    _cf_code=$(printf '%s' "$_cf_res" | awk '{print ($1!="" ? $1 : "000")}')
    _cf_sz=$(printf '%s' "$_cf_res" | awk '{print ($2!="" ? $2 : "0")}')
    _cf_t=$(printf '%s' "$_cf_res" | awk '{print ($3!="" ? $3 : "0")}')

    probe_cleanup

    if [ "$_ru_ok" -eq 0 ] && [ "$_cf_code" = "000" ]; then
        echo "NET_PROBE: OFFLINE | MODE=$_p_mode | RU=$_ru_code | CF=$_cf_code (${_cf_sz} B) | Нет доступа к сети или DNS"
    elif [ "$_cf_code" = "200" ] && [ "${_cf_sz:-0}" -ge 32768 ] 2>/dev/null; then
        echo "NET_PROBE: OK | MODE=$_p_mode | RU=$_ru_code | CF=$_cf_code (${_cf_sz} B, ${_cf_t}s) | Прямой доступ >32 КБ без обрыва"
    elif [ "${_cf_sz:-0}" -gt 0 ] 2>/dev/null && [ "${_cf_sz:-0}" -lt 32768 ] 2>/dev/null; then
        echo "NET_PROBE: TSPU_16KB | MODE=$_p_mode | RU=$_ru_code | CF=$_cf_code (${_cf_sz} B, ${_cf_t}s) | ТСПУ рвёт поток на ${_cf_sz} Б"
    elif [ "$_ru_ok" -eq 1 ]; then
        echo "NET_PROBE: WHITELIST | MODE=$_p_mode | RU=$_ru_code | CF=$_cf_code (${_cf_sz} B) | Работает только белый список РФ — нужен Мост или Wi-Fi"
    else
        echo "NET_PROBE: PARTIAL | MODE=$_p_mode | RU=$_ru_code | CF=$_cf_code (${_cf_sz} B, ${_cf_t}s) | Нестандартный ответ сети"
    fi

    _dns_sys=$("$_cb" -sS -o /dev/null -w "%{http_code}" --connect-timeout 2 --max-time 3 "https://ya.ru/" 2>/dev/null || true)
    _dns_doh=$("$_cb" --doh-url https://dns.google/dns-query --resolve dns.google:443:8.8.8.8 -sS -o /dev/null -w "%{http_code}" --connect-timeout 2 --max-time 3 "https://1.1.1.1/cdn-cgi/trace" 2>/dev/null || true)
    echo "NET_DNS: SYS=${_dns_sys:-000} | YANDEX=${_ru_code} | DOH=${_dns_doh:-000}"

    _dc=$("$_cb" --doh-url https://dns.google/dns-query --resolve dns.google:443:8.8.8.8 -sS -o /dev/null -w "%{http_code}/%{time_total}s" --connect-timeout 3 --max-time 5 "https://discord.com/api/v10/gateway" 2>/dev/null || true); [ -n "$_dc" ] || _dc="000/0s"
    _yt=$("$_cb" --doh-url https://dns.google/dns-query --resolve dns.google:443:8.8.8.8 -sS -o /dev/null -w "%{http_code}/%{time_total}s" --connect-timeout 3 --max-time 5 "https://www.youtube.com/generate_204" 2>/dev/null || true); [ -n "$_yt" ] || _yt="000/0s"
    _tg=$("$_cb" --doh-url https://dns.google/dns-query --resolve dns.google:443:8.8.8.8 -sS -o /dev/null -w "%{http_code}/%{time_total}s" --connect-timeout 3 --max-time 5 "https://api.telegram.org" 2>/dev/null || true); [ -n "$_tg" ] || _tg="000/0s"
    echo "NET_SVC: DC=${_dc} | YT=${_yt} | TG=${_tg}"

    _mh_now="-"
    if mh_running; then
        _mh_now=$("$_cb" -sS --max-time 2 "http://127.0.0.1:9090/proxies/%F0%9F%8C%8D%20%D0%9C%D0%B8%D1%80" 2>/dev/null | grep -oE '"now":"[^"]*"' | head -n 1 | sed 's/"now":"//; s/"$//')
        [ -n "$_mh_now" ] || _mh_now="Active"
    else
        _mh_now="Off"
    fi
    _z2_st="Off"; z2_running && _z2_st="On"
    echo "NET_ENG: MH=${_mh_now} | Z2=${_z2_st} (${ACTIVE_PRESET:-?}) | QUIC=${Z2_QUIC_BLOCK:-0} | VOICE=${Z2_VOICE_UDP:-0}"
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
    reload-sub)
        mh_reload_sub
        ;;
    open-ui)
        mh_open_ui
        ;;
    diag)
        DIAG_OUT="/sdcard/Download/netbypass_diag.txt"
        MOD_VER=$(get_mod_ver)
        _diag_dump() {
            echo "=== NetBypass KSU $MOD_VER Diagnostics ($(date)) ==="
            echo "Device: $(getprop ro.product.manufacturer) $(getprop ro.product.model) | Android $(getprop ro.build.version.release) | $(uname -r) ($(uname -m))"
            echo "Status: $(print_status)"
            echo "DNS_PORT: $DNS_PORT | Sub saved: $([ -s "$SUB_FILE" ] && echo YES || echo NO)"
            _dcg=0; _dcr=0; _dar=0; _ddr=0
            [ -s "${CUSTOM_GROUPS_FILE:-$RUN_DIR/custom_groups.conf}" ] && _dcg=$(grep -c '|' "${CUSTOM_GROUPS_FILE:-$RUN_DIR/custom_groups.conf}" 2>/dev/null || echo 0)
            [ -s "${CUSTOM_RULES_FILE:-$RUN_DIR/custom_rules.conf}" ] && _dcr=$(grep -c '|' "${CUSTOM_RULES_FILE:-$RUN_DIR/custom_rules.conf}" 2>/dev/null || echo 0)
            [ -s "${APP_RULES_FILE:-$RUN_DIR/app_rules.conf}" ] && _dar=$(grep -c '|' "${APP_RULES_FILE:-$RUN_DIR/app_rules.conf}" 2>/dev/null || echo 0)
            [ -s "${DOMAIN_RULES_FILE:-$RUN_DIR/domain_rules.conf}" ] && _ddr=$(grep -c '|' "${DOMAIN_RULES_FILE:-$RUN_DIR/domain_rules.conf}" 2>/dev/null || echo 0)
            _dfpm=$(awk '/^find-process-mode:/{print $2; exit}' "$RUNTIME_CFG" 2>/dev/null || echo "?")
            echo "Custom: groups=$_dcg rules=$_dcr apps=$_dar domains=$_ddr | find-process=$_dfpm"
            _mp=$(cat "$MH_PID" 2>/dev/null || pidof mihomo || true)
            _zp=$(cat "$Z2_PID" 2>/dev/null || pidof nfqws2 || true)
            [ -n "$_mp" ] && echo "Mihomo RSS: $(proc_rss_kb "$_mp") kB"
            [ -n "$_zp" ] && echo "nfqws2 RSS: $(proc_rss_kb "$_zp") kB"
            net_probe_block
            echo "--- ip rule (5000) ---"
            ip rule show 2>/dev/null | grep -E "^(5000|5050|5100|899[012]|9003|9010|20900):" || true
            ip -6 rule show 2>/dev/null | grep -E "^(5000|5050|5100|899[012]|9003|9010|20900):" || true
            echo "--- Tether (MH_TETHER & clients) ---"
            /system/bin/sh "$MODDIR/action.sh" tether-info 2>/dev/null || true
            iptables -w 2 -L MH_TETHER -n -v 2>/dev/null | awk 'NR<=2 || $1!="0"' || true
            echo "--- mangle ZAPRET2_POST ---"
            iptables -w 2 -t mangle -L ZAPRET2_POST -v -n 2>/dev/null || true
            echo "--- nat MH_TETHER_DNS ---"
            iptables -w 2 -t nat -L MH_TETHER_DNS -n -v 2>/dev/null | awk 'NR<=2 || $1!="0"' || true
            echo "--- mihomo.log (last 15) ---"
            tail -n 15 "$MH_LOG" 2>/dev/null | sed -E 's|(https?://[^/[:space:]]+/)[^[:space:]]+|\1[REDACTED]|g' || true
            echo "--- zapret2.log (last 15) ---"
            tail -n 15 "$Z2_LOG" 2>/dev/null || true
            echo "--- watchdog.log (last 10) ---"
            tail -n 10 "$RUN_DIR/watchdog.log" 2>/dev/null || true
        }
        if ! _diag_dump > "$DIAG_OUT" 2>&1; then
            DIAG_OUT="$RUN_DIR/diag.txt"
            _diag_dump > "$DIAG_OUT" 2>&1 || true
            chmod 0600 "$DIAG_OUT" 2>/dev/null || true
        fi
        echo "[OK] Отчёт сохранён: $DIAG_OUT"
        cat "$DIAG_OUT"
        ;;
    logs-tail)
        echo "=== mihomo.log ==="
        tail -n 25 "$MH_LOG" 2>/dev/null | sed -E 's|(https?://[^/[:space:]]+/)[^[:space:]]+|\1[REDACTED]|g' || true
        echo "=== zapret2.log ==="
        tail -n 25 "$Z2_LOG" 2>/dev/null || true
        echo "=== watchdog.log ==="
        tail -n 25 "$RUN_DIR/watchdog.log" 2>/dev/null || true
        echo "=== service.log ==="
        tail -n 15 "$RUN_DIR/service.log" 2>/dev/null || true
        echo "=== update.log ==="
        tail -n 20 "$RUN_DIR/update.log" 2>/dev/null | sed -E 's|(https?://[^/[:space:]]+/)[^[:space:]]+|\1[REDACTED]|g' || true
        echo "=== test.log ==="
        tail -n 20 "$RUN_DIR/test.log" 2>/dev/null || true
        ;;
    logs-clear)
        for _lf in "$MH_LOG" "$RUN_DIR/mihomo_check.log" "$Z2_LOG" "$RUN_DIR/watchdog.log" "$RUN_DIR/service.log" "$RUN_DIR/update.log" "$RUN_DIR/test.log" "$RUN_DIR/dryrun.log"; do
            if [ -f "$_lf" ]; then
                : > "$_lf"
                chmod 0600 "$_lf" 2>/dev/null || true
            fi
        done
        echo "[OK] Логи очищены"
        ;;
    tether-info)
        _ti_found=0
        for _tp in /sys/class/net/*; do
            [ -e "$_tp" ] || continue
            _tif="${_tp##*/}"
            case "$_tif" in
                ap*|swlan*|softap*|rndis*|ncm*|usb*|eth*|bt-pan|wlan[1-9]*) ;;
                *) continue ;;
            esac
            _taddr=$(ip -4 -o addr show dev "$_tif" 2>/dev/null | awk '{print $4; exit}')
            [ -n "$_taddr" ] || continue
            _ti_found=1
            echo "IFACE=${_tif}|${_taddr}"
            ip -4 neigh show dev "$_tif" 2>/dev/null | awk -v i="$_tif" '
                $1 ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ && $NF != "FAILED" && $NF != "INCOMPLETE" {
                    mac = "-"; st = $NF
                    for (k = 1; k <= NF; k++) if ($k == "lladdr" && (k+1) <= NF) mac = $(k+1)
                    print "CLIENT=" i "|" $1 "|" mac "|" st
                }
            '
        done
        if [ "$_ti_found" = "1" ]; then
            echo "ACTIVE=1"
            iptables -w 5 -L MH_TETHER -n -v -x 2>/dev/null | awk '
                $7 == "MetaTun" { tx += $2 }
                $6 == "MetaTun" { rx += $2 }
                END { printf "TRAFFIC=%d|%d\n", tx + 0, rx + 0 }
            '
            _cb=$(find_curl || true)
            if [ -n "$_cb" ] && [ -x "$_cb" ]; then
                _mh_port=$(sed -n 's/^external-controller:[^:]*:\([0-9][0-9]*\).*/\1/p' "$RUN_DIR/config.yaml" 2>/dev/null | head -n 1)
                [ -n "$_mh_port" ] || _mh_port=9090
                _mh_sec=$(sed -n 's/^secret:[[:space:]]*//p' "$RUN_DIR/config.yaml" 2>/dev/null | head -n 1 | tr -d "\"'\r")
                if [ -n "$_mh_sec" ]; then
                    _mh_raw=$("$_cb" -sS --max-time 2 -H "Authorization: Bearer $_mh_sec" "http://127.0.0.1:${_mh_port}/connections" 2>/dev/null || true)
                else
                    _mh_raw=$("$_cb" -sS --max-time 2 "http://127.0.0.1:${_mh_port}/connections" 2>/dev/null || true)
                fi
                case "$_mh_raw" in
                    *"connections"*)
                        echo "MH_API=1"
                        printf '%s' "$_mh_raw" | grep -oE '"sourceIP":"[0-9.]+"' | awk -F'"' '{c[$4]++} END {for (ip in c) print "MH_CONN=" ip "|" c[ip]}'
                        ;;
                esac
            fi
        else
            echo "ACTIVE=0"
        fi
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
        if command -v iptables >/dev/null 2>&1; then
            iptables -w 2 -t mangle -N NB_NFQ_CHK 2>/dev/null || true
            if iptables -w 2 -t mangle -A NB_NFQ_CHK -p tcp --dport 1 -j NFQUEUE --queue-num "${QNUM:-200}" --queue-bypass >/dev/null 2>&1; then
                _nfq=1
            fi
            iptables -w 2 -t mangle -F NB_NFQ_CHK 2>/dev/null || true
            iptables -w 2 -t mangle -X NB_NFQ_CHK 2>/dev/null || true
        fi
        echo "NFQUEUE_OK=$_nfq"
        _mp=$(cat "$MH_PID" 2>/dev/null || pidof mihomo || true)
        _zp=$(cat "$Z2_PID" 2>/dev/null || pidof nfqws2 || true)
        echo "MH_RSS_KB=$(proc_rss_kb "$_mp")"
        echo "Z2_RSS_KB=$(proc_rss_kb "$_zp")"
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
                        printf '%s' "$_v" | base64 -d | tr -d '\r' > "$NODES_FILE" 2>/dev/null || true
                        chmod 0600 "$NODES_FILE" 2>/dev/null || true
                        [ -s "$NODES_FILE" ] || rm -f "$NODES_FILE"
                    else
                        rm -f "$NODES_FILE"
                    fi
                    ;;
                CUSTOM_GROUPS_B64)
                    _cg_dst="${CUSTOM_GROUPS_FILE:-$RUN_DIR/custom_groups.conf}"
                    if [ -n "$_v" ]; then
                        printf '%s' "$_v" | base64 -d | tr -d '\r' > "$_cg_dst" 2>/dev/null || true
                        chmod 0600 "$_cg_dst" 2>/dev/null || true
                        [ -s "$_cg_dst" ] || rm -f "$_cg_dst"
                    else
                        rm -f "$_cg_dst"
                    fi
                    ;;
                CUSTOM_RULES_B64)
                    _cr_dst="${CUSTOM_RULES_FILE:-$RUN_DIR/custom_rules.conf}"
                    if [ -n "$_v" ]; then
                        printf '%s' "$_v" | base64 -d | tr -d '\r' > "$_cr_dst" 2>/dev/null || true
                        chmod 0600 "$_cr_dst" 2>/dev/null || true
                        [ -s "$_cr_dst" ] || rm -f "$_cr_dst"
                    else
                        rm -f "$_cr_dst"
                    fi
                    ;;
                APP_RULES_B64)
                    _ar_dst="${APP_RULES_FILE:-$RUN_DIR/app_rules.conf}"
                    if [ -n "$_v" ]; then
                        printf '%s' "$_v" | base64 -d | tr -d '\r' > "$_ar_dst" 2>/dev/null || true
                        chmod 0600 "$_ar_dst" 2>/dev/null || true
                        [ -s "$_ar_dst" ] || rm -f "$_ar_dst"
                    else
                        rm -f "$_ar_dst"
                    fi
                    ;;
                DOMAIN_RULES_B64)
                    _dr_dst="${DOMAIN_RULES_FILE:-$RUN_DIR/domain_rules.conf}"
                    if [ -n "$_v" ]; then
                        printf '%s' "$_v" | base64 -d | tr -d '\r' > "$_dr_dst" 2>/dev/null || true
                        chmod 0600 "$_dr_dst" 2>/dev/null || true
                        [ -s "$_dr_dst" ] || rm -f "$_dr_dst"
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
        : > "$TEST_LOG"
        if command -v setsid >/dev/null 2>&1; then
            setsid /system/bin/sh "$MODDIR/scripts/test_strategies.sh" "$@" >"$TEST_LOG" 2>&1 </dev/null &
        else
            nohup /system/bin/sh "$MODDIR/scripts/test_strategies.sh" "$@" >"$TEST_LOG" 2>&1 </dev/null &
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
