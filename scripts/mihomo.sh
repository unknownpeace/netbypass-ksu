#!/system/bin/sh
# NetBypass KSU — Mihomo engine management

mh_running() {
    alive_pid "$MH_PID" mihomo && return 0
    pidof mihomo >/dev/null 2>&1
}

build_tun_filter_yaml() {
    _af_mode="${APP_FILTER_MODE:-off}"
    _af_raw=$(printf '%s' "${APP_FILTER_LIST:-}" | tr ',' ' ')
    _lp_raw=""
    if [ "${LOCAL_PROXY_ENABLED:-0}" = "1" ]; then
        _lp_raw=$(printf '%s' "${LOCAL_PROXY_PKG:-}" | tr ',' ' ')
        if [ -z "$(printf '%s' "$_lp_raw" | tr -d '[:space:]')" ] && command -v pm >/dev/null 2>&1; then
            pm path net.qwdtt.client >/dev/null 2>&1 && _lp_raw="net.qwdtt.client"
        fi
    fi
    _cp_raw="com.google.android.captiveportallogin com.android.captiveportallogin"

    case "$_af_mode" in
        exclude|include) ;;
        *) _af_mode="off" ;;
    esac
    if [ "$_af_mode" = "include" ] && [ -z "$(printf '%s' "$_af_raw" | tr -d '[:space:]')" ]; then
        _af_mode="off"
    fi

    if [ "$_af_mode" = "off" ]; then
        printf '%s %s' "$_lp_raw" "$_cp_raw" | awk '{
            n = split($0, a, " ")
            out = ""
            for (i = 1; i <= n; i++) {
                if (a[i] != "" && !seen[a[i]]++) {
                    out = out "    - " a[i] "\n"
                }
            }
            if (out != "") printf "  exclude-package:\n%s", out
        }'
        return 0
    fi

    _has_scoped=0
    case " $_af_raw " in
        *:*) _has_scoped=1 ;;
    esac

    if [ "$_has_scoped" = "0" ]; then
        awk -v mode="$_af_mode" -v af="$_af_raw" -v lp="$_lp_raw" 'BEGIN {
            n_lp = split(lp, la, " ")
            for (i = 1; i <= n_lp; i++) {
                if (la[i] != "") lp_set[la[i]] = 1
            }
            out = ""
            n_af = split(af, aa, " ")
            for (i = 1; i <= n_af; i++) {
                p = aa[i]
                if (p == "") continue
                if (mode == "include" && (p in lp_set)) continue
                if (!seen[p]++) out = out "    - " p "\n"
            }
            if (mode == "exclude") {
                for (i = 1; i <= n_lp; i++) {
                    p = la[i]
                    if (p != "" && !seen[p]++) out = out "    - " p "\n"
                }
                n_cp = split("com.google.android.captiveportallogin com.android.captiveportallogin", ca, " ")
                for (i = 1; i <= n_cp; i++) {
                    if (!seen[ca[i]]++) out = out "    - " ca[i] "\n"
                }
                if (out != "") printf "  exclude-package:\n%s", out
            } else {
                if (out != "") printf "  include-package:\n%s", out
            }
        }'
        return 0
    fi

    # Profile-scoped entries (e.g. 10:com.whatsapp) -> resolve to exact Android UIDs
    _users=$(pm list users 2>/dev/null | sed -n 's/.*UserInfo{\([0-9][0-9]*\):.*/\1/p')
    [ -n "$_users" ] || _users="0"
    _uid_map=$(
        for _u in $_users; do
            pm list packages -U --user "$_u" 2>/dev/null | awk -v u="$_u" '/^package:/{
                p=$1; sub(/^package:/,"",p)
                id=$2; sub(/^uid:/,"",id)
                if (p != "" && id ~ /^[0-9]+$/) print u "|" p "|" id
            }'
        done
    )
    printf '%s
