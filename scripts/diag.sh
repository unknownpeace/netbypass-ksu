#!/system/bin/sh
# Diagnostics, ISP whitelist probe, logs & tether status helpers (sourced by action.sh)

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
    _p_bin="$_cb"

    probe_cleanup() {
        if [ "$_p_mode" = "ISP_RAW" ]; then
            iptables -w 5 -t mangle -D ZAPRET2_POST -m owner --uid-owner "$_p_uid" -j RETURN 2>/dev/null || true
            ip rule del pref "$_p_pref" uidrange "${_p_uid}-${_p_uid}" goto 9010 2>/dev/null || true
            rm -f "$_p_curl"
        fi
    }
    _old_int=$(trap -p INT 2>/dev/null || true)
    _old_term=$(trap -p TERM 2>/dev/null || true)
    trap 'probe_cleanup; type release_lock >/dev/null 2>&1 && release_lock; exit 130' INT TERM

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
    if [ "$_ru_ok" -eq 0 ]; then
        _vk_code=$(_p_run --resolve vk.com:443:87.240.137.164 -sS -o /dev/null -w "%{http_code}" --connect-timeout 2 --max-time 3 "https://vk.com/" 2>/dev/null || true)
        [ -n "$_vk_code" ] || _vk_code="000"
        case "$_vk_code" in 200|204|301|302) _ru_ok=1; _ru_code="$_vk_code" ;; esac
    fi

    # L3 raw IP test (bypasses DNS and SNI to distinguish L3 Drop/Whitelist vs L7 RST)
    _l3_err_f="/data/local/tmp/.nb_probe_l3.$$"
    _l3_code=$(_p_run -sS -o /dev/null -w "%{http_code}" --connect-timeout 3 --max-time 4 "https://1.1.1.1/cdn-cgi/trace" 2>"$_l3_err_f" || true)
    _l3_err=$(tr '\r\n' ' ' < "$_l3_err_f" 2>/dev/null || true)
    rm -f "$_l3_err_f"
    [ -n "$_l3_code" ] || _l3_code="000"
    _l3_rst=0
    case "$_l3_err" in *"Reset by peer"*|*"reset by peer"*|*"SSL"*|*"TLS"*|*"alert"*) _l3_rst=1 ;; esac

    # 40 KB stream test (catches TSPU 16 KB freeze)
    _cf_err_f="/data/local/tmp/.nb_probe_cf.$$"
    _cf_res=$(_p_run --doh-url https://dns.google/dns-query --resolve dns.google:443:8.8.8.8 -sS -o /dev/null -w "%{http_code} %{size_download} %{time_total}" --connect-timeout 3 --max-time 5 "https://speed.cloudflare.com/__down?bytes=40960" 2>"$_cf_err_f" || true)
    _cf_err=$(tr '\r\n' ' ' < "$_cf_err_f" 2>/dev/null || true)
    rm -f "$_cf_err_f"
    _cf_code=$(printf '%s' "$_cf_res" | awk '{print ($1!="" ? $1 : "000")}')
    _cf_sz=$(printf '%s' "$_cf_res" | awk '{print ($2!="" ? $2 : "0")}')
    _cf_t=$(printf '%s' "$_cf_res" | awk '{print ($3!="" ? $3 : "0")}')
    _cf_rst=0
    case "$_cf_err" in *"Reset by peer"*|*"reset by peer"*|*"SSL"*|*"TLS"*|*"alert"*) _cf_rst=1 ;; esac

    probe_cleanup
    eval "${_old_int:-trap - INT}"
    eval "${_old_term:-trap - TERM}"

    if [ "$_ru_ok" -eq 0 ] && [ "$_cf_code" = "000" ] && [ "$_l3_code" = "000" ]; then
        echo "NET_PROBE: OFFLINE | MODE=$_p_mode | RU=$_ru_code | L3=$_l3_code | CF=$_cf_code (${_cf_sz} B) | Нет доступа к сети"
    elif [ "$_cf_code" = "200" ] && [ "${_cf_sz:-0}" -ge 32768 ] 2>/dev/null; then
        echo "NET_PROBE: OK | MODE=$_p_mode | RU=$_ru_code | L3=$_l3_code | CF=$_cf_code (${_cf_sz} B, ${_cf_t}s) | Прямой доступ >32 КБ без обрыва"
    elif [ "${_cf_sz:-0}" -gt 0 ] 2>/dev/null && [ "${_cf_sz:-0}" -lt 32768 ] 2>/dev/null; then
        echo "NET_PROBE: TSPU_16KB | MODE=$_p_mode | RU=$_ru_code | L3=$_l3_code | CF=$_cf_code (${_cf_sz} B, ${_cf_t}s) | ТСПУ рвёт поток на ${_cf_sz} Б"
    elif [ "$_ru_ok" -eq 1 ] && [ "$_l3_code" = "000" ] && [ "$_l3_rst" -eq 0 ]; then
        echo "NET_PROBE: WHITELIST | MODE=$_p_mode | RU=$_ru_code | L3=$_l3_code | CF=$_cf_code (${_cf_sz} B) | Белые списки (L3 Drop) — нужен Мост или Wi-Fi"
    elif [ "$_l3_rst" -eq 1 ] || [ "$_cf_rst" -eq 1 ]; then
        echo "NET_PROBE: TSPU_RST | MODE=$_p_mode | RU=$_ru_code | L3=$_l3_code | CF=$_cf_code (${_cf_sz} B) | ТСПУ сбрасывает TLS/RST — нужен Zapret2"
    elif [ "$_ru_ok" -eq 1 ]; then
        echo "NET_PROBE: WHITELIST | MODE=$_p_mode | RU=$_ru_code | L3=$_l3_code | CF=$_cf_code (${_cf_sz} B) | Работает только белый список РФ — нужен Мост или Wi-Fi"
    else
        echo "NET_PROBE: PARTIAL | MODE=$_p_mode | RU=$_ru_code | L3=$_l3_code | CF=$_cf_code (${_cf_sz} B, ${_cf_t}s) | Нестандартный ответ сети"
    fi

    _dns_sys=$("$_cb" -sS -o /dev/null -w "%{http_code}" --connect-timeout 2 --max-time 3 "https://ya.ru/" 2>/dev/null || true)
    _dns_doh=$("$_cb" --doh-url https://dns.google/dns-query --resolve dns.google:443:8.8.8.8 -sS -o /dev/null -w "%{http_code}" --connect-timeout 2 --max-time 3 "https://one.one.one.one/cdn-cgi/trace" 2>/dev/null || true)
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
    case "${_ru_code:-000}" in
        2*|3*)
            case "${_dc:-000}/${_yt:-000}/${_tg:-000}" in
                000/*000/*000*)
                    if wifi_active; then
                        echo "NET_HINT: Базовый интернет по Wi-Fi работает (RU=${_ru_code}), но DC/YT/TG = 000 — проверьте прокси-ноды/подписку или переключитесь на другую сеть/включите Zapret2."
                    else
                        echo "NET_HINT: Базовый интернет работает (RU=${_ru_code}), но DC/YT/TG = 000 — вероятно, зависла сотовая сессия (попробуйте авиарежим на 5 сек) или оператор режет прокси-ноды напрямую (включите Мост)."
                    fi
                    ;;
            esac
            ;;
    esac
}


run_diag() {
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
}

run_logs_tail() {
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
}

run_logs_clear() {
        for _lf in "$MH_LOG" "$RUN_DIR/mihomo_check.log" "$Z2_LOG" "$RUN_DIR/watchdog.log" "$RUN_DIR/service.log" "$RUN_DIR/update.log" "$RUN_DIR/test.log" "$RUN_DIR/dryrun.log"; do
            if [ -f "$_lf" ]; then
                : > "$_lf"
                chmod 0600 "$_lf" 2>/dev/null || true
            fi
        done
        echo "[OK] Логи очищены"
}

run_tether_info() {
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
}
