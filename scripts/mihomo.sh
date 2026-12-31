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
    _proxy_doh="${PROXY_DOH:-}"
    _direct_doh="${DIRECT_DOH:-}"
    sed -e "s|__SUB_URL__|$ESC_URL|g" -e "s|__DNS_PORT__|$_dns_port|g" "$TPL" | SUB_UA_HDR="$_sub_ua_hdr" LP_USER="$_lp_user" LP_PASS="$_lp_pass" TUN_FILTER_YAML="$_tun_filter_yaml" PROXY_DOH="$_proxy_doh" DIRECT_DOH="$_direct_doh" awk -v has_sub="$([ -n "$SUB_URL" ] && echo 1 || echo 0)" -v has_nodes="$HAS_NODES" -v lp_en="$_lp_en" -v lp_host="$_lp_host" -v lp_port="$_lp_port" -v lp_pkgs="$_lp_pkgs" -v z2_en="${Z2_ENABLED:-1}" '
    BEGIN { in_prov = 0; in_main = 0; skip_grp = 0; in_dns_d = 0; in_dns_p = 0 }
    ENVIRON["DIRECT_DOH"] != "" && $0 == "  direct-nameserver:" {
        in_dns_d = 1
        print $0
        n = split(ENVIRON["DIRECT_DOH"], arr, ",")
        for (i = 1; i <= n; i++) {
            v = arr[i]; gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
            if (v == "") continue
            if (index(v, "#") == 0) v = v "#DIRECT"
            print "    - " v
        }
        next
    }
    in_dns_d == 1 {
        if ($0 ~ /^    - /) { next }
        in_dns_d = 0
    }
    ENVIRON["PROXY_DOH"] != "" && $0 == "  nameserver:" {
        in_dns_p = 1
        print $0
        n = split(ENVIRON["PROXY_DOH"], arr, ",")
        for (i = 1; i <= n; i++) {
            v = arr[i]; gsub(/^[[:space:]]+|[[:space:]]+$/, "", v)
            if (v == "") continue
            if (lp_en == 1) {
                if (index(v, "#") == 0) v = v "#🔗 Мост&disable-qtype-65=true"
            } else {
                if (index(v, "#") == 0) v = v "#disable-qtype-65=true"
            }
            print "    - " v
        }
        next
    }
    in_dns_p == 1 {
        if ($0 ~ /^    - /) { next }
        in_dns_p = 0
    }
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
        p = index($0, "#disable-qtype-65=true")
        print substr($0, 1, p - 1) "#🔗 Мост&disable-qtype-65=true" substr($0, p + 22)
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
    z2_en != "1" && $0 == "      - \"⚡ Zapret2\"" { next }
    has_sub == 0 && has_nodes == 0 && $0 == "  - name: \"⚡ Auto-Best\"" {
        skip_grp = 1; next
    }
    skip_grp == 1 {
        if ($0 ~ /^  - name:/ || $0 ~ /^[^ ]/) { skip_grp = 0 } else { next }
    }
    has_sub == 0 && has_nodes == 0 && $0 == "      - \"⚡ Auto-Best\"" {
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

    _cr_file="${CUSTOM_RULES_FILE:-$RUN_DIR/custom_rules.conf}"
    if [ -s "$_cr_file" ]; then
        _prov_snip=""
        _rule_snip=""
        while IFS='|' read -r _ct _ctag _ctgt; do
            _ct=$(printf '%s' "$_ct" | tr -d '[:space:]')
            _ctag=$(printf '%s' "$_ctag" | tr -d '[:space:]')
            _ctgt=$(printf '%s' "$_ctgt" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
            case "$_ct" in geosite|geoip) ;; *) continue ;; esac
            case "$_ctag" in ''|*[!a-zA-Z0-9._!-]*) continue ;; esac
            [ -n "$_ctgt" ] || continue
            _pname="custom-${_ct}-${_ctag}"
            if [ "$_ct" = "geoip" ]; then
                _pbeh="ipcidr"
                _pextra=",no-resolve"
            else
                _pbeh="domain"
                _pextra=""
            fi
            _prov_snip="${_prov_snip}  ${_pname}:
    type: http
    behavior: ${_pbeh}
    format: mrs
    url: https://raw.githubusercontent.com/MetaCubeX/meta-rules-dat/meta/geo/${_ct}/${_ctag}.mrs
    interval: 259200
    proxy: \"🌍 Мир\"
"
            _rule_snip="${_rule_snip}  - RULE-SET,${_pname},${_ctgt}${_pextra}
"
        done < "$_cr_file"
        if [ -n "$_prov_snip" ]; then
            if ! _PROV_SNIP="$_prov_snip" _RULE_SNIP="$_rule_snip" awk '
                { print }
                $0 == "rule-providers:" { printf "%s", ENVIRON["_PROV_SNIP"] }
                $0 == "  - RULE-SET,hagezi-pro,🛡 Фильтр" { printf "%s", ENVIRON["_RULE_SNIP"] }
            ' "$RUNTIME_CFG" > "$RUNTIME_CFG.tmp.$$"; then
                rm -f "$RUNTIME_CFG.tmp.$$"
                return 1
            fi
            mv -f "$RUNTIME_CFG.tmp.$$" "$RUNTIME_CFG"
        fi
    fi

    _cg_file="${CUSTOM_GROUPS_FILE:-$RUN_DIR/custom_groups.conf}"
    if [ -s "$_cg_file" ]; then
        _grp_snip=""
        _use_snip=""
        [ -n "$SUB_URL" ] && _use_snip="${_use_snip}      - main-sub
"
        [ "$HAS_NODES" = "1" ] && _use_snip="${_use_snip}      - custom-nodes