' "$_uid_map" | awk -F'|' -v mode="$_af_mode" -v af="$_af_raw" -v lp="$_lp_raw" '
    NF == 3 {
        u = $1; p = $2; id = $3
        by_up[u ":" p] = id
        by_p[p] = (by_p[p] == "" ? id : by_p[p] " " id)
    }
    END {
        n_lp = split(lp, la, " ")
        for (i = 1; i <= n_lp; i++) {
            p = la[i]
            if (p != "" && (p in by_p)) {
                m = split(by_p[p], uids, " ")
                for (j = 1; j <= m; j++) lp_uid[uids[j]] = 1
            }
        }
        out = ""
        n_af = split(af, aa, " ")
        for (i = 1; i <= n_af; i++) {
            tok = aa[i]
            if (tok == "") continue
            if (index(tok, ":") > 0) {
                id = (tok in by_up ? by_up[tok] : "")
                if (id != "" && !(mode == "include" && (id in lp_uid)) && !seen[id]++) {
                    out = out "    - " id "\n"
                }
            } else if (tok in by_p) {
                m = split(by_p[tok], uids, " ")
                for (j = 1; j <= m; j++) {
                    id = uids[j]
                    if (id != "" && !(mode == "include" && (id in lp_uid)) && !seen[id]++) {
                        out = out "    - " id "\n"
                    }
                }
            }
        }
        if (mode == "exclude") {
            for (id in lp_uid) {
                if (!seen[id]++) out = out "    - " id "\n"
            }
            if (out != "") printf "  exclude-uid:\n%s", out
        } else {
            if (out != "") printf "  include-uid:\n%s", out
        }
    }'
}

