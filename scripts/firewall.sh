#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}/.." 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR=".."
CONF="$MODDIR/config/zapret2.conf"
. "$MODDIR/scripts/common.sh"

IPT_POST="ZAPRET2_POST"
IPT_PRE="ZAPRET2_PRE"
IPT_OUT="ZAPRET2_OUT"
Z2_BYPASS_MARK="0x08000000"
IPT_TETHER_DNS="MH_TETHER_DNS"
IPT_QUIC="MH_QUIC_REJECT"
IPT_WAIT="-w 5"

QNUM=200
FWMARK=0x40000000
MH_MARK=0x20000000
Z2_PROXY_MARK=0x10000000
TCP_PORTS="80,443"
UDP_PORTS="443"
Z2_ENABLED=1
Z2_VOICE_UDP=0
Z2_QUIC_BLOCK=0
DNS_PORT=10553
[ -f "$CONF" ] && . "$CONF"
if [ "$Z2_VOICE_UDP" = 1 ] && { [ "$UDP_PORTS" = "443" ] || [ "$UDP_PORTS" = "443,19294-19344,50000-65535" ]; }; then
    UDP_PORTS="443,3478-3481,5349,19294-19344,50000-65535"
elif [ "$Z2_VOICE_UDP" = 0 ] && { [ "$UDP_PORTS" = "443,19294-19344,50000-65535" ] || [ "$UDP_PORTS" = "443,3478-3481,5349,19294-19344,50000-65535" ]; }; then
    UDP_PORTS="443"
fi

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
    _cmd="$1"; _parent="$2"; _chain="$3"; _i=0
    while [ "$_i" -lt 16 ] && $_cmd -D "$_parent" -j "$_chain" 2>/dev/null; do
        _i=$((_i + 1))
    done
    $_cmd -F "$_chain" 2>/dev/null || true
    $_cmd -X "$_chain" 2>/dev/null || true
}

probe_mangle_rule() {
    _b="$1"; shift
    _t="$_b $IPT_WAIT -t mangle"
    _pc="Z2_PRB_$$"
    $_t -N "$_pc" 2>/dev/null
    $_t -F "$_pc" 2>/dev/null
    if $_t -A "$_pc" "$@" >/dev/null 2>&1; then
        $_t -F "$_pc" 2>/dev/null
        $_t -X "$_pc" 2>/dev/null
        return 0
    fi
    $_t -F "$_pc" 2>/dev/null
    $_t -X "$_pc" 2>/dev/null
    return 1
}

ipt_clear_one() {
    B="$1"
    command -v "$B" >/dev/null 2>&1 || return 0
    T="$B $IPT_WAIT -t mangle"
    ipt_drop_chain "$T" POSTROUTING "$IPT_POST"
    ipt_drop_chain "$T" PREROUTING "$IPT_PRE"
    ipt_drop_chain "$T" OUTPUT "$IPT_OUT"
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
    ip6tables $IPT_WAIT -A MH_BLOCK6 -m mark --mark "$MH_MARK/$MH_MARK" -j RETURN 2>/dev/null || true
    ip6tables $IPT_WAIT -A MH_BLOCK6 -m mark --mark "$Z2_PROXY_MARK/$Z2_PROXY_MARK" -j RETURN 2>/dev/null || true
    ip6tables $IPT_WAIT -A MH_BLOCK6 -m mark --mark "$FWMARK/$FWMARK" -j RETURN 2>/dev/null || true
    # Block link-local/ULA IPv6 DNS leaks (port 53) before allowing fe80::/10 and fc00::/7
    ip6tables $IPT_WAIT -A MH_BLOCK6 -p udp --dport 53 -j REJECT --reject-with icmp6-adm-prohibited 2>/dev/null || ip6tables $IPT_WAIT -A MH_BLOCK6 -p udp --dport 53 -j DROP 2>/dev/null || true
    ip6tables $IPT_WAIT -A MH_BLOCK6 -p tcp --dport 53 -j REJECT --reject-with icmp6-adm-prohibited 2>/dev/null || ip6tables $IPT_WAIT -A MH_BLOCK6 -p tcp --dport 53 -j DROP 2>/dev/null || true
    ip6tables $IPT_WAIT -A MH_BLOCK6 -d fe80::/10 -j RETURN 2>/dev/null || true
    ip6tables $IPT_WAIT -A MH_BLOCK6 -d fc00::/7 -j RETURN 2>/dev/null || true
    ip6tables $IPT_WAIT -A MH_BLOCK6 -d ff00::/8 -j RETURN 2>/dev/null || true
    ip6tables $IPT_WAIT -A MH_BLOCK6 -j REJECT --reject-with icmp6-adm-prohibited 2>/dev/null || ip6tables $IPT_WAIT -A MH_BLOCK6 -j DROP 2>/dev/null || true
    ip6tables $IPT_WAIT -C OUTPUT -j MH_BLOCK6 2>/dev/null || ip6tables $IPT_WAIT -I OUTPUT -j MH_BLOCK6 2>/dev/null || true
}