"
        while IFS='|' read -r _gn _gt _gf; do
            _gn=$(printf '%s' "$_gn" | tr -d '\r\n"' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
            _gn_esc=$(printf '%s' "$_gn" | sed 's/\\/\\\\/g')
            _gt=$(printf '%s' "$_gt" | tr -d '[:space:]')
            _gf=$(printf '%s' "$_gf" | tr -d '\r\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
            [ -n "$_gn" ] || continue
            case "$_gt" in select|url-test|fallback) ;; *) continue ;; esac
            _gf_esc=$(printf '%s' "$_gf" | sed 's/\\/\\\\/g; s/"/\\"/g')
            if [ "$_gt" = "select" ]; then
                _grp_snip="${_grp_snip}  - name: \"${_gn_esc}\"
    type: select
    proxies:
"
                if [ -n "$_use_snip" ]; then
                    _grp_snip="${_grp_snip}      - \"⚡ Auto-Best\"
"
                fi
                _grp_snip="${_grp_snip}      - \"🌍 Мир\"
"
                if [ "${Z2_ENABLED:-1}" = "1" ]; then
                    _grp_snip="${_grp_snip}      - \"⚡ Zapret2\"
"
                fi
                _grp_snip="${_grp_snip}      - DIRECT
      - REJECT
"
                if [ -n "$_use_snip" ]; then
                    _grp_snip="${_grp_snip}    use:
${_use_snip}"
                    [ -n "$_gf_esc" ] && _grp_snip="${_grp_snip}    filter: \"${_gf_esc}\"
"
                fi
            else
                [ -n "$_use_snip" ] || continue
                _grp_snip="${_grp_snip}  - name: \"${_gn_esc}\"
    type: ${_gt}
    use:
${_use_snip}    url: https://www.gstatic.com/generate_204
    interval: 1800
    tolerance: 50
    timeout: 3000
    lazy: true
"
                [ -n "$_gf_esc" ] && _grp_snip="${_grp_snip}    filter: \"${_gf_esc}\"
"
            fi
            _grp_snip="${_grp_snip}
"
        done < "$_cg_file"
        if [ -n "$_grp_snip" ]; then
            if ! _GRP_SNIP="$_grp_snip" awk '
                $0 == "rule-providers:" { printf "%s", ENVIRON["_GRP_SNIP"] }
                { print }
            ' "$RUNTIME_CFG" > "$RUNTIME_CFG.tmp.$$"; then
                rm -f "$RUNTIME_CFG.tmp.$$"
                return 1
            fi
            mv -f "$RUNTIME_CFG.tmp.$$" "$RUNTIME_CFG"
        fi
    fi

    _ar_file="${APP_RULES_FILE:-$RUN_DIR/app_rules.conf}"
    if [ -s "$_ar_file" ]; then
        _ar_snip=""
        while IFS='|' read -r _apkg _atgt; do
            _apkg=$(printf '%s' "$_apkg" | tr -d '[:space:]')
            _atgt=$(printf '%s' "$_atgt" | tr -d '\r\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
            case "$_apkg" in ''|*[!a-zA-Z0-9._-]*) continue ;; esac
            [ -n "$_atgt" ] || continue
            _ar_snip="${_ar_snip}  - PROCESS-NAME,${_apkg},${_atgt}
"
        done < "$_ar_file"
        if [ -n "$_ar_snip" ]; then
            if ! _AR_SNIP="$_ar_snip" awk '
                $0 == "find-process-mode: off" { print "find-process-mode: strict"; next }
                { print }
                $0 == "  - RULE-SET,hagezi-pro,🛡 Фильтр" { printf "%s", ENVIRON["_AR_SNIP"] }
            ' "$RUNTIME_CFG" > "$RUNTIME_CFG.tmp.$$"; then
                rm -f "$RUNTIME_CFG.tmp.$$"
                return 1
            fi
            mv -f "$RUNTIME_CFG.tmp.$$" "$RUNTIME_CFG"
        fi
    fi

    _dr_file="${DOMAIN_RULES_FILE:-$RUN_DIR/domain_rules.conf}"
    if [ -s "$_dr_file" ]; then
        _dr_snip=""
        while IFS='|' read -r _dt _dv _dtgt; do
            _dt=$(printf '%s' "$_dt" | tr -d '[:space:]')
            _dv=$(printf '%s' "$_dv" | tr -d '[:space:]')
            _dtgt=$(printf '%s' "$_dtgt" | tr -d '\r\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
            [ -n "$_dv" ] && [ -n "$_dtgt" ] || continue
            case "$_dt" in
                DOMAIN-SUFFIX) _dr_snip="${_dr_snip}  - DOMAIN-SUFFIX,${_dv},${_dtgt}
" ;;
                IP-CIDR) _dr_snip="${_dr_snip}  - IP-CIDR,${_dv},${_dtgt},no-resolve