render_mh_cfg() {
    [ -f "$TPL" ] || { echo "[ERR] Missing $TPL"; return 1; }
    SUB_URL=""
    [ -f "$SUB_FILE" ] && SUB_URL=$(tr -d '\r\n' < "$SUB_FILE" 2>/dev/null | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    case "$SUB_URL" in
        *[\"\'\\[:space:]]*)
            echo "[ERR] Invalid characters in subscription URL"
            return 1
            ;;
    esac
    HAS_NODES=0
    if [ -s "$NODES_FILE" ] && grep -qE '^[a-zA-Z0-9+.-]+://' "$NODES_FILE" 2>/dev/null; then
        grep -E '^[a-zA-Z0-9+.-]+://' "$NODES_FILE" | tr -d '\r' > "$NODES_CFG"
        chmod 0600 "$NODES_CFG" 2>/dev/null || true
        [ -s "$NODES_CFG" ] && HAS_NODES=1
    else
        rm -f "$NODES_CFG"
    fi
    ESC_URL=$(printf '%s' "$SUB_URL" | sed 's/[&|\\]/\\&/g')
    SUB_HOST=""
    [ -n "$SUB_URL" ] && SUB_HOST=$(printf '%s' "$SUB_URL" | sed -nE 's|^https?://([^/:]*).*|\1|p')
    case "$SUB_HOST" in
        *[!A-Za-z0-9.-]*) SUB_HOST="" ;;
    esac

    _lp_en="${LOCAL_PROXY_ENABLED:-0}"
    _lp_addr="${LOCAL_PROXY_ADDR:-127.0.0.1:1080}"
    _lp_host="${_lp_addr%:*}"
    _lp_port="${_lp_addr##*:}"
    case "$_lp_port" in
        ''|*[!0-9]*) _lp_en=0 ;;
    esac
    [ -n "$_lp_host" ] || _lp_en=0
    _lp_pkgs=$(printf '%s' "${LOCAL_PROXY_PKG:-}" | tr ',' ' ')
    _lp_user="${LOCAL_PROXY_USER:-}"
    _lp_pass="${LOCAL_PROXY_PASS:-}"
    _sub_ua_raw="${SUB_UA:-default}"
    case "$_sub_ua_raw" in
        ""|default) _sub_ua_hdr="" ;;
        v2rayng)    _sub_ua_hdr="v2rayNG/1.10.2" ;;
        happ)       _sub_ua_hdr="Happ/2.3.0" ;;
        clashmeta)  _sub_ua_hdr="ClashMetaForAndroid/2.11.5" ;;
        flclash)    _sub_ua_hdr="FlClash/v0.9.5" ;;
        *)          _sub_ua_hdr=$(printf '%s' "$_sub_ua_raw" | tr -d '\r\n"' | head -c 128) ;;
    esac

    _tun_filter_yaml=$(build_tun_filter_yaml)
    _dns_port="${DNS_PORT:-10553}"
    sed -e "s|__SUB_URL__|$ESC_URL|g" -e "s|__DNS_PORT__|$_dns_port|g" "$TPL" | SUB_UA_HDR="$_sub_ua_hdr" LP_USER="$_lp_user" LP_PASS="$_lp_pass" TUN_FILTER_YAML="$_tun_filter_yaml" awk -v has_sub="$([ -n "$SUB_URL" ] && echo 1 || echo 0)" -v has_nodes="$HAS_NODES" -v lp_en="$_lp_en" -v lp_host="$_lp_host" -v lp_port="$_lp_port" -v lp_pkgs="$_lp_pkgs" '
    BEGIN { in_prov = 0; in_main = 0; skip_grp = 0 }
    has_sub == 0 && has_nodes == 0 && $0 == "proxy-providers:" {
        in_prov = 1; next
    }
    in_prov == 1 {
        if ($0 ~ /^[^ ]/) { in_prov = 0 } else { next }
    }
    has_sub == 0 && has_nodes == 1 && $0 == "  main-sub:" {
        in_main = 1
        print "  custom-nodes:"
        print "    type: file"
        print "    path: ./custom_nodes.txt"
        print "    override:"
        print "      udp: true"
        print "      override-expr:"
        print "        - \047(select(.\"reality-opts\" != null) | .\"client-fingerprint\") = \"chrome\"\047"
        print "        - \047(select(.\"reality-opts\" != null) | .\"reality-opts\".\"support-x25519mlkem768\") = true\047"
        if (lp_en == 1) {
            print "      dialer-proxy: \"🔗 Мост\""
        }
        next
    }
    in_main == 1 {
        if ($0 ~ /^[^ ]/) { in_main = 0 } else { next }
    }
    has_sub == 1 && has_nodes == 1 && $0 == "proxies:" {
        print "  custom-nodes:"
        print "    type: file"
        print "    path: ./custom_nodes.txt"
        print "    override:"
        print "      udp: true"
        print "      override-expr:"
        print "        - \047(select(.\"reality-opts\" != null) | .\"client-fingerprint\") = \"chrome\"\047"
        print "        - \047(select(.\"reality-opts\" != null) | .\"reality-opts\".\"support-x25519mlkem768\") = true\047"
        if (lp_en == 1) {
            print "      dialer-proxy: \"🔗 Мост\""
        }
        print ""
    }
    has_sub == 1 && lp_en == 1 && $0 == "      udp: true" {
        print $0
        print "      dialer-proxy: \"🔗 Мост\""
        next
    }
    $0 == "    - tcp://any:53" {
        print $0
        tf = ENVIRON["TUN_FILTER_YAML"]
        if (tf != "") printf "%s\n", tf
        next
    }
    lp_en == 1 && $0 == "  proxy-server-nameserver:" {
        in_psn = 1
        print $0
        print "    - https://1.1.1.1/dns-query#🔗 Мост"
        print "    - https://8.8.8.8/dns-query#🔗 Мост"
        next
    }
    in_psn == 1 {
        if ($0 ~ /^    - /) { next }
        in_psn = 0
    }
    lp_en == 1 && index($0, "#disable-qtype-65=true") > 0 {
        gsub(/#disable-qtype-65=true/, "#🔗 Мост\&disable-qtype-65=true")
        print
        next
    }
    has_sub == 1 && $0 == "    interval: 21600" {
        print $0
        if (lp_en == 1) {
            print "    proxy: \"🔗 Мост\""
            print "    exclude-type: \"hysteria|hysteria2|tuic|wireguard|shadowquic\""
        }
        if (ENVIRON["SUB_UA_HDR"] != "") {
            print "    header:"
            print "      User-Agent:"
            print "        - \"" ENVIRON["SUB_UA_HDR"] "\""
        }
        next
    }
    lp_en == 1 && $0 == "proxies:" {
        print $0
        print "  - name: \"🔗 Local-Proxy\""
        print "    type: socks5"
        print "    server: " lp_host
        print "    port: " lp_port
        if (ENVIRON["LP_USER"] != "") {
            u = ENVIRON["LP_USER"]; gsub(/\\/, "\\\\", u); gsub(/"/, "\\\"", u)
            print "    username: \"" u "\""
        }
        if (ENVIRON["LP_PASS"] != "") {
            pw = ENVIRON["LP_PASS"]; gsub(/\\/, "\\\\", pw); gsub(/"/, "\\\"", pw)
            print "    password: \"" pw "\""
        }
        print "    udp: true"
        next
    }
    lp_en == 1 && $0 == "proxy-groups:" {
        print $0
        print "  - name: \"🔗 Мост\""
        print "    type: select"
        print "    proxies:"
        print "      - \"🔗 Local-Proxy\""
        print "      - DIRECT"
        print ""
        next
    }
    has_sub == 0 && has_nodes == 0 && $0 ~ /^  - name: "(⚡ Auto-Best|🤖 Auto-AI|🧲 Auto-Torrent|🎮 Auto-Game)"$/ {
        skip_grp = 1; next
    }
    skip_grp == 1 {
        if ($0 ~ /^  - name:/ || $0 ~ /^[^ ]/) { skip_grp = 0 } else { next }
    }
    has_sub == 0 && has_nodes == 0 && $0 ~ /^      - "(⚡ Auto-Best|🤖 Auto-AI|🧲 Auto-Torrent|🎮 Auto-Game)"$/ {
        next
    }
    has_sub == 0 && has_nodes == 0 && ($0 == "    use:" || $0 == "      - main-sub") {
        next
    }
    $0 == "      - main-sub" {
        if (has_sub == 1) print "      - main-sub"
        if (has_nodes == 1) print "      - custom-nodes"
        next
    }
    { print }
    ' > "$RUNTIME_CFG" || return 1

    if [ -n "$SUB_HOST" ]; then
        case "$SUB_HOST" in
            *[!0-9.]*) _sub_rule="  - DOMAIN,$SUB_HOST,DIRECT" ;;
            *)         _sub_rule="  - IP-CIDR,$SUB_HOST/32,DIRECT,no-resolve" ;;
        esac
        if ! _SUB_RULE="$_sub_rule" awk '{print} $0 == "  - RULE-SET,geosite-private,DIRECT" {print ENVIRON["_SUB_RULE"]}' "$RUNTIME_CFG" > "$RUNTIME_CFG.tmp.$$"; then
            rm -f "$RUNTIME_CFG.tmp.$$"
            return 1
        fi
        mv -f "$RUNTIME_CFG.tmp.$$" "$RUNTIME_CFG"
    fi
    chmod 0600 "$RUNTIME_CFG" 2>/dev/null || true
}