dns_guard_stop() {
    ipt_drop_chain "iptables $IPT_WAIT" INPUT MH_DNS_GUARD
    ipt_drop_chain "iptables $IPT_WAIT -t nat" OUTPUT MH_LOCAL_DNS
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

    _nd="iptables $IPT_WAIT -t nat"
    $_nd -N MH_LOCAL_DNS 2>/dev/null || true
    $_nd -F MH_LOCAL_DNS 2>/dev/null || true
    $_nd -A MH_LOCAL_DNS -m mark --mark "$MH_MARK/$MH_MARK" -j RETURN 2>/dev/null || true
    $_nd -A MH_LOCAL_DNS -m mark --mark "$Z2_PROXY_MARK/$Z2_PROXY_MARK" -j RETURN 2>/dev/null || true
    $_nd -A MH_LOCAL_DNS -m mark --mark "$FWMARK/$FWMARK" -j RETURN 2>/dev/null || true
    # Exempt apps excluded from MetaTun so they receive real IPs instead of Fake-IP 198.18.x.x
    for _bu in $(resolve_z2_bypass_uids); do
        [ -n "$_bu" ] && $_nd -A MH_LOCAL_DNS -m owner --uid-owner "$_bu" -j RETURN 2>/dev/null || true
    done
    $_nd -A MH_LOCAL_DNS -d 127.0.0.0/8 -p udp --dport 53 -j REDIRECT --to-ports "$DNS_PORT" 2>/dev/null || true
    $_nd -A MH_LOCAL_DNS -d 127.0.0.0/8 -p tcp --dport 53 -j REDIRECT --to-ports "$DNS_PORT" 2>/dev/null || true
    $_nd -A MH_LOCAL_DNS -o lo -j RETURN 2>/dev/null || true
    $_nd -A MH_LOCAL_DNS -p udp --dport 53 -j REDIRECT --to-ports "$DNS_PORT" 2>/dev/null || true
    $_nd -A MH_LOCAL_DNS -p tcp --dport 53 -j REDIRECT --to-ports "$DNS_PORT" 2>/dev/null || true
    $_nd -C OUTPUT -j MH_LOCAL_DNS 2>/dev/null || $_nd -I OUTPUT -j MH_LOCAL_DNS 2>/dev/null || true
}


quic_reject_stop() {
    for _qb in iptables ip6tables; do
        command -v "$_qb" >/dev/null 2>&1 || continue
        ipt_drop_chain "$_qb $IPT_WAIT" OUTPUT "$IPT_QUIC"
        ipt_drop_chain "$_qb $IPT_WAIT" FORWARD "$IPT_QUIC"
    done
}