" ;;
            esac
        done < "$_dr_file"
        if [ -n "$_dr_snip" ]; then
            if ! _DR_SNIP="$_dr_snip" awk '
                { if ($0 == "  - RULE-SET,hagezi-pro,🛡 Фильтр") printf "%s", ENVIRON["_DR_SNIP"]; print }
            ' "$RUNTIME_CFG" > "$RUNTIME_CFG.tmp.$$"; then
                rm -f "$RUNTIME_CFG.tmp.$$"
                return 1
            fi
            mv -f "$RUNTIME_CFG.tmp.$$" "$RUNTIME_CFG"
        fi
    fi

    # Apply selected AdBlock list (keeps hagezi-pro anchor intact during rule injection above)
    _ab_id="${ADBLOCK_LIST:-hagezi-pro}"
    case "$_ab_id" in
        off)
            if awk '
                $0 == "  - RULE-SET,hagezi-pro,🛡 Фильтр" { next }
                /^  hagezi-pro:[[:space:]]*$/ { in_ab=1; next }
                in_ab && /^    / { next }
                in_ab { in_ab=0 }
                { print }
            ' "$RUNTIME_CFG" > "$RUNTIME_CFG.tmp.$$"; then
                mv -f "$RUNTIME_CFG.tmp.$$" "$RUNTIME_CFG"
            else
                rm -f "$RUNTIME_CFG.tmp.$$"
            fi
            ;;
        hagezi-proplus|hagezi-ultimate|adblock-full|adblock-lite)
            _ab_url=""
            case "$_ab_id" in
                hagezi-proplus)  _ab_url="https://cdn.jsdelivr.net/gh/MiHomoer/MiHomo-Hagezi@release/HageziProPlus.mrs" ;;
                hagezi-ultimate) _ab_url="https://raw.githubusercontent.com/MiHomoer/MiHomo-Hagezi/release/HageziUltimate.mrs" ;;
                adblock-full)    _ab_url="https://cdn.jsdelivr.net/gh/217heidai/adblockfilters@main/rules/adblockmihomo.mrs" ;;
                adblock-lite)    _ab_url="https://cdn.jsdelivr.net/gh/217heidai/adblockfilters@main/rules/adblockmihomolite.mrs" ;;
            esac
            if [ -n "$_ab_url" ]; then
                _AB_URL="$_ab_url" _AB_PATH="./rules/adblock_${_ab_id}.mrs" awk '
                    /^  hagezi-pro:[[:space:]]*$/ { in_ab=1; print; next }
                    in_ab && /^  [a-zA-Z0-9_-]+:/ { in_ab=0 }
                    in_ab && /^    url:/ { print "    url: " ENVIRON["_AB_URL"]; print "    path: " ENVIRON["_AB_PATH"]; next }
                    in_ab && /^    path:/ { next }
                    { print }
                ' "$RUNTIME_CFG" > "$RUNTIME_CFG.tmp.$$" && mv -f "$RUNTIME_CFG.tmp.$$" "$RUNTIME_CFG" || rm -f "$RUNTIME_CFG.tmp.$$"
            fi
            ;;
        oisd-big|adguard-dns|1hosts-lite)
            _ab_file="$CFG_DIR/rules/adblock_${_ab_id}.mrs"
            if [ -s "$_ab_file" ]; then
                _AB_PATH="./rules/adblock_${_ab_id}.mrs" awk '
                    /^  hagezi-pro:[[:space:]]*$/ {
                        in_ab=1
                        print "  hagezi-pro:"
                        print "    type: file"
                        print "    behavior: domain"
                        print "    format: mrs"
                        print "    path: " ENVIRON["_AB_PATH"]
                        next
                    }
                    in_ab && /^    / { next }
                    in_ab { in_ab=0 }
                    { print }
                ' "$RUNTIME_CFG" > "$RUNTIME_CFG.tmp.$$" && mv -f "$RUNTIME_CFG.tmp.$$" "$RUNTIME_CFG" || rm -f "$RUNTIME_CFG.tmp.$$"
            fi
            ;;
    esac

    chmod 0600 "$RUNTIME_CFG" 2>/dev/null || true
}