wait_mh_up() {
    _mp="$1"
    _w=0
    while [ "$_w" -lt 60 ]; do
        kill -0 "$_mp" 2>/dev/null || return 1
        if [ -d /sys/class/net/MetaTun ] && ip rule show 2>/dev/null | grep -q '^9010:'; then
            return 0
        fi
        sleep 0.2 2>/dev/null || { sleep 1; _w=$((_w + 4)); }
        _w=$((_w + 1))
    done
    kill -0 "$_mp" 2>/dev/null
}

start_mh_core() {
    [ -x "$MH_BIN" ] || { echo "[ERR] mihomo binary missing"; return 1; }
    if [ "${LOCAL_PROXY_ENABLED:-0}" = "1" ]; then
        _lp_chk_h="${LOCAL_PROXY_ADDR%:*}"
        _lp_chk_p="${LOCAL_PROXY_ADDR##*:}"
        if [ "$_lp_chk_h" = "127.0.0.1" ] || [ "$_lp_chk_h" = "localhost" ]; then
            _bb_chk=$(find_busybox || true)
            if [ -n "$_bb_chk" ] && ! "$_bb_chk" nc -z -w 1 127.0.0.1 "$_lp_chk_p" >/dev/null 2>&1; then
                echo "[WARN] Локальный мост (${LOCAL_PROXY_ADDR}) не отвечает — проверьте, запущено ли прокси-приложение"
            fi
        fi
    fi
    rotate_log "$MH_LOG" 262144
    render_mh_cfg || return 1
    echo "Checking Mihomo config..."
    if ! "$MH_BIN" -t -d "$CFG_DIR" -f "$RUNTIME_CFG" >"$MH_LOG" 2>&1; then
        echo "[ERR] Mihomo config check failed:"
        cat "$MH_LOG"
        return 1
    fi
    VER=$("$MH_BIN" -v 2>/dev/null | head -n 1 | grep -oE 'v[0-9]+\.[0-9]+\.[0-9]+' | head -n 1)
    echo "Starting Mihomo ${VER:-v1.19.34} + Zapret2..."
    : > "$MH_LOG"
    chmod 0600 "$MH_LOG" 2>/dev/null || true
    _def_mem="96MiB"
    _def_gogc="65"
    if [ -r /proc/meminfo ]; then
        _mt_kb=$(awk '/^MemTotal:/{print $2; exit}' /proc/meminfo 2>/dev/null || echo 0)
        if [ "${_mt_kb:-0}" -ge 7500000 ]; then
            _def_mem="144MiB"
            _def_gogc="100"
        elif [ "${_mt_kb:-0}" -ge 3800000 ]; then
            _def_mem="112MiB"
        fi
    fi
    GOGC="${MH_GOGC:-$_def_gogc}" GOMEMLIMIT="${MH_MEMLIMIT:-$_def_mem}" nohup "$MH_BIN" -d "$CFG_DIR" -f "$RUNTIME_CFG" >>"$MH_LOG" 2>&1 </dev/null &
    _pid=$!
    echo "$_pid" > "$MH_PID"
    escape_cgroup "$_pid"
    if wait_mh_up "$_pid"; then
        return 0
    fi
    echo "[ERR] Mihomo exited early:"
    tail -n 20 "$MH_LOG"
    rm -f "$MH_PID"
    return 1
}