quic_reject_one() {
    _qb="$1"; _fam="$2"
    command -v "$_qb" >/dev/null 2>&1 || return 0
    _qt="$_qb $IPT_WAIT"
    ipt_drop_chain "$_qt" OUTPUT "$IPT_QUIC"
    ipt_drop_chain "$_qt" FORWARD "$IPT_QUIC"
    $_qt -N "$IPT_QUIC" 2>/dev/null || return 0
    $_qt -F "$IPT_QUIC" 2>/dev/null || true
    $_qt -A "$IPT_QUIC" -o lo -j RETURN 2>/dev/null || true
    for _iface in tun+ MetaTun dummy+; do
        $_qt -A "$IPT_QUIC" -o "$_iface" -j RETURN 2>/dev/null || true
    done
    _qnets="$NETS4"
    [ "$_fam" = 6 ] && _qnets="$NETS6"
    for _qn in $_qnets; do
        $_qt -A "$IPT_QUIC" -d "$_qn" -j RETURN 2>/dev/null || true
    done
    $_qt -A "$IPT_QUIC" -m mark --mark "$FWMARK/$FWMARK" -j RETURN 2>/dev/null || true
    $_qt -A "$IPT_QUIC" -m mark --mark "$MH_MARK/$MH_MARK" -j RETURN 2>/dev/null || true
    $_qt -A "$IPT_QUIC" -m connmark --mark "$Z2_BYPASS_MARK/$Z2_BYPASS_MARK" -j RETURN 2>/dev/null || true
    if [ "$_fam" = 6 ]; then
        $_qt -A "$IPT_QUIC" -p udp --dport 443 -j REJECT --reject-with icmp6-port-unreachable 2>/dev/null             || $_qt -A "$IPT_QUIC" -p udp --dport 443 -j DROP 2>/dev/null || true
    else
        $_qt -A "$IPT_QUIC" -p udp --dport 443 -j REJECT --reject-with icmp-port-unreachable 2>/dev/null             || $_qt -A "$IPT_QUIC" -p udp --dport 443 -j DROP 2>/dev/null || true
    fi
    $_qt -C OUTPUT -j "$IPT_QUIC" 2>/dev/null || $_qt -I OUTPUT -j "$IPT_QUIC" 2>/dev/null || true
    $_qt -C FORWARD -j "$IPT_QUIC" 2>/dev/null || $_qt -I FORWARD -j "$IPT_QUIC" 2>/dev/null || true
}

quic_reject_start() {
    quic_reject_stop
    [ "${Z2_QUIC_BLOCK:-0}" = 1 ] || return 0
    quic_reject_one iptables 4
    quic_reject_one ip6tables 6
}

tether_add_return_rule() {
    _if="$1"
    _rules_cur="${2:-}"
    _nets=$(ip -4 route show table all dev "$_if" proto kernel scope link 2>/dev/null | awk '$1 ~ /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+\/[0-9]+$/ {if (!seen[$1]++) print $1}')
    for _net in $_nets; do
        if [ -n "$_rules_cur" ] && printf '%s\n' "$_rules_cur" | awk -v net="$_net" '$0 ~ /^5050:/ && $0 !~ /\[detached\]/ {for(i=1;i<=NF;i++) if($i=="to" && $(i+1)==net) {ok=1; exit}} END{exit !ok}'; then
            continue
        fi
        ip rule del pref 5050 to "$_net" 2>/dev/null || true
        ip rule add pref 5050 to "$_net" goto 9010 2>/dev/null \
            || ip rule add pref 5050 to "$_net" lookup "$_if" 2>/dev/null \
            || ip rule add pref 5050 to "$_net" lookup local_network 2>/dev/null \
            || ip rule add pref 5050 to "$_net" lookup main 2>/dev/null || true
    done
}

tether_stop() {
    ip_rule_del_pref 5050
    ip_rule_del_pref 5100
    ip_rule_del_pref 20900
    ipt_drop_chain "iptables $IPT_WAIT" FORWARD MH_TETHER
    ipt_drop_chain "iptables $IPT_WAIT -t mangle" FORWARD MH_TETHER_MSS
    ipt_drop_chain "iptables $IPT_WAIT -t nat" POSTROUTING MH_TETHER_NAT
    ipt_drop_chain "iptables $IPT_WAIT -t nat" PREROUTING "$IPT_TETHER_DNS"
    if command -v ip6tables >/dev/null 2>&1; then
        ipt_drop_chain "ip6tables $IPT_WAIT" FORWARD MH_TETHER6
    fi
}