adblock_convert_build() {
    _ab_id="$1"
    _ab_src_url=""
    case "$_ab_id" in
        oisd-big)    _ab_src_url="https://big.oisd.nl/" ;;
        adguard-dns) _ab_src_url="https://adguardteam.github.io/AdGuardSDNSFilter/Filters/filter.txt" ;;
        1hosts-lite) _ab_src_url="https://raw.githubusercontent.com/badmojr/1Hosts/master/Lite/adblock.txt" ;;
        *) echo "[ERR] Unknown convertible list: $_ab_id"; return 1 ;;
    esac
    _ab_dir="$CFG_DIR/rules"
    mkdir -p "$_ab_dir" || return 1
    _ab_raw="$RUN_DIR/adblock_raw_${_ab_id}.txt"
    _ab_norm="$RUN_DIR/adblock_norm_${_ab_id}.txt"
    _ab_tmp_mrs="$_ab_dir/adblock_${_ab_id}.mrs.tmp"
    _ab_final_mrs="$_ab_dir/adblock_${_ab_id}.mrs"
    _ab_curl="$MODDIR/bin/curl"
    [ -x "$_ab_curl" ] || _ab_curl=$(command -v curl 2>/dev/null || true)
    [ -n "$_ab_curl" ] || { echo "[ERR] curl not found"; return 1; }
    echo "Downloading $_ab_id..."
    if ! "$_ab_curl" -fSL --connect-timeout 15 --max-time 90 -o "$_ab_raw" "$_ab_src_url" || [ ! -s "$_ab_raw" ]; then
        rm -f "$_ab_raw"
        echo "[ERR] Download failed for $_ab_id"
        return 1
    fi
    # Normalize ABP / hosts entries into clean Mihomo domain-text lines (+domain)
    awk '
        {
            sub(/\r$/, "")
            if ($0 ~ /^[[:space:]]*$/ || $0 ~ /^!/ || $0 ~ /^#/ || $0 ~ /^@@/ || $0 ~ /^\[/) next
            if ($0 ~ /^\|\|/) {
                s = substr($0, 3)
                sub(/\^.*$/, "", s)
                sub(/\/.*$/, "", s)
                if (s ~ /^[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$/) print "+." tolower(s)
            } else if ($0 ~ /^(0\.0\.0\.0|127\.0\.0\.1)[[:space:]]+/) {
                s = $2
                if (s ~ /^[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$/ && s != "localhost") print "+." tolower(s)
            }
        }
    ' "$_ab_raw" | sort -u > "$_ab_norm"
    rm -f "$_ab_raw"
    _ab_cnt=$(wc -l < "$_ab_norm" 2>/dev/null | tr -d ' ')
    if [ "${_ab_cnt:-0}" -lt 100 ]; then
        rm -f "$_ab_norm"
        echo "[ERR] Too few valid domains parsed for $_ab_id (${_ab_cnt:-0})"
        return 1
    fi
    echo "Converting $_ab_cnt domains to .mrs..."
    if ! "$MH_BIN" convert-ruleset domain text "$_ab_norm" "$_ab_tmp_mrs" >/dev/null 2>&1 || [ ! -s "$_ab_tmp_mrs" ]; then
        rm -f "$_ab_norm" "$_ab_tmp_mrs"
        echo "[ERR] mihomo convert-ruleset failed for $_ab_id"
        return 1
    fi
    rm -f "$_ab_norm"
    mv -f "$_ab_tmp_mrs" "$_ab_final_mrs"
    chmod 0644 "$_ab_final_mrs" 2>/dev/null || true
    echo "[OK] Built $_ab_final_mrs ($_ab_cnt domains)"
    return 0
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

mh_hot_reload() {
    _hr_skip_render=0
    [ "${1:-}" = "--skip-render" ] && _hr_skip_render=1
    if ! mh_running; then
        start_engine
        return $?
    fi
    if [ "$_hr_skip_render" = "0" ]; then
        render_mh_cfg >/dev/null 2>&1 || { start_engine; return $?; }
    fi
    _hr_cb=$(find_curl || true)
    if [ -n "$_hr_cb" ]; then
        _hr_tmp="$CFG_DIR/.runtime_reload.yaml"
        if cp "$RUNTIME_CFG" "$_hr_tmp" 2>/dev/null; then
            chmod 0600 "$_hr_tmp" 2>/dev/null || true
            _hr_code=$("$_hr_cb" -sS -o /dev/null -w '%{http_code}' -m 15 \
                -X PUT -H "Content-Type: application/json" \
                -d "{\"path\":\"$_hr_tmp\"}" \
                "http://127.0.0.1:9090/configs?force=true" 2>/dev/null || true)
            rm -f "$_hr_tmp"
            if [ "$_hr_code" = "204" ] || [ "$_hr_code" = "200" ]; then
                echo "[OK] Применено мгновенно (hot-reload)"
                return 0
            fi
        else
            rm -f "$_hr_tmp"
        fi
    fi
    echo "[WARN] Hot-reload недоступен (HTTP ${_hr_code:-err}), выполняю перезапуск..."
    start_engine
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
        echo "[OK] Открываю веб-интерфейс Mihomo: http://localhost:9090/ui/"
        return 0
    fi
    echo "[ERR] Не удалось открыть браузер. Откройте вручную: http://localhost:9090/ui/"
    return 1
}

geo_tags_sync() {
    _cb=$(find_curl || true)
    [ -n "$_cb" ] || { echo "[ERR] curl недоступен"; return 1; }
    _cache="${GEO_TAGS_CACHE:-$RUN_DIR/geo_tags.cache}"
    _tmp="$_cache.tmp.$$"
    : > "$_tmp"
    _geo_json=$("$_cb" -fsSL -m 15 -H "Accept: application/vnd.github+json" \
        "https://api.github.com/repos/MetaCubeX/meta-rules-dat/contents/geo?ref=meta" 2>/dev/null) || {
        rm -f "$_tmp"
        echo "[ERR] Не удалось получить дерево geo (проверьте сеть/туннель)"
        return 1
    }
    for _gt in geosite geoip; do
        _sha=$(printf '%s\n' "$_geo_json" | awk -v name="$_gt" '
            /"name"/ { found = ($0 ~ "\"" name "\"") }
            found && /"sha"/ { split($0, a, "\""); print a[4]; exit }
        ')
        [ -n "$_sha" ] || continue
        if ! "$_cb" -fsSL -m 20 -H "Accept: application/vnd.github+json" \
            "https://api.github.com/repos/MetaCubeX/meta-rules-dat/git/trees/${_sha}" \
            | awk -v t="$_gt" -F'"' '/"path"[[:space:]]*:[[:space:]]*"[^"]+\.mrs"/ {
                p=$4; sub(/\.mrs$/, "", p); print t ":" p
              }' >> "$_tmp"; then
            rm -f "$_tmp"
            echo "[ERR] Не удалось загрузить каталог ${_gt} (проверьте сеть/туннель)"
            return 1
        fi
    done
    if [ ! -s "$_tmp" ]; then
        rm -f "$_tmp"
        echo "[ERR] Получен пустой каталог тегов"
        return 1
    fi
    sort -u "$_tmp" > "$_cache"
    rm -f "$_tmp"
    chmod 0644 "$_cache" 2>/dev/null || true
    _cnt=$(wc -l < "$_cache" 2>/dev/null | tr -d ' ')
    echo "[OK] Каталог тегов обновлён: ${_cnt:-0} шт."
}

geo_tags_search() {
    _q=$(printf '%s' "${1:-}" | tr -d '\r\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    _cache="${GEO_TAGS_CACHE:-$RUN_DIR/geo_tags.cache}"
    if [ ! -s "$_cache" ]; then
        echo "[EMPTY] Каталог не загружен — нажмите «Обновить каталог»"
        return 0
    fi
    if [ -z "$_q" ]; then
        head -n 40 "$_cache"
    else
        grep -iF "$_q" "$_cache" | head -n 40 || true
    fi
}

custom_rules_list() {
    _cr="${CUSTOM_RULES_FILE:-$RUN_DIR/custom_rules.conf}"
    [ -f "$_cr" ] && cat "$_cr" || true
}

custom_rules_add() {
    _ac_type=$(printf '%s' "${1:-}" | tr -d '[:space:]')
    _ac_tag=$(printf '%s' "${2:-}" | tr -d '[:space:]')
    _ac_tgt=$(printf '%s' "${3:-}" | tr -d '\r\n|' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    case "$_ac_type" in
        geosite|geoip) ;;
        *) echo "[ERR] Тип должен быть geosite или geoip"; return 1 ;;
    esac
    case "$_ac_tag" in
        ''|*[!a-zA-Z0-9._!-]*) echo "[ERR] Некорректное имя тега: $_ac_tag"; return 1 ;;
    esac
    [ -n "$_ac_tgt" ] || { echo "[ERR] Не указана целевая группа"; return 1; }
    _ac_cr="${CUSTOM_RULES_FILE:-$RUN_DIR/custom_rules.conf}"
    _ac_bak="$_ac_cr.bak.$$"
    [ -f "$_ac_cr" ] && cp "$_ac_cr" "$_ac_bak" || : > "$_ac_bak"
    touch "$_ac_cr"
    awk -F'|' -v t="$_ac_type" -v g="$_ac_tag" '!($1==t && $2==g)' "$_ac_cr" > "$_ac_cr.tmp.$$" || true
    printf '%s|%s|%s\n' "$_ac_type" "$_ac_tag" "$_ac_tgt" >> "$_ac_cr.tmp.$$"
    mv -f "$_ac_cr.tmp.$$" "$_ac_cr"
    chmod 0600 "$_ac_cr" 2>/dev/null || true
    _chk_log="$RUN_DIR/mihomo_check.log"
    if ! render_mh_cfg || ! "$MH_BIN" -t -d "$CFG_DIR" -f "$RUNTIME_CFG" >"$_chk_log" 2>&1; then
        mv -f "$_ac_bak" "$_ac_cr"
        render_mh_cfg >/dev/null 2>&1 || true
        echo "[ERR] Ошибка валидации Mihomo при добавлении ${_ac_type}:${_ac_tag}"
        tail -n 5 "$_chk_log" 2>/dev/null || true
        return 1
    fi
    rm -f "$_ac_bak"
    echo "[OK] Правило добавлено: ${_ac_type}:${_ac_tag} → ${_ac_tgt}"
}

custom_rules_del() {
    _dc_type=$(printf '%s' "${1:-}" | tr -d '[:space:]')
    _dc_tag=$(printf '%s' "${2:-}" | tr -d '[:space:]')
    _dc_cr="${CUSTOM_RULES_FILE:-$RUN_DIR/custom_rules.conf}"
    [ -f "$_dc_cr" ] || { echo "[OK] Правил нет"; return 0; }
    _dc_before=$(wc -l < "$_dc_cr" 2>/dev/null | tr -d '[:space:]')
    if _DC_T="$_dc_type" _DC_G="$_dc_tag" awk -F'|' '!($1==ENVIRON["_DC_T"] && $2==ENVIRON["_DC_G"])' "$_dc_cr" > "$_dc_cr.tmp.$$"; then
        _dc_after=$(wc -l < "$_dc_cr.tmp.$$" 2>/dev/null | tr -d '[:space:]')
        if [ "$_dc_before" = "$_dc_after" ]; then
            rm -f "$_dc_cr.tmp.$$"
            echo "[OK] Правило не найдено: ${_dc_type}:${_dc_tag}"
            return 0
        fi
        mv -f "$_dc_cr.tmp.$$" "$_dc_cr"
    else
        rm -f "$_dc_cr.tmp.$$"
        return 1
    fi
    chmod 0600 "$_dc_cr" 2>/dev/null || true
    render_mh_cfg >/dev/null 2>&1 || true
    echo "[OK] Правило удалено: ${_dc_type}:${_dc_tag}"
}

custom_groups_list() {
    _cg="${CUSTOM_GROUPS_FILE:-$RUN_DIR/custom_groups.conf}"
    [ -f "$_cg" ] && cat "$_cg" || true
}

custom_groups_add() {
    _ag_name=$(printf '%s' "${1:-}" | tr -d '\r\n|"\\,' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    _ag_type=$(printf '%s' "${2:-select}" | tr -d '[:space:]')
    _ag_flt=$(printf '%s' "${3:-}" | tr -d '\r\n' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    [ -n "$_ag_name" ] || { echo "[ERR] Укажите название группы"; return 1; }
    if [ "$(printf '%s' "$_ag_name" | wc -m 2>/dev/null | tr -d '[:space:]')" -gt 48 ] 2>/dev/null; then
        echo "[ERR] Название группы слишком длинное (макс. 48 символов)"; return 1
    fi
    if [ "$(printf '%s' "$_ag_flt" | wc -m 2>/dev/null | tr -d '[:space:]')" -gt 160 ] 2>/dev/null; then
        echo "[ERR] Фильтр группы слишком длинный (макс. 160 символов)"; return 1
    fi
    case "$_ag_name" in
        "GLOBAL"|"Compatible"|"🌍 Мир"|"🛡 Фильтр"|"⚡ Auto-Best"|"⚡ Zapret2"|"🔗 Мост"|"DIRECT"|"REJECT"|"PASS"|"REJECT-DROP")
            echo "[ERR] Это имя зарезервировано системой"; return 1 ;;
    esac
    case "$_ag_type" in
        select|url-test|fallback) ;;
        *) echo "[ERR] Тип должен быть select, url-test или fallback"; return 1 ;;
    esac
    if [ "$_ag_type" = "url-test" ] || [ "$_ag_type" = "fallback" ]; then
        _ag_sub=""
        [ -s "$SUB_FILE" ] && _ag_sub=$(tr -d '\r\n' < "$SUB_FILE" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
        _ag_has_n=0
        [ -s "${NODES_FILE:-$RUN_DIR/nodes.txt}" ] && _ag_has_n=1
        if [ -z "$_ag_sub" ] && [ "$_ag_has_n" != "1" ]; then
            echo "[ERR] Для ${_ag_type} нужна подписка или свои узлы"
            return 1
        fi
    fi
    _ag_cg="${CUSTOM_GROUPS_FILE:-$RUN_DIR/custom_groups.conf}"
    _ag_bak="$_ag_cg.bak.$$"
    [ -f "$_ag_cg" ] && cp "$_ag_cg" "$_ag_bak" || : > "$_ag_bak"
    touch "$_ag_cg"
    awk -F'|' -v n="$_ag_name" '$1 != n' "$_ag_cg" > "$_ag_cg.tmp.$$" || true
    printf '%s|%s|%s\n' "$_ag_name" "$_ag_type" "$_ag_flt" >> "$_ag_cg.tmp.$$"
    mv -f "$_ag_cg.tmp.$$" "$_ag_cg"
    chmod 0600 "$_ag_cg" 2>/dev/null || true
    _chk_log="$RUN_DIR/mihomo_check.log"
    if ! render_mh_cfg || ! "$MH_BIN" -t -d "$CFG_DIR" -f "$RUNTIME_CFG" >"$_chk_log" 2>&1; then
        mv -f "$_ag_bak" "$_ag_cg"
        render_mh_cfg >/dev/null 2>&1 || true
        echo "[ERR] Ошибка валидации Mihomo при создании группы ${_ag_name}"
        tail -n 5 "$_chk_log" 2>/dev/null || true
        return 1
    fi
    rm -f "$_ag_bak"
    echo "[OK] Группа сохранена: ${_ag_name} (${_ag_type})"
}

custom_groups_del() {
    _dg_name=$(printf '%s' "${1:-}" | tr -d '\r\n|"' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    _dg_mode="${2:-}"
    [ -n "$_dg_name" ] || { echo "[ERR] Укажите название группы"; return 1; }
    _dg_cr="${CUSTOM_RULES_FILE:-$RUN_DIR/custom_rules.conf}"
    _dg_ar="${APP_RULES_FILE:-$RUN_DIR/app_rules.conf}"
    _dg_dr="${DOMAIN_RULES_FILE:-$RUN_DIR/domain_rules.conf}"
    _dg_has_cr=0
    _dg_has_ar=0
    _dg_has_dr=0
    [ -s "$_dg_cr" ] && awk -F'|' -v n="$_dg_name" '$3 == n { found=1; exit } END { exit !found }' "$_dg_cr" && _dg_has_cr=1
    [ -s "$_dg_ar" ] && awk -F'|' -v n="$_dg_name" '$2 == n { found=1; exit } END { exit !found }' "$_dg_ar" && _dg_has_ar=1
    [ -s "$_dg_dr" ] && awk -F'|' -v n="$_dg_name" '$3 == n { found=1; exit } END { exit !found }' "$_dg_dr" && _dg_has_dr=1
    if [ "$_dg_mode" != "--cascade" ]; then
        if [ "$_dg_has_cr" = "1" ] || [ "$_dg_has_dr" = "1" ]; then
            echo "[ERR] Группа «${_dg_name}» используется в своих правилах — сначала удалите или переназначьте их"
            return 1
        fi
        if [ "$_dg_has_ar" = "1" ]; then
            echo "[ERR] Группа «${_dg_name}» используется в правилах приложений — сначала удалите их"
            return 1
        fi
    else
        if [ "$_dg_has_cr" = "1" ]; then
            awk -F'|' -v n="$_dg_name" '$3 != n' "$_dg_cr" > "$_dg_cr.tmp.$$" || true
            mv -f "$_dg_cr.tmp.$$" "$_dg_cr"
            chmod 0600 "$_dg_cr" 2>/dev/null || true
        fi
        if [ "$_dg_has_ar" = "1" ]; then
            awk -F'|' -v n="$_dg_name" '$2 != n' "$_dg_ar" > "$_dg_ar.tmp.$$" || true
            mv -f "$_dg_ar.tmp.$$" "$_dg_ar"
            chmod 0600 "$_dg_ar" 2>/dev/null || true
        fi
        if [ "$_dg_has_dr" = "1" ]; then
            awk -F'|' -v n="$_dg_name" '$3 != n' "$_dg_dr" > "$_dg_dr.tmp.$$" || true
            mv -f "$_dg_dr.tmp.$$" "$_dg_dr"
            chmod 0600 "$_dg_dr" 2>/dev/null || true
        fi
    fi
    _dg_cg="${CUSTOM_GROUPS_FILE:-$RUN_DIR/custom_groups.conf}"
    if [ -f "$_dg_cg" ]; then
        awk -F'|' -v n="$_dg_name" '$1 != n' "$_dg_cg" > "$_dg_cg.tmp.$$" || true
        mv -f "$_dg_cg.tmp.$$" "$_dg_cg"
        chmod 0600 "$_dg_cg" 2>/dev/null || true
        rm -f "$_dg_cg.tmp.$$" 2>/dev/null || true
    fi
    render_mh_cfg >/dev/null 2>&1 || true
    if [ "$_dg_mode" = "--cascade" ]; then
        echo "[OK] Группа «${_dg_name}» и все её правила удалены"
    else
        echo "[OK] Группа удалена: ${_dg_name}"
    fi
}

custom_rules_add_batch() {
    _rb_list=$(printf '%s' "${1:-}" | tr ',\r\n' '   ')
    _rb_tgt=$(printf '%s' "${2:-}" | tr -d '\r\n|' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    [ -n "$_rb_tgt" ] || { echo "[ERR] Не указана целевая группа"; return 1; }
    _rb_cr="${CUSTOM_RULES_FILE:-$RUN_DIR/custom_rules.conf}"
    _rb_bak="$_rb_cr.bak.$$"
    [ -f "$_rb_cr" ] && cp "$_rb_cr" "$_rb_bak" || : > "$_rb_bak"
    touch "$_rb_cr"
    cp "$_rb_cr" "$_rb_cr.work.$$"
    _rb_cnt=0
    set -f
    for _rb_item in $_rb_list; do
        case "$_rb_item" in *:*) ;; *) continue ;; esac
        _rb_t="${_rb_item%%:*}"
        _rb_tag="${_rb_item#*:}"
        case "$_rb_t" in geosite|geoip) ;; *) continue ;; esac
        case "$_rb_tag" in ''|*[!a-zA-Z0-9._!-]*) continue ;; esac
        awk -F'|' -v t="$_rb_t" -v g="$_rb_tag" '!($1==t && $2==g)' "$_rb_cr.work.$$" > "$_rb_cr.tmp.$$" || true
        printf '%s|%s|%s\n' "$_rb_t" "$_rb_tag" "$_rb_tgt" >> "$_rb_cr.tmp.$$"
        mv -f "$_rb_cr.tmp.$$" "$_rb_cr.work.$$"
        _rb_cnt=$((_rb_cnt + 1))
    done
    set +f
    if [ "$_rb_cnt" -eq 0 ]; then
        rm -f "$_rb_bak" "$_rb_cr.work.$$"
        echo "[ERR] Нет валидных тегов для добавления"
        return 1
    fi
    mv -f "$_rb_cr.work.$$" "$_rb_cr"
    chmod 0600 "$_rb_cr" 2>/dev/null || true
    _chk_log="$RUN_DIR/mihomo_check.log"
    if ! render_mh_cfg || ! "$MH_BIN" -t -d "$CFG_DIR" -f "$RUNTIME_CFG" >"$_chk_log" 2>&1; then
        mv -f "$_rb_bak" "$_rb_cr"
        render_mh_cfg >/dev/null 2>&1 || true
        echo "[ERR] Ошибка валидации Mihomo при добавлении тегов в ${_rb_tgt}"
        tail -n 5 "$_chk_log" 2>/dev/null || true
        return 1
    fi
    rm -f "$_rb_bak"
    echo "[OK] Добавлено тегов: ${_rb_cnt} → ${_rb_tgt}"
}