stop_mh() {
    kill_proc "$MH_PID" mihomo
}

mh_reload_sub() {
    if ! mh_running; then
        echo "[ERR] Mihomo не запущен"
        return 1
    fi
    _cb=$(find_curl || true)
    if [ -n "$_cb" ]; then
        "$_cb" -fsS -X PUT "http://127.0.0.1:9090/providers/proxies/main-sub" >/dev/null 2>&1 && { echo "[OK] Узлы подписки обновлены"; return 0; }
    fi
    _bb=$(find_busybox || true)
    if [ -n "$_bb" ]; then
        _resp=$( (printf 'PUT /providers/proxies/main-sub HTTP/1.1\r\nHost: 127.0.0.1:9090\r\nContent-Length: 0\r\nConnection: close\r\n\r\n'; sleep 2) | "$_bb" nc 127.0.0.1 9090 2>/dev/null )
        if printf '%s' "$_resp" | grep -qE 'HTTP/1\.[01] 20[04]'; then
            echo "[OK] Узлы подписки обновлены"
            return 0
        fi
    fi
    echo "[ERR] Не удалось обновить узлы (API 127.0.0.1:9090 недоступен)"
    return 1
}

mh_open_ui() {
    if ! mh_running; then
        echo "[ERR] Сначала запустите NetBypass"
        return 1
    fi
    if am start --user 0 -a android.intent.action.VIEW -d "http://localhost:9090/ui/" >/dev/null 2>&1 \
        || cmd activity start-activity --user 0 -a android.intent.action.VIEW -d "http://localhost:9090/ui/" >/dev/null 2>&1 \
        || am start -a android.intent.action.VIEW -d "http://localhost:9090/ui/" >/dev/null 2>&1; then
        echo "[OK] Открываю панель Zashboard: http://localhost:9090/ui/"
        return 0
    fi
    echo "[ERR] Не удалось открыть браузер. Откройте вручную: http://localhost:9090/ui/"
    return 1
}
