#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}/.." 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR=".."
CONF="$MODDIR/config/zapret2.conf"
. "$MODDIR/scripts/common.sh"

IPT_POST="ZAPRET2_POST"
IPT_PRE="ZAPRET2_PRE"
IPT_TETHER_DNS="MH_TETHER_DNS"
IPT_WAIT="-w 5"

QNUM=200
FWMARK=0x40000000
MH_MARK=0x20000000
TCP_PORTS="80,443"
UDP_PORTS="443"
Z2_ENABLED=1
Z2_VOICE_UDP=0
DNS_PORT=10553
[ -f "$CONF" ] && . "$CONF"
[ "$Z2_VOICE_UDP" = 1 ] && [ "$UDP_PORTS" = "443" ] && UDP_PORTS="443,3478-3481,5349,19294-19344,50000-65535"

NETS4="10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 169.254.0.0/16 127.0.0.0/8 224.0.0.0/4 255.255.255.255/32"
NETS6="fc00::/7 fe80::/10 ::1/128 ff00::/8"

ipt_port() {
    case "$1" in
        *-*) echo "${1%%-*}:${1#*-}" ;;
        *) echo "$1" ;;
    esac
}

ip_rule_del_pref() {
    while ip rule del pref "$1" 2>/dev/null; do :; done
}

ipt_drop_chain() {
    _cmd="$1"; _parent="$2"; _chain="$3"
    while $_cmd -D "$_parent" -j "$_chain" 2>/dev/null; do :; done
    $_cmd -F "$_chain" 2>/dev/null
    $_cmd -X "$_chain" 2>/dev/null
}

probe_mangle_rule() {
    _b="$1"; shift
    _t="$_b $IPT_WAIT -t mangle"
    $_t -N Z2_PROBE 2>/dev/null
    $_t -F Z2_PROBE 2>/dev/null
    if $_t -A Z2_PROBE "$@" >/dev/null 2>&1; then
        $_t -F Z2_PROBE 2>/dev/null
        $_t -X Z2_PROBE 2>/dev/null
        return 0
    fi
    $_t -F Z2_PROBE 2>/dev/null
    $_t -X Z2_PROBE 2>/dev/null
    return 1
}

ipt_clear_one() {
    B="$1"
    command -v "$B" >/dev/null 2>&1 || return 0
    T="$B $IPT_WAIT -t mangle"
    ipt_drop_chain "$T" POSTROUTING "$IPT_POST"
    ipt_drop_chain "$T" PREROUTING "$IPT_PRE"
}

ipv6_guard_stop() {
    if command -v ip6tables >/dev/null 2>&1; then
        ipt_drop_chain "ip6tables $IPT_WAIT" OUTPUT MH_BLOCK6
    fi
}

ipv6_guard_start() {
    command -v ip6tables >/dev/null 2>&1 || return 0
    ip6tables $IPT_WAIT -N MH_BLOCK6 2>/dev/null || true
    ip6tables $IPT_WAIT -F MH_BLOCK6 2>/dev/null || true
    ip6tables $IPT_WAIT -A MH_BLOCK6 -o lo -j RETURN 2>/dev/null || true
    ip6tables $IPT_WAIT -A MH_BLOCK6 -d fe80::/10 -j RETURN 2>/dev/null || true
    ip6tables $IPT_WAIT -A MH_BLOCK6 -d fc00::/7 -j RETURN 2>/dev/null || true
    ip6tables $IPT_WAIT -A MH_BLOCK6 -d ff00::/8 -j RETURN 2>/dev/null || true
    ip6tables $IPT_WAIT -A MH_BLOCK6 -m mark --mark "$MH_MARK/$MH_MARK" -j RETURN 2>/dev/null || true
    ip6tables $IPT_WAIT -A MH_BLOCK6 -j REJECT --reject-with icmp6-adm-prohibited 2>/dev/null || ip6tables $IPT_WAIT -A MH_BLOCK6 -j DROP 2>/dev/null || true
    ip6tables $IPT_WAIT -C OUTPUT -j MH_BLOCK6 2>/dev/null || ip6tables $IPT_WAIT -I OUTPUT -j MH_BLOCK6 2>/dev/null || true
}

dns_guard_stop() {
    ipt_drop_chain "iptables $IPT_WAIT" INPUT MH_DNS_GUARD
}