app_rules_add_batch() {
    _ab_list=$(printf '%s' "${1:-}" | tr ',\r\n' '   ')
    _ab_tgt=$(printf '%s' "${2:-}" | tr -d '\r\n|' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    [ -n "$_ab_tgt" ] || { echo "[ERR] Не указана целевая группа"; return 1; }
    _ab_f="${APP_RULES_FILE:-$RUN_DIR/app_rules.conf}"
    _ab_bak="$_ab_f.bak.$$"
    [ -f "$_ab_f" ] && cp "$_ab_f" "$_ab_bak" || : > "$_ab_bak"
    touch "$_ab_f"
    cp "$_ab_f" "$_ab_f.work.$$"
    _ab_cnt=0
    for _ab_pkg in $_ab_list; do
        case "$_ab_pkg" in ''|*[!a-zA-Z0-9._-]*) continue ;; esac
        awk -F'|' -v p="$_ab_pkg" '$1 != p' "$_ab_f.work.$$" > "$_ab_f.tmp.$$" || true
        printf '%s|%s\n' "$_ab_pkg" "$_ab_tgt" >> "$_ab_f.tmp.$$"
        mv -f "$_ab_f.tmp.$$" "$_ab_f.work.$$"
        _ab_cnt=$((_ab_cnt + 1))
    done
    if [ "$_ab_cnt" -eq 0 ]; then
        rm -f "$_ab_bak" "$_ab_f.work.$$"
        echo "[ERR] Нет валидных пакетов для добавления"
        return 1
    fi
    mv -f "$_ab_f.work.$$" "$_ab_f"
    chmod 0600 "$_ab_f" 2>/dev/null || true
    _chk_log="$RUN_DIR/mihomo_check.log"
    if ! render_mh_cfg || ! "$MH_BIN" -t -d "$CFG_DIR" -f "$RUNTIME_CFG" >"$_chk_log" 2>&1; then
        mv -f "$_ab_bak" "$_ab_f"
        render_mh_cfg >/dev/null 2>&1 || true
        echo "[ERR] Ошибка валидации Mihomo при назначении приложений в ${_ab_tgt}"
        tail -n 5 "$_chk_log" 2>/dev/null || true
        return 1
    fi
    rm -f "$_ab_bak"
    echo "[OK] Назначено приложений: ${_ab_cnt} → ${_ab_tgt} (find-process-mode: strict)"
}

