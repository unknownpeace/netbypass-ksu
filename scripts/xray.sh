#!/system/bin/sh
# scripts/xray.sh — Xray-core v26+ TPROXY transparent proxy + POSIX subscription parser
# Zero external dependencies: pure POSIX sh + awk + busybox base64

XRAY_BIN="${XRAY_BIN:-$MODDIR/bin/xray}"
XRAY_ASSET="${XRAY_ASSET:-$MODDIR/config}"
XRAY_PID="${XRAY_PID:-$RUN_DIR/xray.pid}"
XRAY_LOG="${XRAY_LOG:-$RUN_DIR/xray.log}"
XRAY_CHECK_LOG="${XRAY_CHECK_LOG:-$RUN_DIR/xray_check.log}"
RUNTIME_CFG="${RUNTIME_CFG:-$RUN_DIR/config.json}"
SUB_FILE="${SUB_FILE:-$RUN_DIR/sub.url}"
SUB_CACHE="${SUB_CACHE:-$RUN_DIR/sub_cache.txt}"
SUB_HDR="${SUB_HDR:-$RUN_DIR/sub_headers.txt}"
NODES_FILE="${NODES_FILE:-$RUN_DIR/nodes.txt}"

TPROXY_PORT="12345"
SOCKS_PORT="10818"          # Avoids conflict with v2rayNG (10808)
TPROXY_TABLE="2022"
TPROXY_PREF="8995"
TPROXY_MARK_HEX="0x222"
XRAY_MARK="536870912"       # 0x20000000 — bypass Xray's own sockets
XRAY_MARK_HEX="0x20000000"
Z2_MARK="268435456"         # 0x10000000
Z2_MARK_HEX="0x40000000"

xray_running() {
  if [ -f "$XRAY_PID" ]; then
    _p=$(cat "$XRAY_PID" 2>/dev/null)
    if [ -n "$_p" ] && kill -0 "$_p" 2>/dev/null; then
      return 0
    fi
  fi
  pidof xray >/dev/null 2>&1
}

fetch_sub() {
  [ -s "$SUB_FILE" ] || return 1
  _url=$(head -n1 "$SUB_FILE" | tr -d '\r\n ')
  [ -n "$_url" ] || return 1
  _curl="${MODDIR}/bin/curl"
  [ -x "$_curl" ] || _curl=$(command -v curl 2>/dev/null)
  [ -n "$_curl" ] || return 1

  _ua="v2rayNG/1.8.23"
  case "${SUB_UA:-v2rayng}" in
    v2rayng)   _ua="v2rayNG/1.8.23" ;;
    happ)      _ua="Happ/2.0.0/Android" ;;
    clashmeta) _ua="clash.meta/v1.19.0" ;;
    flclash)   _ua="FlClash/v0.8.80" ;;
    *)         [ -n "${SUB_UA:-}" ] && _ua="$SUB_UA" ;;
  esac

  _tmp="$RUN_DIR/.sub_raw.$$"
  _tmph="$RUN_DIR/.sub_hdr.$$"
  rm -f "$_tmp" "$_tmph"

  if ! "$_curl" -fsSL -m 25 -A "$_ua" -D "$_tmph" -o "$_tmp" "$_url" 2>/dev/null; then
    if ! "$_curl" -fsSL -m 25 --dns-servers 77.88.8.8,1.1.1.1 -A "$_ua" -D "$_tmph" -o "$_tmp" "$_url" 2>/dev/null; then
      "$_curl" -fsSL -m 25 --doh-url https://77.88.8.8/dns-query -A "$_ua" -D "$_tmph" -o "$_tmp" "$_url" 2>/dev/null || {
        rm -f "$_tmp" "$_tmph"
        return 1
      }
    fi
  fi

  [ -s "$_tmp" ] || { rm -f "$_tmp" "$_tmph"; return 1; }
  mv -f "$_tmph" "$SUB_HDR"
  chmod 0600 "$SUB_HDR" 2>/dev/null || true

  if head -n1 "$_tmp" | grep -qE '^(vless|vmess|trojan|ss)://'; then
    mv -f "$_tmp" "$SUB_CACHE"
  else
    _bb="/data/adb/ksu/bin/busybox"
    [ -x "$_bb" ] || _bb="busybox"
    if "$_bb" base64 -d "$_tmp" > "${_tmp}.dec" 2>/dev/null && [ -s "${_tmp}.dec" ]; then
      mv -f "${_tmp}.dec" "$SUB_CACHE"
      rm -f "$_tmp"
    else
      base64 -d "$_tmp" > "${_tmp}.dec" 2>/dev/null && [ -s "${_tmp}.dec" ] && mv -f "${_tmp}.dec" "$SUB_CACHE" || mv -f "$_tmp" "$SUB_CACHE"
      rm -f "$_tmp"
    fi
  fi
  chmod 0600 "$SUB_CACHE" 2>/dev/null || true
  return 0
}