dns_guard_start() {
    iptables $IPT_WAIT -N MH_DNS_GUARD 2>/dev/null || true
    iptables $IPT_WAIT -F MH_DNS_GUARD 2>/dev/null || true
    iptables $IPT_WAIT -A MH_DNS_GUARD -i lo -j RETURN 2>/dev/null || true
    for iface in ap+ swlan+ softap+ wlan1 wlan2 rndis+ ncm+ usb+ eth+ bt-pan; do
        iptables $IPT_WAIT -A MH_DNS_GUARD -i "$iface" -p udp --dport "$DNS_PORT" -j RETURN 2>/dev/null || true
        iptables $IPT_WAIT -A MH_DNS_GUARD -i "$iface" -p tcp --dport "$DNS_PORT" -j RETURN 2>/dev/null || true
    done
    iptables $IPT_WAIT -A MH_DNS_GUARD -p udp --dport "$DNS_PORT" -j DROP 2>/dev/null || true
    iptables $IPT_WAIT -A MH_DNS_GUARD -p tcp --dport "$DNS_PORT" -j DROP 2>/dev/null || true
    iptables $IPT_WAIT -C INPUT -j MH_DNS_GUARD 2>/dev/null || iptables $IPT_WAIT -I INPUT -j MH_DNS_GUARD 2>/dev/null || true
}

tether_stop() {
    ip_rule_del_pref 5100
    ipt_drop_chain "iptables $IPT_WAIT" FORWARD MH_TETHER
    ipt_drop_chain "iptables $IPT_WAIT -t nat" POSTROUTING MH_TETHER_NAT
    ipt_drop_chain "iptables $IPT_WAIT -t nat" PREROUTING "$IPT_TETHER_DNS"
    if command -v ip6tables >/dev/null 2>&1; then
        ipt_drop_chain "ip6tables $IPT_WAIT" FORWARD MH_TETHER6
    fi
    ipv6_guard_stop
}

tether_start() {
    ipv6_guard_start
    has_tether_iface || return 0

    TUN_TBL=""
    _n=0
    while [ "$_n" -lt 16 ]; do
        TUN_TBL=$(ip route show table all 2>/dev/null | awk '/^default dev MetaTun/ {for(i=1;i<=NF;i++) if($i=="table") {print $(i+1); exit}}')
        [ -n "$TUN_TBL" ] && break
        _n=$((_n + 1))
        sleep 0.5 2>/dev/null || sleep 1
    done
    [ -n "$TUN_TBL" ] || TUN_TBL=2022

    ip_rule_del_pref 5100
    for p in /sys/class/net/*; do
        [ -e "$p" ] || continue
        _if="${p##*/}"
        case "$_if" in
            ap*|swlan*|softap*|rndis*|ncm*|usb*|eth*|bt-pan|wlan[1-9]*)
                ip rule add pref 5100 iif "$_if" lookup "$TUN_TBL" 2>/dev/null || true
                ;;
        esac
    done
    [ -w /proc/sys/net/ipv4/ip_forward ] && echo 1 > /proc/sys/net/ipv4/ip_forward 2>/dev/null || true

    iptables $IPT_WAIT -N MH_TETHER 2>/dev/null || true
    iptables $IPT_WAIT -F MH_TETHER 2>/dev/null || true
    iptables $IPT_WAIT -A MH_TETHER -i MetaTun -j ACCEPT 2>/dev/null || true
    iptables $IPT_WAIT -A MH_TETHER -o MetaTun -j ACCEPT 2>/dev/null || true
    iptables $IPT_WAIT -C FORWARD -j MH_TETHER 2>/dev/null || iptables $IPT_WAIT -I FORWARD -j MH_TETHER 2>/dev/null || true

    iptables $IPT_WAIT -t nat -N MH_TETHER_NAT 2>/dev/null || true
    iptables $IPT_WAIT -t nat -F MH_TETHER_NAT 2>/dev/null || true
    iptables $IPT_WAIT -t nat -A MH_TETHER_NAT -o MetaTun -j MASQUERADE 2>/dev/null || true
    iptables $IPT_WAIT -t nat -C POSTROUTING -j MH_TETHER_NAT 2>/dev/null || iptables $IPT_WAIT -t nat -I POSTROUTING -j MH_TETHER_NAT 2>/dev/null || true

    T="iptables $IPT_WAIT -t nat"
    $T -N "$IPT_TETHER_DNS" 2>/dev/null || true
    $T -F "$IPT_TETHER_DNS" 2>/dev/null || true
    for iface in ap+ swlan+ softap+ wlan1 wlan2 rndis+ ncm+ usb+ eth+ bt-pan; do
        $T -A "$IPT_TETHER_DNS" -i "$iface" -p udp --dport 53 -j REDIRECT --to-ports "$DNS_PORT" 2>/dev/null || true
        $T -A "$IPT_TETHER_DNS" -i "$iface" -p tcp --dport 53 -j REDIRECT --to-ports "$DNS_PORT" 2>/dev/null || true
    done
    $T -C PREROUTING -j "$IPT_TETHER_DNS" 2>/dev/null || $T -I PREROUTING -j "$IPT_TETHER_DNS" 2>/dev/null || true

    if command -v ip6tables >/dev/null 2>&1; then
        ip6tables $IPT_WAIT -N MH_TETHER6 2>/dev/null || true
        ip6tables $IPT_WAIT -F MH_TETHER6 2>/dev/null || true
        for iface in ap+ swlan+ softap+ wlan1 wlan2 rndis+ ncm+ usb+ eth+ bt-pan; do
            ip6tables $IPT_WAIT -A MH_TETHER6 -i "$iface" -j REJECT --reject-with icmp6-adm-prohibited 2>/dev/null || ip6tables $IPT_WAIT -A MH_TETHER6 -i "$iface" -j DROP 2>/dev/null || true
        done
        ip6tables $IPT_WAIT -C FORWARD -j MH_TETHER6 2>/dev/null || ip6tables $IPT_WAIT -I FORWARD -j MH_TETHER6 2>/dev/null || true
    fi
}