app_rules_list() {
    _ar="${APP_RULES_FILE:-$RUN_DIR/app_rules.conf}"
    [ -f "$_ar" ] && cat "$_ar" || true
}

app_rules_add() {
    _aar_pkg=$(printf '%s' "${1:-}" | tr -d '[:space:]')
    _aar_tgt=$(printf '%s' "${2:-}" | tr -d '\r\n|' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    case "$_aar_pkg" in
        ''|*[!a-zA-Z0-9._-]*) echo "[ERR] Некорректное имя пакета: $_aar_pkg"; return 1 ;;
    esac
    [ -n "$_aar_tgt" ] || { echo "[ERR] Не указана целевая группа"; return 1; }
    _aar_f="${APP_RULES_FILE:-$RUN_DIR/app_rules.conf}"
    _aar_bak="$_aar_f.bak.$$"
    [ -f "$_aar_f" ] && cp "$_aar_f" "$_aar_bak" || : > "$_aar_bak"
    touch "$_aar_f"
    awk -F'|' -v p="$_aar_pkg" '$1 != p' "$_aar_f" > "$_aar_f.tmp.$$" || true
    printf '%s|%s\n' "$_aar_pkg" "$_aar_tgt" >> "$_aar_f.tmp.$$"
    mv -f "$_aar_f.tmp.$$" "$_aar_f"
    chmod 0600 "$_aar_f" 2>/dev/null || true
    _chk_log="$RUN_DIR/mihomo_check.log"
    if ! render_mh_cfg || ! "$MH_BIN" -t -d "$CFG_DIR" -f "$RUNTIME_CFG" >"$_chk_log" 2>&1; then
        mv -f "$_aar_bak" "$_aar_f"
        render_mh_cfg >/dev/null 2>&1 || true
        echo "[ERR] Ошибка валидации Mihomo для приложения ${_aar_pkg}"
        tail -n 5 "$_chk_log" 2>/dev/null || true
        return 1
    fi
    rm -f "$_aar_bak"
    echo "[OK] Приложение назначено: ${_aar_pkg} → ${_aar_tgt} (find-process-mode: strict)"
}