render_xray_cfg() {
  mkdir -p "$RUN_DIR"
  _tmp="$RUN_DIR/.xray_config.json.tmp"
  _uris="$RUN_DIR/.all_uris.$$"
  : > "$_uris"
  [ -s "$SUB_CACHE" ] && cat "$SUB_CACHE" >> "$_uris"
  [ -s "$NODES_FILE" ] && { echo "" >> "$_uris"; cat "$NODES_FILE" >> "$_uris"; }

  _z2_on="${Z2_ENABLED:-0}"
  _sub_host=""
  if [ -s "$SUB_FILE" ]; then
    _sub_host=$(head -n1 "$SUB_FILE" | tr -d '\r\n ' | sed -e 's|^[a-zA-Z][a-zA-Z0-9+.-]*://||' -e 's|[/?#].*$||' -e 's|^.*@||' -e 's|:[0-9]*$||')
  fi

  _outbounds_file="$RUN_DIR/.xray_outbounds.$$"
  _tags_file="$RUN_DIR/.xray_tags.$$"
  _ai_tags_file="$RUN_DIR/.xray_ai_tags.$$"
  : > "$_outbounds_file"
  : > "$_tags_file"
  : > "$_ai_tags_file"

  awk -v mark="$XRAY_MARK" -v tags_out="$_tags_file" -v ai_out="$_ai_tags_file" '
    function hexval(c,    i) {
      i = index("0123456789abcdef", tolower(c))
      return (i > 0) ? (i - 1) : -1
    }
    function urldecode(s,    out, i, len, c, h1, h2, v) {
      out = ""
      len = length(s)
      for (i = 1; i <= len; i++) {
        c = substr(s, i, 1)
        if (c == "%" && i + 2 <= len) {
          h1 = hexval(substr(s, i+1, 1))
          h2 = hexval(substr(s, i+2, 1))
          if (h1 >= 0 && h2 >= 0) {
            v = h1 * 16 + h2
            out = out sprintf("%c", v)
            i += 2
            continue
          }
        } else if (c == "+") {
          out = out " "
          continue
        }
        out = out c
      }
      return out
    }
    function jesc(s) {
      gsub(/\\/, "\\\\", s)
      gsub(/"/, "\\\"", s)
      gsub(/\r/, "", s)
      gsub(/\n/, " ", s)
      gsub(/\t/, " ", s)
      return s
    }
    BEGIN { count = 0 }
    {
      line = $0
      gsub(/\r/, "", line)
      gsub(/^[ \t]+|[ \t]+$/, "", line)
      if (line !~ /^vless:\/\//) next

      rest = substr(line, 9)
      frag = ""
      hp = index(rest, "#")
      if (hp > 0) {
        frag = urldecode(substr(rest, hp + 1))
        rest = substr(rest, 1, hp - 1)
      }
      query = ""
      qp = index(rest, "?")
      if (qp > 0) {
        query = substr(rest, qp + 1)
        rest = substr(rest, 1, qp - 1)
      }
      ap = index(rest, "@")
      if (ap == 0) next
      uuid = urldecode(substr(rest, 1, ap - 1))
      hostport = substr(rest, ap + 1)

      host = ""; port = 443
      if (substr(hostport, 1, 1) == "[") {
        rb = index(hostport, "]")
        if (rb == 0) next
        host = substr(hostport, 2, rb - 2)
        if (substr(hostport, rb + 1, 1) == ":") port = substr(hostport, rb + 2) + 0
      } else {
        cp = index(hostport, ":")
        if (cp > 0) {
          host = substr(hostport, 1, cp - 1)
          port = substr(hostport, cp + 1) + 0
        } else {
          host = hostport
        }
      }
      if (host == "" || uuid == "" || port <= 0) next

      delete p
      nq = split(query, qarr, "&")
      for (i = 1; i <= nq; i++) {
        eq = index(qarr[i], "=")
        if (eq > 0) {
          k = substr(qarr[i], 1, eq - 1)
          v = urldecode(substr(qarr[i], eq + 1))
          p[k] = v
        }
      }

      net = (p["type"] != "") ? p["type"] : "tcp"
      if (net == "raw") net = "tcp"
      sec = (p["security"] != "") ? p["security"] : "none"
      enc = (p["encryption"] != "") ? p["encryption"] : "none"
      flow = p["flow"]
      fp = (p["fp"] != "") ? p["fp"] : "chrome"
      sni = (p["sni"] != "") ? p["sni"] : host
      pbk = p["pbk"]
      sid = p["sid"]
      spx = p["spx"]
      path = (p["path"] != "") ? p["path"] : "/"
      phost = p["host"]
      svc = p["serviceName"]
      mode = (p["mode"] != "") ? p["mode"] : "auto"
      alpn = p["alpn"]

      count++
      # Classify special tags so balancers stay clean
      if (frag ~ /США|USA|United States|🇺🇸/) {
        tag = "ai-" count
        print tag > ai_out
      } else if (frag ~ /Обход белых списков|Россия|Torrent|TikTok/) {
        tag = "special-" count
      } else {
        tag = "proxy-" count
        print tag > tags_out
      }

      printf "    {\n"
      printf "      \"tag\": \"%s\",\n", jesc(tag)
      printf "      \"protocol\": \"vless\",\n"
      printf "      \"settings\": {\n"
      printf "        \"address\": \"%s\",\n", jesc(host)
      printf "        \"port\": %d,\n", port
      printf "        \"id\": \"%s\",\n", jesc(uuid)
      printf "        \"encryption\": \"%s\"", jesc(enc)
      if (flow != "" && net == "tcp" && (sec == "reality" || sec == "tls")) {
        printf ",\n        \"flow\": \"%s\"", jesc(flow)
      }
      printf "\n      },\n"
      printf "      \"streamSettings\": {\n"
      printf "        \"network\": \"%s\",\n", jesc(net)
      printf "        \"security\": \"%s\",\n", jesc(sec)
      if (sec == "reality") {
        printf "        \"realitySettings\": {\"fingerprint\": \"%s\", \"serverName\": \"%s\", \"publicKey\": \"%s\", \"shortId\": \"%s\"", jesc(fp), jesc(sni), jesc(pbk), jesc(sid)
        if (spx != "") printf ", \"spiderX\": \"%s\"", jesc(spx)
        printf "},\n"
      } else if (sec == "tls") {
        printf "        \"tlsSettings\": {\"fingerprint\": \"%s\", \"serverName\": \"%s\"", jesc(fp), jesc(sni)
        if (alpn != "") {
          printf ", \"alpn\": ["
          na = split(alpn, aarr, ",")
          for (j = 1; j <= na; j++) {
            if (j > 1) printf ","
            printf "\"%s\"", jesc(aarr[j])
          }
          printf "]"
        }
        printf "},\n"
      }
      if (net == "ws") {
        printf "        \"wsSettings\": {\"path\": \"%s\"", jesc(path)
        if (phost != "") printf ", \"headers\": {\"Host\": \"%s\"}", jesc(phost)
        printf "},\n"
      } else if (net == "grpc") {
        printf "        \"grpcSettings\": {\"serviceName\": \"%s\"},\n", jesc(svc)
      } else if (net == "xhttp") {
        printf "        \"xhttpSettings\": {\"path\": \"%s\", \"mode\": \"%s\"", jesc(path), jesc(mode)
        if (phost != "") printf ", \"host\": \"%s\"", jesc(phost)
        printf "},\n"
      } else if (net == "httpupgrade") {
        printf "        \"httpupgradeSettings\": {\"path\": \"%s\"", jesc(path)
        if (phost != "") printf ", \"host\": \"%s\"", jesc(phost)
        printf "},\n"
      }
      printf "        \"sockopt\": {\"mark\": %s}\n", mark
      printf "      }\n"
      printf "    },\n"
    }
  ' "$_uris" > "$_outbounds_file"

  _gen_count=$(wc -l < "$_tags_file" | tr -d ' ')
  _ai_count=$(wc -l < "$_ai_tags_file" | tr -d ' ')
  _total_count=$(grep -c '"protocol": "vless"' "$_outbounds_file" 2>/dev/null || echo 0)
  _first_gen=$(head -n1 "$_tags_file" 2>/dev/null)
  [ -n "$_first_gen" ] || _first_gen="DIRECT"
  _first_ai=$(head -n1 "$_ai_tags_file" 2>/dev/null)
  [ -n "$_first_ai" ] || _first_ai="$_first_gen"

  {
    printf '{\n'
    printf '  "log": {\n'
    printf '    "loglevel": "warning",\n'
    printf '    "access": "%s",\n' "$XRAY_LOG"
    printf '    "error": "%s"\n' "$XRAY_LOG"
    printf '  },\n'

    # --- DNS ---
    printf '  "dns": {\n'
    printf '    "queryStrategy": "UseIPv4",\n'
    printf '    "servers": [\n'
    printf '      {"address": "77.88.8.8", "port": 53, "domains": ["geosite:private"'
    [ -n "$_sub_host" ] && printf ', "full:%s"' "$_sub_host"
    printf '], "skipFallback": true},\n'
    printf '      "https://dns.google/dns-query",\n'
    printf '      "https://cloudflare-dns.com/dns-query"\n'
    printf '    ]\n'
    printf '  },\n'

    # --- INBOUNDS (TPROXY for transparent TCP+UDP + SOCKS5 on 10818) ---
    printf '  "inbounds": [\n'
    printf '    {\n'
    printf '      "tag": "tproxy-in",\n'
    printf '      "listen": "127.0.0.1",\n'
    printf '      "port": %s,\n' "$TPROXY_PORT"
    printf '      "protocol": "dokodemo-door",\n'
    printf '      "settings": {"network": "tcp,udp", "followRedirect": true},\n'
    printf '      "streamSettings": {"sockopt": {"tproxy": "tproxy"}},\n'
    printf '      "sniffing": {"enabled": true, "destOverride": ["http", "tls", "quic"]}\n'
    printf '    },\n'
    printf '    {\n'
    printf '      "tag": "socks-in",\n'
    printf '      "listen": "127.0.0.1",\n'
    printf '      "port": %s,\n' "$SOCKS_PORT"
    printf '      "protocol": "socks",\n'
    printf '      "settings": {"auth": "noauth", "udp": true},\n'
    printf '      "sniffing": {"enabled": true, "destOverride": ["http", "tls", "quic"]}\n'
    printf '    }\n'
    printf '  ],\n'

    # --- OUTBOUNDS ---
    printf '  "outbounds": [\n'
    cat "$_outbounds_file"
    printf '    {"tag": "DIRECT", "protocol": "freedom", "streamSettings": {"sockopt": {"mark": %s}}}' "$XRAY_MARK"
    if [ "$_z2_on" = "1" ]; then
      printf ',\n    {"tag": "ZAPRET2", "protocol": "freedom", "streamSettings": {"sockopt": {"mark": %s}}}' "$Z2_MARK"
    fi
    printf '\n  ],\n'

    # --- BURST OBSERVATORY (health-checks both proxy-* and ai-* nodes!) ---
    if [ "${_total_count:-0}" -gt 0 ]; then
      printf '  "burstObservatory": {\n'
      printf '    "subjectSelector": ["proxy-", "ai-"],\n'
      printf '    "pingConfig": {\n'
      printf '      "destination": "https://www.gstatic.com/generate_204",\n'
      printf '      "interval": "3m",\n'
      printf '      "sampling": 2,\n'
      printf '      "timeout": "5s"\n'
      printf '    }\n'
      printf '  },\n'
    fi

    # --- ROUTING ---
    printf '  "routing": {\n'
    printf '    "domainStrategy": "IPIfNonMatch",\n'
    if [ "${_gen_count:-0}" -gt 0 ] || [ "${_ai_count:-0}" -gt 0 ]; then
      printf '    "balancers": [\n'
      _bf=1
      if [ "${_gen_count:-0}" -gt 0 ]; then
        _bf=0
        printf '      {"tag": "auto-best", "selector": ["proxy-"], "strategy": {"type": "leastPing"}, "fallbackTag": "%s"}' "$_first_gen"
      fi
      if [ "${_ai_count:-0}" -gt 0 ]; then
        [ "$_bf" = "1" ] || printf ',\n'
        printf '      {"tag": "ai-best", "selector": ["ai-"], "strategy": {"type": "leastPing"}, "fallbackTag": "%s"}' "$_first_ai"
      fi
      printf '\n    ],\n'
    fi
    printf '    "rules": [\n'
    printf '      {"type": "field", "ip": ["geoip:private"], "outboundTag": "DIRECT"},\n'
    printf '      {"type": "field", "domain": ["geosite:private"], "outboundTag": "DIRECT"}'

    if [ -n "$_sub_host" ]; then
      printf ',\n      {"type": "field", "domain": ["full:%s"], "outboundTag": "DIRECT"}' "$_sub_host"
    fi

    # Dedicated AI routing (USA nodes) so Gemini / Antigravity / OpenAI / Claude always work!
    if [ "${_ai_count:-0}" -gt 0 ]; then
      printf ',\n      {"type": "field", "domain": ["geosite:category-ai-!cn", "domain:generativelanguage.googleapis.com", "domain:googleapis.com", "domain:google.com", "domain:openai.com", "domain:chatgpt.com", "domain:anthropic.com", "domain:claude.ai", "domain:antigravity.dev"], "balancerTag": "ai-best"}'
    fi

    # Custom domain rules (domain_rules.conf: type|value|target)
    if [ -s "$RUN_DIR/domain_rules.conf" ]; then
      while IFS='|' read -r _dt _dv _dtgt; do
        [ -n "$_dv" ] && [ -n "$_dtgt" ] || continue
        case "$_dt" in \#*) continue ;; esac
        _ot="DIRECT"
        case "$_dtgt" in
          DIRECT|PASS|pass|Россия) _ot="DIRECT" ;;
          "Свобода нейросетям") [ "${_ai_count:-0}" -gt 0 ] && _ot="AI" || _ot="BALANCER" ;;
          *) [ "${_gen_count:-0}" -gt 0 ] && _ot="BALANCER" || _ot="DIRECT" ;;
        esac
        case "$_dt" in
          DOMAIN-SUFFIX|domain_suffix)
            if [ "$_ot" = "AI" ]; then
              printf ',\n      {"type": "field", "domain": ["domain:%s"], "balancerTag": "ai-best"}' "$_dv"
            elif [ "$_ot" = "BALANCER" ]; then
              printf ',\n      {"type": "field", "domain": ["domain:%s"], "balancerTag": "auto-best"}' "$_dv"
            else
              printf ',\n      {"type": "field", "domain": ["domain:%s"], "outboundTag": "DIRECT"}' "$_dv"
            fi
            ;;
          IP-CIDR|ip_cidr)
            if [ "$_ot" = "AI" ]; then
              printf ',\n      {"type": "field", "ip": ["%s"], "balancerTag": "ai-best"}' "$_dv"
            elif [ "$_ot" = "BALANCER" ]; then
              printf ',\n      {"type": "field", "ip": ["%s"], "balancerTag": "auto-best"}' "$_dv"
            else
              printf ',\n      {"type": "field", "ip": ["%s"], "outboundTag": "DIRECT"}' "$_dv"
            fi
            ;;
        esac
      done < "$RUN_DIR/domain_rules.conf"
    fi

    # Russia direct
    printf ',\n      {"type": "field", "domain": ["geosite:category-gov-ru", "geosite:category-bank-ru", "geosite:category-ru"], "outboundTag": "DIRECT"}'
    printf ',\n      {"type": "field", "ip": ["geoip:ru"], "outboundTag": "DIRECT"}'

    # Catch-all
    if [ "${_gen_count:-0}" -gt 0 ]; then
      printf ',\n      {"type": "field", "network": "tcp,udp", "balancerTag": "auto-best"}'
    else
      printf ',\n      {"type": "field", "network": "tcp,udp", "outboundTag": "DIRECT"}'
    fi
    printf '\n    ]\n'
    printf '  }\n'
    printf '}\n'
  } > "$_tmp"

  rm -f "$_uris" "$_outbounds_file" "$_tags_file" "$_ai_tags_file"
  chmod 0600 "$_tmp" 2>/dev/null || true
  mv -f "$_tmp" "$RUNTIME_CFG"
  echo "$_total_count" > "$RUN_DIR/nodes.count"
  echo "$_ai_count" > "$RUN_DIR/ai_nodes.count"
  return 0
}