tether_ensure() {
    has_tether_iface || return 0
    if ! iptables $IPT_WAIT -L MH_TETHER -n >/dev/null 2>&1 \
        || ! iptables $IPT_WAIT -t nat -C POSTROUTING -j MH_TETHER_NAT 2>/dev/null \
        || ! iptables $IPT_WAIT -t nat -C PREROUTING -j "$IPT_TETHER_DNS" 2>/dev/null; then
        tether_start
        return 0
    fi

    if ! iptables $IPT_WAIT -L FORWARD -n --line-numbers 2>/dev/null | awk '$1==1 && $2=="MH_TETHER"{ok=1} END{exit !ok}'; then
        while iptables $IPT_WAIT -D FORWARD -j MH_TETHER 2>/dev/null; do :; done
        iptables $IPT_WAIT -I FORWARD -j MH_TETHER 2>/dev/null || true
    fi

    _rules=$(ip rule show 2>/dev/null)
    TUN_TBL=""
    for p in /sys/class/net/*; do
        [ -e "$p" ] || continue
        _if="${p##*/}"
        case "$_if" in
            ap*|swlan*|softap*|rndis*|ncm*|usb*|eth*|bt-pan|wlan[1-9]*)
                if ! printf '%s\n' "$_rules" | awk -v iface="$_if" '$0 ~ /^5100:/ && $0 !~ /\[detached\]/ {for(i=1;i<=NF;i++) if($i=="iif" && $(i+1)==iface) {ok=1; exit}} END{exit !ok}'; then
                    if [ -z "$TUN_TBL" ]; then
                        TUN_TBL=$(ip route show table all 2>/dev/null | awk '/^default dev MetaTun/ {for(i=1;i<=NF;i++) if($i=="table") {print $(i+1); exit}}')
                        [ -n "$TUN_TBL" ] || TUN_TBL=2022
                    fi
                    ip rule del pref 5100 iif "$_if" 2>/dev/null || true
                    ip rule add pref 5100 iif "$_if" lookup "$TUN_TBL" 2>/dev/null || true
                    [ -w /proc/sys/net/ipv4/ip_forward ] && echo 1 > /proc/sys/net/ipv4/ip_forward 2>/dev/null || true
                fi
                ;;
        esac
    done
}