app_rules_del() {
    _dar_pkg=$(printf '%s' "${1:-}" | tr -d '[:space:]')
    _dar_f="${APP_RULES_FILE:-$RUN_DIR/app_rules.conf}"
    [ -f "$_dar_f" ] || { echo "[OK] Правил нет"; return 0; }
    awk -F'|' -v p="$_dar_pkg" '$1 != p' "$_dar_f" > "$_dar_f.tmp.$$" || true
    mv -f "$_dar_f.tmp.$$" "$_dar_f"
    chmod 0600 "$_dar_f" 2>/dev/null || true
    render_mh_cfg >/dev/null 2>&1 || true
    if [ -s "$_dar_f" ]; then
        echo "[OK] Правило удалено: ${_dar_pkg}"
    else
        echo "[OK] Правило удалено: ${_dar_pkg} (find-process-mode: off)"
    fi
}

domain_rules_list() {
    _dr="${DOMAIN_RULES_FILE:-$RUN_DIR/domain_rules.conf}"
    [ -f "$_dr" ] && cat "$_dr" || true
}

domain_rules_add_batch() {
    _db_list=$(printf '%s' "${1:-}" | tr ',\r\n;' '    ')
    _db_tgt=$(printf '%s' "${2:-}" | tr -d '\r\n|' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
    [ -n "$_db_tgt" ] || { echo "[ERR] Не указана целевая группа"; return 1; }
    _db_f="${DOMAIN_RULES_FILE:-$RUN_DIR/domain_rules.conf}"
    _db_bak="$_db_f.bak.$$"
    [ -f "$_db_f" ] && cp "$_db_f" "$_db_bak" || : > "$_db_bak"
    touch "$_db_f"
    cp "$_db_f" "$_db_f.work.$$"
    _db_cnt=0
    for _db_raw in $_db_list; do
        _db_v=$(printf '%s' "$_db_raw" | sed 's|^https\?://||; s|^\*\.||; s|^\.||' | tr -d '[:space:]' | tr 'A-Z' 'a-z')
        [ -n "$_db_v" ] || continue
        _db_type=""
        case "$_db_v" in
            *[0-9].[0-9]*/[0-9]*)
                case "$_db_v" in *[!0-9./]*) continue ;; esac
                _db_type="IP-CIDR"
                ;;
            *[!0-9.]*)
                _db_v=$(printf '%s' "$_db_v" | sed 's|/.*$||')
                case "$_db_v" in *[!a-z0-9._-]*) continue ;; *.*) ;; *) continue ;; esac
                _db_type="DOMAIN-SUFFIX"
                ;;
            *.*.*.*)
                _db_v="${_db_v}/32"
                _db_type="IP-CIDR"
                ;;
            *) continue ;;
        esac
        awk -F'|' -v v="$_db_v" '$2 != v' "$_db_f.work.$$" > "$_db_f.tmp.$$" || true
        printf '%s|%s|%s\n' "$_db_type" "$_db_v" "$_db_tgt" >> "$_db_f.tmp.$$"
        mv -f "$_db_f.tmp.$$" "$_db_f.work.$$"
        _db_cnt=$((_db_cnt + 1))
    done
    if [ "$_db_cnt" -eq 0 ]; then
        rm -f "$_db_bak" "$_db_f.work.$$"
        echo "[ERR] Нет валидных доменов или IP/CIDR"
        return 1
    fi
    mv -f "$_db_f.work.$$" "$_db_f"
    chmod 0600 "$_db_f" 2>/dev/null || true
    _chk_log="$RUN_DIR/mihomo_check.log"
    if ! render_mh_cfg || ! "$MH_BIN" -t -d "$CFG_DIR" -f "$RUNTIME_CFG" >"$_chk_log" 2>&1; then
        mv -f "$_db_bak" "$_db_f"
        render_mh_cfg >/dev/null 2>&1 || true
        echo "[ERR] Ошибка валидации Mihomo для доменов/IP"
        tail -n 5 "$_chk_log" 2>/dev/null || true
        return 1
    fi
    rm -f "$_db_bak"
    echo "[OK] Добавлено доменов/IP: ${_db_cnt} → ${_db_tgt}"
}

domain_rules_del() {
    _ddr_v=$(printf '%s' "${1:-}" | tr -d '[:space:]')
    _ddr_f="${DOMAIN_RULES_FILE:-$RUN_DIR/domain_rules.conf}"
    [ -f "$_ddr_f" ] || { echo "[OK] Правил нет"; return 0; }
    awk -F'|' -v v="$_ddr_v" '$2 != v' "$_ddr_f" > "$_ddr_f.tmp.$$" || true
    mv -f "$_ddr_f.tmp.$$" "$_ddr_f"
    chmod 0600 "$_ddr_f" 2>/dev/null || true
    render_mh_cfg >/dev/null 2>&1 || true
    echo "[OK] Удалено: ${_ddr_v}"
}