tether_start() {
    ipv6_guard_start
    has_tether_iface || return 0

    TUN_TBL=""
    _n=0
    while [ "$_n" -lt 16 ]; do
        TUN_TBL=$(ip route show table all 2>/dev/null | awk '/^default .*dev MetaTun/ {for(i=1;i<=NF;i++) if($i=="table") {print $(i+1); exit}}')
        [ -n "$TUN_TBL" ] && break
        _n=$((_n + 1))
        sleep 0.5 2>/dev/null || sleep 1
    done
    [ -n "$TUN_TBL" ] || TUN_TBL=2022

    ip_rule_del_pref 5050
    ip_rule_del_pref 5100
    ip_rule_del_pref 20900
    for p in /sys/class/net/*; do
        [ -e "$p" ] || continue
        _if="${p##*/}"
        case "$_if" in
            ap*|swlan*|softap*|rndis*|ncm*|usb*|eth*|bt-pan|wlan[1-9]*)
                ip rule add pref 5100 iif "$_if" lookup "$TUN_TBL" 2>/dev/null || true
                ip rule add pref 20900 iif "$_if" unreachable 2>/dev/null || true
                tether_add_return_rule "$_if"
                ;;
        esac
    done
    [ -w /proc/sys/net/ipv4/ip_forward ] && echo 1 > /proc/sys/net/ipv4/ip_forward 2>/dev/null || true

    iptables $IPT_WAIT -N MH_TETHER 2>/dev/null || true
    iptables $IPT_WAIT -F MH_TETHER 2>/dev/null || true
    for iface in ap+ swlan+ softap+ wlan1 wlan2 rndis+ ncm+ usb+ eth+ bt-pan; do
        iptables $IPT_WAIT -A MH_TETHER -i "$iface" -o MetaTun -j ACCEPT 2>/dev/null || true
        iptables $IPT_WAIT -A MH_TETHER -i MetaTun -o "$iface" -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT 2>/dev/null \
            || iptables $IPT_WAIT -A MH_TETHER -i MetaTun -o "$iface" -j ACCEPT 2>/dev/null || true
    done
    iptables $IPT_WAIT -C FORWARD -j MH_TETHER 2>/dev/null || iptables $IPT_WAIT -I FORWARD -j MH_TETHER 2>/dev/null || true

    if probe_mangle_rule iptables -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu; then
        _tm="iptables $IPT_WAIT -t mangle"
        $_tm -N MH_TETHER_MSS 2>/dev/null || true
        $_tm -F MH_TETHER_MSS 2>/dev/null || true
        for iface in ap+ swlan+ softap+ wlan1 wlan2 rndis+ ncm+ usb+ eth+ bt-pan; do
            $_tm -A MH_TETHER_MSS -i "$iface" -o MetaTun -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
            $_tm -A MH_TETHER_MSS -i MetaTun -o "$iface" -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu 2>/dev/null || true
        done
        $_tm -C FORWARD -j MH_TETHER_MSS 2>/dev/null || $_tm -I FORWARD -j MH_TETHER_MSS 2>/dev/null || true
    fi

    iptables $IPT_WAIT -t nat -N MH_TETHER_NAT 2>/dev/null || true
    iptables $IPT_WAIT -t nat -F MH_TETHER_NAT 2>/dev/null || true
    # Keep real tethered client sourceIPs visible to Mihomo (MetaTun routes replies via ap0/rndis0 tables)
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
    [ "$(cat /proc/sys/net/ipv4/ip_forward 2>/dev/null)" = "1" ] || { [ -w /proc/sys/net/ipv4/ip_forward ] && echo 1 > /proc/sys/net/ipv4/ip_forward 2>/dev/null || true; }
    if ! iptables $IPT_WAIT -L MH_TETHER -n >/dev/null 2>&1 \
        || ! iptables $IPT_WAIT -t nat -C POSTROUTING -j MH_TETHER_NAT 2>/dev/null \
        || ! iptables $IPT_WAIT -t nat -C PREROUTING -j "$IPT_TETHER_DNS" 2>/dev/null; then
        tether_start
        return 0
    fi
    if command -v ip6tables >/dev/null 2>&1 && ! ip6tables $IPT_WAIT -C FORWARD -j MH_TETHER6 2>/dev/null; then
        tether_start; return 0
    fi
    if ! iptables $IPT_WAIT -t mangle -C FORWARD -j MH_TETHER_MSS 2>/dev/null; then
        if probe_mangle_rule iptables -p tcp --tcp-flags SYN,RST SYN -j TCPMSS --clamp-mss-to-pmtu; then
            tether_start; return 0
        fi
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
                        TUN_TBL=$(ip route show table all 2>/dev/null | awk '/^default .*dev MetaTun/ {for(i=1;i<=NF;i++) if($i=="table") {print $(i+1); exit}}')
                        [ -n "$TUN_TBL" ] || TUN_TBL=2022
                    fi
                    ip rule del pref 5100 iif "$_if" 2>/dev/null || true
                    ip rule add pref 5100 iif "$_if" lookup "$TUN_TBL" 2>/dev/null || true
                    [ -w /proc/sys/net/ipv4/ip_forward ] && echo 1 > /proc/sys/net/ipv4/ip_forward 2>/dev/null || true
                fi
                if ! printf '%s\n' "$_rules" | awk -v iface="$_if" '$0 ~ /^20900:/ && $0 !~ /\[detached\]/ && $0 ~ /unreachable/ {for(i=1;i<=NF;i++) if($i=="iif" && $(i+1)==iface) {ok=1; exit}} END{exit !ok}'; then
                    ip rule del pref 20900 iif "$_if" 2>/dev/null || true
                    ip rule add pref 20900 iif "$_if" unreachable 2>/dev/null || true
                fi
                tether_add_return_rule "$_if" "$_rules"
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
    if [ "${_HAS_Z2_CONNMARK:-0}" = "1" ]; then
        $_t -A "$_chain" -m connmark --mark "$Z2_BYPASS_MARK/$Z2_BYPASS_MARK" -j RETURN 2>/dev/null || true
    fi
    return 0
}