ipt_bypass_rules() {
    _t="$1"; _chain="$2"; _if_flag="$3"; _ip_flag="$4"; _fam="$5"
    $_t -A "$_chain" "$_if_flag" lo -j RETURN || return 1
    for _iface in tun+ MetaTun dummy+; do
        $_t -A "$_chain" "$_if_flag" "$_iface" -j RETURN || return 1
    done
    _priv="$NETS4"
    [ "$_fam" = 6 ] && _priv="$NETS6"
    for _n in $_priv; do
        $_t -A "$_chain" "$_ip_flag" "$_n" -j RETURN || return 1
    done
    $_t -A "$_chain" -m mark --mark "$FWMARK/$FWMARK" -j RETURN || return 1
    $_t -A "$_chain" -m mark --mark "$MH_MARK/$MH_MARK" -j RETURN || return 1
    if [ "$_dir" = "-o" ] && [ "${LOCAL_PROXY_ENABLED:-0}" = "1" ] && [ -n "${LOCAL_PROXY_PKG:-}" ]; then
        if probe_mangle_rule "${_t%% *}" -m owner --uid-owner 0 -j RETURN; then
            _lp_oifs="$IFS"; IFS=","
            for _lp_p in $LOCAL_PROXY_PKG; do
                IFS="$_lp_oifs"
                _lp_p=$(printf '%s' "$_lp_p" | tr -d '[:space:]')
                [ -n "$_lp_p" ] || continue
                _lp_u=$(awk -v pkg="$_lp_p" '$1 == pkg { print $2; exit }' /data/system/packages.list 2>/dev/null)
                [ -n "$_lp_u" ] || _lp_u=$(stat -c '%u' "/data/data/$_lp_p" 2>/dev/null || true)
                case "$_lp_u" in
                    ''|*[!0-9]*) ;;
                    *) $_t -A "$_chain" -m owner --uid-owner "$_lp_u" -j RETURN 2>/dev/null || true ;;
                esac
            done
            IFS="$_lp_oifs"
        fi
    fi
    return 0
}

ipt_apply_one() {
    B="$1"
    FAM="$2"
    command -v "$B" >/dev/null 2>&1 || return 0
    if ! probe_mangle_rule "$B" -p tcp --dport 1 -j NFQUEUE --queue-num "$QNUM" --queue-bypass; then
        if [ "$FAM" = 6 ]; then
            echo "[WARN] $B: нет поддержки xt_NFQUEUE для IPv6 (IPv4 продолжит работать)"
        else
            echo "[ERR] Ядро не поддерживает xt_NFQUEUE ($B) — NetBypass невозможен на этом ядре"
        fi
        return 1
    fi

    T="$B $IPT_WAIT -t mangle"
    ipt_clear_one "$B"

    CB_OUT=""
    CB_IN=""
    if probe_mangle_rule "$B" -p tcp -m connbytes --connbytes-dir=original --connbytes-mode=packets --connbytes 1:10 -j RETURN; then
        CB_OUT="-m connbytes --connbytes-dir=original --connbytes-mode=packets --connbytes 1:10"
        CB_IN="-m connbytes --connbytes-dir=reply --connbytes-mode=packets --connbytes 1:3"
    elif [ "$FAM" = 4 ]; then
        echo "[WARN] $B: xt_connbytes не поддерживается ядром, весь трафик портов пойдёт в NFQUEUE" >&2
    fi

    $T -N "$IPT_POST" 2>/dev/null || true
    $T -F "$IPT_POST" || return 1
    $T -N "$IPT_PRE" 2>/dev/null || true
    $T -F "$IPT_PRE" || return 1
    $T -C POSTROUTING -j "$IPT_POST" 2>/dev/null || $T -I POSTROUTING -j "$IPT_POST" || return 1
    $T -C PREROUTING -j "$IPT_PRE" 2>/dev/null || $T -I PREROUTING -j "$IPT_PRE" || return 1

    ipt_bypass_rules "$T" "$IPT_POST" -o -d "$FAM" || return 1
    _old_ifs="$IFS"; IFS=","
    for p in $TCP_PORTS; do
        IFS="$_old_ifs"
        [ -n "$p" ] && { $T -A "$IPT_POST" -p tcp --dport "$(ipt_port "$p")" $CB_OUT \
            -j NFQUEUE --queue-num "$QNUM" --queue-bypass || return 1; }
    done
    IFS=","
    for p in $UDP_PORTS; do
        IFS="$_old_ifs"
        [ -n "$p" ] && { $T -A "$IPT_POST" -p udp --dport "$(ipt_port "$p")" $CB_OUT \
            -j NFQUEUE --queue-num "$QNUM" --queue-bypass || return 1; }
    done
    IFS="$_old_ifs"

    ipt_bypass_rules "$T" "$IPT_PRE" -i -s "$FAM" || return 1
    IFS=","
    for p in $TCP_PORTS; do
        IFS="$_old_ifs"
        [ -n "$p" ] && { $T -A "$IPT_PRE" -p tcp --sport "$(ipt_port "$p")" $CB_IN \
            -j NFQUEUE --queue-num "$QNUM" --queue-bypass || return 1; }
    done
    IFS="$_old_ifs"
    return 0
}

