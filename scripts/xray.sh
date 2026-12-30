#!/system/bin/sh
# scripts/xray.sh — Xray-core v26+ lifecycle, subscription parser & JSON config generator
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
TUN_DEV="MetaTun"
TUN_ADDR="172.19.0.1/30"
TUN_TABLE="2022"
TUN_RULE_PREF="9010"
XRAY_MARK="536870912"       # 0x20000000 (matches firewall.sh MH_MARK)
XRAY_MARK_HEX="0x20000000"
Z2_MARK="268435456"         # 0x10000000 (matches firewall.sh Z2_PROXY_MARK)

xray_running() {
  if [ -f "$XRAY_PID" ]; then
    _p=$(cat "$XRAY_PID" 2>/dev/null)
    if [ -n "$_p" ] && kill -0 "$_p" 2>/dev/null; then
      return 0
    fi
  fi
  pidof xray >/dev/null 2>&1
}

# Fetch subscription URL (saves raw decoded URI list to $SUB_CACHE, headers to $SUB_HDR)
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

  # Try normal DNS first, fallback to explicit DNS / DoH for Android root env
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

  # Auto-detect raw URI list vs base64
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

# Generate full Xray-core JSON config (supports vless:// tcp/raw/ws/grpc/xhttp/httpupgrade + reality/tls/none)
render_xray_cfg() {
  mkdir -p "$RUN_DIR"
  _tmp="$RUN_DIR/.xray_config.json.tmp"
  _uris="$RUN_DIR/.all_uris.$$"
  : > "$_uris"
  [ -s "$SUB_CACHE" ] && cat "$SUB_CACHE" >> "$_uris"
  [ -s "$NODES_FILE" ] && { echo "" >> "$_uris"; cat "$NODES_FILE" >> "$_uris"; }

  _ab_enabled="1"
  case "${ADBLOCK_LIST:-hagezi-pro}" in
    off|none) _ab_enabled="0" ;;
  esac
  _z2_on="${Z2_ENABLED:-0}"
  _dns_port="${DNS_PORT:-10553}"
  _sub_host=""
  if [ -s "$SUB_FILE" ]; then
    _sub_host=$(head -n1 "$SUB_FILE" | tr -d '\r\n ' | sed -e 's|^[a-zA-Z][a-zA-Z0-9+.-]*://||' -e 's|[/?#].*$||' -e 's|^.*@||' -e 's|:[0-9]*$||')
  fi

  # Parse URIs into outbound JSON objects + collect node tags
  _outbounds_file="$RUN_DIR/.xray_outbounds.$$"
  _tags_file="$RUN_DIR/.xray_tags.$$"
  : > "$_outbounds_file"
  : > "$_tags_file"

  awk -v mark="$XRAY_MARK" -v tags_out="$_tags_file" '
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
      # Split fragment (#name)
      frag = ""
      hp = index(rest, "#")
      if (hp > 0) {
        frag = urldecode(substr(rest, hp + 1))
        rest = substr(rest, 1, hp - 1)
      }
      # Split query (?params)
      query = ""
      qp = index(rest, "?")
      if (qp > 0) {
        query = substr(rest, qp + 1)
        rest = substr(rest, 1, qp - 1)
      }
      # Split uuid@host:port
      ap = index(rest, "@")
      if (ap == 0) next
      uuid = urldecode(substr(rest, 1, ap - 1))
      hostport = substr(rest, ap + 1)

      # IPv6 [addr]:port vs host:port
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

      # Parse query params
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
      tag = "proxy-" count
      print tag > tags_out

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

  _node_count=$(wc -l < "$_tags_file" | tr -d ' ')
  _first_tag="DIRECT"
  if [ "${_node_count:-0}" -gt 0 ]; then
    _first_tag=$(head -n1 "$_tags_file")
  fi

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

    # --- INBOUNDS ---
    printf '  "inbounds": [\n'
    printf '    {\n'
    printf '      "tag": "tun-in",\n'
    printf '      "protocol": "tun",\n'
    printf '      "settings": {"name": "%s", "MTU": 1400},\n' "$TUN_DEV"
    printf '      "sniffing": {"enabled": true, "destOverride": ["http", "tls", "quic"]}\n'
    printf '    },\n'
    printf '    {\n'
    printf '      "tag": "socks-in",\n'
    printf '      "listen": "127.0.0.1",\n'
    printf '      "port": 10818,\n'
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

    # --- BURST OBSERVATORY (auto-picks fastest VLESS+Reality node!) ---
    if [ "${_node_count:-0}" -gt 0 ]; then
      printf '  "burstObservatory": {\n'
      printf '    "subjectSelector": ["proxy-"],\n'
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
    if [ "${_node_count:-0}" -gt 0 ]; then
      printf '    "balancers": [\n'
      printf '      {"tag": "auto-best", "selector": ["proxy-"], "strategy": {"type": "leastPing"}, "fallbackTag": "%s"}\n' "$_first_tag"
      printf '    ],\n'
    fi
    printf '    "rules": [\n'
    printf '      {"type": "field", "ip": ["geoip:private"], "outboundTag": "DIRECT"},\n'
    printf '      {"type": "field", "domain": ["geosite:private"], "outboundTag": "DIRECT"}'

    if [ -n "$_sub_host" ]; then
      printf ',\n      {"type": "field", "domain": ["full:%s"], "outboundTag": "DIRECT"}' "$_sub_host"
    fi

    # Custom domain rules (domain_rules.conf: type|value|target)
    if [ -s "$RUN_DIR/domain_rules.conf" ]; then
      while IFS='|' read -r _dt _dv _dtgt; do
        [ -n "$_dv" ] && [ -n "$_dtgt" ] || continue
        case "$_dt" in \#*) continue ;; esac
        _ot="DIRECT"
        case "$_dtgt" in
          DIRECT|PASS|pass|Россия) _ot="DIRECT" ;;
          *) [ "${_node_count:-0}" -gt 0 ] && _ot="BALANCER" || _ot="DIRECT" ;;
        esac
        case "$_dt" in
          DOMAIN-SUFFIX|domain_suffix)
            if [ "$_ot" = "BALANCER" ]; then
              printf ',\n      {"type": "field", "domain": ["domain:%s"], "balancerTag": "auto-best"}' "$_dv"
            else
              printf ',\n      {"type": "field", "domain": ["domain:%s"], "outboundTag": "DIRECT"}' "$_dv"
            fi
            ;;
          IP-CIDR|ip_cidr)
            if [ "$_ot" = "BALANCER" ]; then
              printf ',\n      {"type": "field", "ip": ["%s"], "balancerTag": "auto-best"}' "$_dv"
            else
              printf ',\n      {"type": "field", "ip": ["%s"], "outboundTag": "DIRECT"}' "$_dv"
            fi
            ;;
        esac
      done < "$RUN_DIR/domain_rules.conf"
    fi

    # Russia direct rule (geoip:ru / geosite:category-ru)
    printf ',\n      {"type": "field", "domain": ["geosite:category-gov-ru", "geosite:category-bank-ru", "geosite:category-ru"], "outboundTag": "DIRECT"}'
    printf ',\n      {"type": "field", "ip": ["geoip:ru"], "outboundTag": "DIRECT"}'

    # Catch-all to auto-best balancer
    if [ "${_node_count:-0}" -gt 0 ]; then
      printf ',\n      {"type": "field", "network": "tcp,udp", "balancerTag": "auto-best"}'
    else
      printf ',\n      {"type": "field", "network": "tcp,udp", "outboundTag": "DIRECT"}'
    fi
    printf '\n    ]\n'
    printf '  }\n'
    printf '}\n'
  } > "$_tmp"

  rm -f "$_uris" "$_outbounds_file" "$_tags_file"
  chmod 0600 "$_tmp" 2>/dev/null || true
  mv -f "$_tmp" "$RUNTIME_CFG"
  echo "$_node_count" > "$RUN_DIR/nodes.count"
  return 0
}