resolve_z2_bypass_uids() {
    _raw_list=""
    if [ "${LOCAL_PROXY_ENABLED:-0}" = "1" ] && [ -n "${LOCAL_PROXY_PKG:-}" ]; then
        _raw_list="$LOCAL_PROXY_PKG"
    fi
    if [ "${APP_FILTER_MODE:-off}" = "exclude" ] && [ -n "${APP_FILTER_LIST:-}" ]; then
        _raw_list="${_raw_list:+$_raw_list,}$APP_FILTER_LIST"
    fi
    [ -n "$(printf '%s' "$_raw_list" | tr -d ',[:space:]')" ] || return 0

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
    if [ -z "$_uid_map" ] && [ -r /data/system/packages.list ]; then
        _uid_map=$(awk '{if ($1 != "" && $2 ~ /^[0-9]+$/) print "0|" $1 "|" $2}' /data/system/packages.list 2>/dev/null)
    fi
    printf '%s
' "$_uid_map" | awk -F'|' -v list="$_raw_list" '
    NF == 3 {
        u = $1; p = $2; id = $3
        by_up[u ":" p] = id
        by_p[p] = (by_p[p] == "" ? id : by_p[p] " " id)
    }
    END {
        n = split(list, arr, ",")
        for (i = 1; i <= n; i++) {
            tok = arr[i]
            gsub(/[[:space:]]/, "", tok)
            if (tok == "") continue
            if (index(tok, ":") > 0) {
                id = (tok in by_up ? by_up[tok] : "")
                if (id != "" && !seen[id]++) print id
            } else if (tok in by_p) {
                m = split(by_p[tok], uids, " ")
                for (j = 1; j <= m; j++) {
                    id = uids[j]
                    if (id != "" && !seen[id]++) print id
                }
            }
        }
    }'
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

    _HAS_Z2_CONNMARK=0
    _bp_uids=$(resolve_z2_bypass_uids)
    if [ -n "$_bp_uids" ]         && probe_mangle_rule "$B" -m owner --uid-owner 0 -j CONNMARK --set-xmark "$Z2_BYPASS_MARK/$Z2_BYPASS_MARK"         && probe_mangle_rule "$B" -m connmark --mark "$Z2_BYPASS_MARK/$Z2_BYPASS_MARK" -j RETURN; then
        _HAS_Z2_CONNMARK=1
        $T -N "$IPT_OUT" 2>/dev/null || true
        $T -F "$IPT_OUT" || return 1
        for _bu in $_bp_uids; do
            $T -A "$IPT_OUT" -m owner --uid-owner "$_bu" -j CONNMARK --set-xmark "$Z2_BYPASS_MARK/$Z2_BYPASS_MARK" 2>/dev/null || true
        done
        $T -C OUTPUT -j "$IPT_OUT" 2>/dev/null || $T -I OUTPUT -j "$IPT_OUT" || return 1
    fi

    $T -N "$IPT_POST" 2>/dev/null || true
    $T -F "$IPT_POST" || return 1
    $T -N "$IPT_PRE" 2>/dev/null || true
    $T -F "$IPT_PRE" || return 1
    $T -C POSTROUTING -j "$IPT_POST" 2>/dev/null || $T -I POSTROUTING -j "$IPT_POST" || return 1
    $T -C PREROUTING -j "$IPT_PRE" 2>/dev/null || $T -I PREROUTING -j "$IPT_PRE" || return 1

    ipt_bypass_rules "$T" "$IPT_POST" -o -d "$FAM" || return 1
    _tcp_ports=$(printf '%s' "$TCP_PORTS" | tr ',' ' ')
    _udp_ports=$(printf '%s' "$UDP_PORTS" | tr ',' ' ')
    for p in $_tcp_ports; do
        [ -n "$p" ] && { $T -A "$IPT_POST" -p tcp --dport "$(ipt_port "$p")" $CB_OUT \
            -j NFQUEUE --queue-num "$QNUM" --queue-bypass || return 1; }
    done
    for p in $_udp_ports; do
        [ "$Z2_QUIC_BLOCK" = 1 ] && [ "$p" = "443" ] && continue
        [ -n "$p" ] && { $T -A "$IPT_POST" -p udp --dport "$(ipt_port "$p")" $CB_OUT \
            -j NFQUEUE --queue-num "$QNUM" --queue-bypass || return 1; }
    done

    ipt_bypass_rules "$T" "$IPT_PRE" -i -s "$FAM" || return 1
    for p in $_tcp_ports; do
        [ -n "$p" ] && { $T -A "$IPT_PRE" -p tcp --sport "$(ipt_port "$p")" $CB_IN \
            -j NFQUEUE --queue-num "$QNUM" --queue-bypass || return 1; }
    done
    return 0
}