fwmark_sync() {
    ip_rule_del_pref 5000
    DEF_TBL=""
    if wifi_active; then
        DEF_TBL=$(ip route show table all 2>/dev/null | awk '/^default / && $0 ~ /dev wlan0/ {t="main"; for(i=1;i<=NF;i++) if($i=="table") t=$(i+1); print t; exit}')
    fi
    if [ -z "$DEF_TBL" ]; then
        DEF_TBL=$(ip rule show 2>/dev/null | awk '/^31000:/ {for(i=1;i<=NF;i++) if($i=="lookup") {t=$(i+1); if(t!="" && t!="local_network" && t!="dummy0" && t!~"^(MetaTun|tun)") print t; exit}}')
    fi
    if [ -z "$DEF_TBL" ]; then
        _WAN_IF=$(ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev") {print $(i+1); exit}}')
        case "$_WAN_IF" in
            ""|MetaTun|tun*|dummy*) ;;
            *)
                DEF_TBL=$(ip route show table all 2>/dev/null | awk -v d="$_WAN_IF" '/^default / {ok=0; t="main"; for(i=1;i<=NF;i++) {if($i=="dev" && $(i+1)==d) ok=1; if($i=="table") t=$(i+1)} if(ok) {print t; exit}}')
                ;;
        esac
    fi
    if [ -z "$DEF_TBL" ]; then
        DEF_TBL=$(ip route show table all 2>/dev/null | awk '/^default / && $0 !~ /dev (MetaTun|tun|dummy)/ {t="main"; for(i=1;i<=NF;i++) if($i=="table") t=$(i+1); print t; exit}')
    fi
    [ -n "$DEF_TBL" ] && ip rule add pref 5000 fwmark "$FWMARK/$FWMARK" lookup "$DEF_TBL" 2>/dev/null || true

    while ip -6 rule del pref 5000 2>/dev/null; do :; done
    DEF_TBL6=$(ip -6 rule show 2>/dev/null | awk '/^31000:/ {for(i=1;i<=NF;i++) if($i=="lookup") {t=$(i+1); if(t!="" && t!="local_network" && t!="dummy0" && t!~"^(MetaTun|tun)") print t; exit}}')
    if [ -z "$DEF_TBL6" ]; then
        _WAN6=$(ip -6 route get 2606:4700:4700::1111 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev") {print $(i+1); exit}}')
        case "$_WAN6" in
            ""|MetaTun|tun*|dummy*) ;;
            *) DEF_TBL6=$(ip -6 route show table all 2>/dev/null | awk -v d="$_WAN6" '/^default / {ok=0; t="main"; for(i=1;i<=NF;i++) {if($i=="dev" && $(i+1)==d) ok=1; if($i=="table") t=$(i+1)} if(ok) {print t; exit}}') ;;
        esac
    fi
    if [ -z "$DEF_TBL6" ]; then
        DEF_TBL6=$(ip -6 route show table all 2>/dev/null | awk '/^default / && $0 !~ /dev (MetaTun|tun|dummy)/ {t="main"; for(i=1;i<=NF;i++) if($i=="table") t=$(i+1); print t; exit}')
    fi
    [ -n "$DEF_TBL6" ] && ip -6 rule add pref 5000 fwmark "$FWMARK/$FWMARK" lookup "$DEF_TBL6" 2>/dev/null || true
}

case "$1" in
    start)
        if command -v settings >/dev/null 2>&1; then
            [ "$(settings get global tether_offload_disabled 2>/dev/null)" = "1" ] || settings put global tether_offload_disabled 1 >/dev/null 2>&1 || true
        fi
        if [ "$Z2_ENABLED" = 1 ]; then
            ipt_apply_one iptables 4 || exit 1
            ipt_apply_one ip6tables 6 || true
        else
            ipt_clear_one iptables
            ipt_clear_one ip6tables
        fi
        dns_guard_start
        ipv6_guard_start
        fwmark_sync
        ;;
    stop)
        ip_rule_del_pref 5000
        while ip -6 rule del pref 5000 2>/dev/null; do :; done
        tether_stop
        dns_guard_stop
        ipt_clear_one iptables
        ipt_clear_one ip6tables
        if command -v settings >/dev/null 2>&1; then
            [ "$(settings get global tether_offload_disabled 2>/dev/null)" = "1" ] && settings put global tether_offload_disabled 0 >/dev/null 2>&1 || true
        fi
        ;;
    tether-start)
        tether_start
        ;;
    tether-stop)
        tether_stop
        ;;
    tether-ensure)
        tether_ensure
        ;;
    z2-stop)
        ipt_clear_one iptables
        ipt_clear_one ip6tables
        ;;
    fwmark-sync)
        fwmark_sync
        ;;
    *)
        echo "Usage: $0 {start|stop|tether-start|tether-stop|tether-ensure|fwmark-sync}"
        exit 1
        ;;
esac