xray_check_cfg() {
  [ -x "$XRAY_BIN" ] || { echo "xray binary missing: $XRAY_BIN" > "$XRAY_CHECK_LOG"; return 1; }
  XRAY_LOCATION_ASSET="$XRAY_ASSET" "$XRAY_BIN" run -test -c "$RUNTIME_CFG" > "$XRAY_CHECK_LOG" 2>&1
}

# Setup policy routing for MetaTun (called ONLY on explicit `action.sh start`, never during install!)
xray_setup_tun_routes() {
  _i=0
  while [ "$_i" -lt 15 ]; do
    [ -d "/sys/class/net/$TUN_DEV" ] && break
    sleep 1
    _i=$((_i + 1))
  done
  [ -d "/sys/class/net/$TUN_DEV" ] || return 1

  ip addr replace "$TUN_ADDR" dev "$TUN_DEV" 2>/dev/null || true
  ip link set "$TUN_DEV" mtu 1400 up 2>/dev/null || true
  ip route replace default dev "$TUN_DEV" table "$TUN_TABLE" 2>/dev/null || true

  # Ensure Xray's own marked sockets (0x20000000) bypass TUN table
  ip rule del pref 8990 2>/dev/null || true
  ip rule del pref "$TUN_RULE_PREF" 2>/dev/null || true
  ip rule add pref 8990 fwmark "$XRAY_MARK_HEX/$XRAY_MARK_HEX" lookup main 2>/dev/null || true
  ip rule add pref "$TUN_RULE_PREF" from all lookup "$TUN_TABLE" 2>/dev/null || true
  return 0
}

xray_teardown_tun_routes() {
  ip rule del pref 8990 2>/dev/null || true
  ip rule del pref "$TUN_RULE_PREF" 2>/dev/null || true
  ip route flush table "$TUN_TABLE" 2>/dev/null || true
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
  xray_setup_tun_routes || {
    echo "[xray] MetaTun route setup failed — stopping orphan xray" >> "$XRAY_LOG"
    stop_xray
    return 1
  }
  return 0
}

stop_xray() {
  xray_teardown_tun_routes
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