xray_check_cfg() {
  [ -x "$XRAY_BIN" ] || { echo "xray binary missing: $XRAY_BIN" > "$XRAY_CHECK_LOG"; return 1; }
  XRAY_LOCATION_ASSET="$XRAY_ASSET" "$XRAY_BIN" run -test -c "$RUNTIME_CFG" > "$XRAY_CHECK_LOG" 2>&1
}

xray_setup_tproxy() {
  xray_teardown_tproxy

  # Policy routing: fwmark 0x222 -> local table 2022
  ip rule add pref "$TPROXY_PREF" fwmark "$TPROXY_MARK_HEX" lookup "$TPROXY_TABLE" 2>/dev/null || return 1
  ip route replace local 0.0.0.0/0 dev lo table "$TPROXY_TABLE" 2>/dev/null || return 1

  # Outbound marking chain (routes local app traffic into PREROUTING TPROXY via lo)
  iptables -t mangle -N XRAY_OUT 2>/dev/null || iptables -t mangle -F XRAY_OUT
  iptables -t mangle -A XRAY_OUT -o lo -j RETURN
  iptables -t mangle -A XRAY_OUT -d 0.0.0.0/8 -j RETURN
  iptables -t mangle -A XRAY_OUT -d 10.0.0.0/8 -j RETURN
  iptables -t mangle -A XRAY_OUT -d 127.0.0.0/8 -j RETURN
  iptables -t mangle -A XRAY_OUT -d 169.254.0.0/16 -j RETURN
  iptables -t mangle -A XRAY_OUT -d 172.16.0.0/12 -j RETURN
  iptables -t mangle -A XRAY_OUT -d 192.168.0.0/16 -j RETURN
  iptables -t mangle -A XRAY_OUT -d 224.0.0.0/4 -j RETURN
  iptables -t mangle -A XRAY_OUT -d 240.0.0.0/4 -j RETURN
  iptables -t mangle -A XRAY_OUT -m mark --mark "$XRAY_MARK_HEX/$XRAY_MARK_HEX" -j RETURN
  iptables -t mangle -A XRAY_OUT -m mark --mark "$Z2_MARK_HEX/$Z2_MARK_HEX" -j RETURN
  iptables -t mangle -A XRAY_OUT -p tcp -j MARK --set-mark "$TPROXY_MARK_HEX"
  iptables -t mangle -A XRAY_OUT -p udp -j MARK --set-mark "$TPROXY_MARK_HEX"

  # Prerouting TPROXY chain
  iptables -t mangle -N XRAY_PRE 2>/dev/null || iptables -t mangle -F XRAY_PRE
  iptables -t mangle -A XRAY_PRE -d 0.0.0.0/8 -j RETURN
  iptables -t mangle -A XRAY_PRE -d 10.0.0.0/8 -j RETURN
  iptables -t mangle -A XRAY_PRE -d 127.0.0.0/8 -j RETURN
  iptables -t mangle -A XRAY_PRE -d 169.254.0.0/16 -j RETURN
  iptables -t mangle -A XRAY_PRE -d 172.16.0.0/12 -j RETURN
  iptables -t mangle -A XRAY_PRE -d 192.168.0.0/16 -j RETURN
  iptables -t mangle -A XRAY_PRE -d 224.0.0.0/4 -j RETURN
  iptables -t mangle -A XRAY_PRE -d 240.0.0.0/4 -j RETURN
  iptables -t mangle -A XRAY_PRE -p tcp -m mark --mark "$TPROXY_MARK_HEX" -j TPROXY --on-port "$TPROXY_PORT" --tproxy-mark "$TPROXY_MARK_HEX"
  iptables -t mangle -A XRAY_PRE -p udp -m mark --mark "$TPROXY_MARK_HEX" -j TPROXY --on-port "$TPROXY_PORT" --tproxy-mark "$TPROXY_MARK_HEX"

  iptables -t mangle -I OUTPUT -j XRAY_OUT
  iptables -t mangle -I PREROUTING -j XRAY_PRE
  return 0
}