fwmark_sync() {
    for _p in 5000 5001 5002 8990 8991 8992 9003; do
        ip_rule_del_pref "$_p"
    done
    if ip rule show 2>/dev/null | grep -q '^9010:'; then
        _tun_tbl=$(ip route show table all 2>/dev/null | awk '/^default .*dev MetaTun/ {for(i=1;i<=NF;i++) if($i=="table") {print $(i+1); exit}}')
        [ -n "$_tun_tbl" ] || _tun_tbl=2022
        ip rule add pref 8990 fwmark "$MH_MARK/$MH_MARK" goto 9010 2>/dev/null || true
        ip rule add pref 8991 fwmark "$Z2_PROXY_MARK/$Z2_PROXY_MARK" goto 9010 2>/dev/null || true
        ip rule add pref 8992 fwmark "$FWMARK/$FWMARK" goto 9010 2>/dev/null || true
        ip rule add pref 9003 from all iif lo lookup "$_tun_tbl" 2>/dev/null || true
    else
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
    fi

    for _p in 5000 5001 5002 8990 8991 8992 9003; do
        while ip -6 rule del pref "$_p" 2>/dev/null; do :; done
    done
    if ip -6 rule show 2>/dev/null | grep -q '^9010:'; then
        ip -6 rule add pref 8990 fwmark "$MH_MARK/$MH_MARK" goto 9010 2>/dev/null || true
        ip -6 rule add pref 8991 fwmark "$Z2_PROXY_MARK/$Z2_PROXY_MARK" goto 9010 2>/dev/null || true
        ip -6 rule add pref 8992 fwmark "$FWMARK/$FWMARK" goto 9010 2>/dev/null || true
    else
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
    fi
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
        quic_reject_start
        dns_guard_start
        ipv6_guard_start
        fwmark_sync
        ;;
    stop)
        for _p in 5000 5001 5002 8990 8991 8992 9003; do
            ip_rule_del_pref "$_p"
            while ip -6 rule del pref "$_p" 2>/dev/null; do :; done
        done
        quic_reject_stop
        tether_stop
        ipv6_guard_stop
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
        quic_reject_stop
        ipt_clear_one iptables
        ipt_clear_one ip6tables
        ;;
    quic-sync)
        quic_reject_start
        ;;
    fwmark-sync)
        fwmark_sync
        ;;
    *)
        echo "Usage: $0 {start|stop|tether-start|tether-stop|tether-ensure|z2-stop|quic-sync|fwmark-sync}"
        exit 1
        ;;
esac