xray_teardown_tproxy() {
  iptables -t mangle -D OUTPUT -j XRAY_OUT 2>/dev/null || true
  iptables -t mangle -D PREROUTING -j XRAY_PRE 2>/dev/null || true
  iptables -t mangle -F XRAY_OUT 2>/dev/null || true
  iptables -t mangle -X XRAY_OUT 2>/dev/null || true
  iptables -t mangle -F XRAY_PRE 2>/dev/null || true
  iptables -t mangle -X XRAY_PRE 2>/dev/null || true
  ip rule del pref "$TPROXY_PREF" 2>/dev/null || true
  ip route flush table "$TPROXY_TABLE" 2>/dev/null || true
}

start_xray() {
  [ -x "$XRAY_BIN" ] || { echo "[xray] binary missing" >> "$XRAY_LOG"; return 1; }
  if [ ! -s "$SUB_CACHE" ] && [ -s "$SUB_FILE" ]; then
    fetch_sub || echo "[xray] warning: fetch_sub failed" >> "$XRAY_LOG"
  fi
  render_xray_cfg || return 1
  if ! xray_check_cfg; then
    cat "$XRAY_CHECK_LOG" >> "$XRAY_LOG"
    return 1
  fi
  stop_xray
  : > "$XRAY_LOG"
  XRAY_LOCATION_ASSET="$XRAY_ASSET" nohup "$XRAY_BIN" run -c "$RUNTIME_CFG" >> "$XRAY_LOG" 2>&1 </dev/null &
  _pid=$!
  echo "$_pid" > "$XRAY_PID"
  sleep 1
  if ! kill -0 "$_pid" 2>/dev/null; then
    echo "[xray] exited immediately" >> "$XRAY_LOG"
    return 1
  fi
  xray_setup_tproxy || {
    echo "[xray] TPROXY setup failed — stopping orphan xray" >> "$XRAY_LOG"
    stop_xray
    return 1
  }
  return 0
}

stop_xray() {
  xray_teardown_tproxy
  if [ -f "$XRAY_PID" ]; then
    _p=$(cat "$XRAY_PID" 2>/dev/null)
    [ -n "$_p" ] && kill "$_p" 2>/dev/null || true
    sleep 1
    [ -n "$_p" ] && kill -9 "$_p" 2>/dev/null || true
    rm -f "$XRAY_PID"
  fi
  for _p in $(pidof xray 2>/dev/null); do
    kill -9 "$_p" 2>/dev/null || true
  done
}
