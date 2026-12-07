#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}/.." 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR=".."
CONF="$MODDIR/config/zapret2.conf"
IPT_POST="ZAPRET2_POST"
IPT_PRE="ZAPRET2_PRE"
IPT_DNS="Z2_DNS"
IPT_DNS_PRE="Z2_DNS_PRE"
IPT_TETHER_DNS="MH_TETHER_DNS"
IPT_WAIT="-w 5"

QNUM=200
FWMARK=0x40000000
MH_MARK=0x20000000
TCP_PORTS="80,443"
UDP_PORTS="443"
BYPASS_PRIVATE=1
BYPASS_VPN=1
DNS_PORT=1053
[ -f "$CONF" ] && . "$CONF"

NETS4="10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 169.254.0.0/16 127.0.0.0/8 224.0.0.0/4 255.255.255.255/32"
NETS6="fc00::/7 fe80::/10 ::1/128 ff00::/8"

ipt_port() {
    vk_stop() {
    tether_stop
    for _p in 5010 5011 5012 5013 5020; do
        ip_rule_del_pref "$_p"
    done
    ip route flush table 2023 2>/dev/null || true
    ipt_drop_chain "iptables $IPT_WAIT -t nat" OUTPUT VK_DNS
    ipt_drop_chain "iptables $IPT_WAIT" OUTPUT VK_DOT
}

vk_start() {
    vk_stop
    ip route replace default dev vktun0 table 2023 2>/dev/null || return 1
    ip route replace 198.18.0.0/16 dev vktun0 table 2023 2>/dev/null || true
    ip rule add pref 5010 to 10.0.0.0/8 lookup main 2>/dev/null || true
    ip rule add pref 5011 to 172.16.0.0/12 lookup main 2>/dev/null || true
    ip rule add pref 5012 to 192.168.0.0/16 lookup main 2>/dev/null || true
    ip rule add pref 5013 to 127.0.0.0/8 lookup main 2>/dev/null || true
    ip rule add pref 5020 from all uidrange 10000-99999 lookup 2023 2>/dev/null || return 1
    iptables $IPT_WAIT -t nat -N VK_DNS 2>/dev/null || true
    iptables $IPT_WAIT -t nat -F VK_DNS 2>/dev/null || true
    iptables $IPT_WAIT -t nat -A VK_DNS -m owner --uid-owner 10000-99999 -p udp --dport 53 -j DNAT --to-destination 198.18.0.2:53 2>/dev/null || true
    iptables $IPT_WAIT -t nat -A VK_DNS -m owner --uid-owner 10000-99999 -p tcp --dport 53 -j DNAT --to-destination 198.18.0.2:53 2>/dev/null || true
    iptables $IPT_WAIT -t nat -I OUTPUT 1 -j VK_DNS 2>/dev/null || true
    iptables $IPT_WAIT -N VK_DOT 2>/dev/null || true
    iptables $IPT_WAIT -F VK_DOT 2>/dev/null || true
    iptables $IPT_WAIT -A VK_DOT -m owner --uid-owner 10000-99999 -p tcp --dport 853 -j REJECT 2>/dev/null || true
    iptables $IPT_WAIT -A VK_DOT -m owner --uid-owner 10000-99999 -p udp --dport 443 -j REJECT 2>/dev/null || true
    iptables $IPT_WAIT -I OUTPUT 1 -j VK_DOT 2>/dev/null || true
    tether_apply_tun vktun0 2023 dnat_vk
    return 0
}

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

dns_stop() {
    T="iptables $IPT_WAIT -t nat"
    ipt_drop_chain "$T" OUTPUT "$IPT_DNS"
    ipt_drop_chain "$T" PREROUTING "$IPT_DNS_PRE"
    if command -v ip6tables >/dev/null 2>&1; then
        while ip6tables $IPT_WAIT -D OUTPUT -j Z2_DNS6 2>/dev/null; do :; done
        ipt_drop_chain "ip6tables $IPT_WAIT" FORWARD Z2_DNS6
    fi
}

tether_stop() {
    ip_rule_del_pref 5100
    ipt_drop_chain "iptables $IPT_WAIT" FORWARD MH_TETHER
    ipt_drop_chain "iptables $IPT_WAIT -t nat" POSTROUTING MH_TETHER_NAT
    ipt_drop_chain "iptables $IPT_WAIT -t nat" PREROUTING "$IPT_TETHER_DNS"
    if command -v ip6tables >/dev/null 2>&1; then
        while ip6tables $IPT_WAIT -D OUTPUT -j Z2_DNS6 2>/dev/null; do :; done
        ipt_drop_chain "ip6tables $IPT_WAIT" FORWARD MH_TETHER6
        ipt_drop_chain "ip6tables $IPT_WAIT" FORWARD Z2_DNS6
    fi
}

tether_apply_tun() {
    _tdev="$1"
    _ttbl="$2"
    _dnsmode="$3"
    tether_stop

    TETHER_IFACES="ap0 ap1 swlan0 swlan1 softap0 wlan1 wlan2 rndis0 rndis1 ncm0 usb0 bt-pan"
    for p in /sys/class/net/*; do
        [ -e "$p" ] || continue
        _if="${p##*/}"
        case "$_if" in
            ap*|swlan*|softap*|rndis*|ncm*|usb*|bt-pan)
                case " $TETHER_IFACES " in
                    *" $_if "*) ;;
                    *) TETHER_IFACES="$TETHER_IFACES $_if" ;;
                esac
                ;;
        esac
    done
    for iface in $TETHER_IFACES; do
        ip rule add pref 5100 iif "$iface" lookup "$_ttbl" 2>/dev/null || true
    done
    [ -w /proc/sys/net/ipv4/ip_forward ] && echo 1 > /proc/sys/net/ipv4/ip_forward 2>/dev/null || true

    iptables $IPT_WAIT -N MH_TETHER 2>/dev/null || true
    iptables $IPT_WAIT -F MH_TETHER 2>/dev/null || true
    if [ "$_dnsmode" = "dnat_vk" ]; then
        for iface in ap+ swlan+ softap+ wlan1 wlan2 rndis+ ncm+ usb+ bt-pan; do
            iptables $IPT_WAIT -A MH_TETHER -i "$iface" -p udp --dport 443 -j REJECT 2>/dev/null || true
        done
    fi
    iptables $IPT_WAIT -A MH_TETHER -i "$_tdev" -j ACCEPT 2>/dev/null || true
    iptables $IPT_WAIT -A MH_TETHER -o "$_tdev" -j ACCEPT 2>/dev/null || true
    iptables $IPT_WAIT -I FORWARD -j MH_TETHER 2>/dev/null || true

    iptables $IPT_WAIT -t nat -N MH_TETHER_NAT 2>/dev/null || true
    iptables $IPT_WAIT -t nat -F MH_TETHER_NAT 2>/dev/null || true
    iptables $IPT_WAIT -t nat -A MH_TETHER_NAT -o "$_tdev" -j MASQUERADE 2>/dev/null || true
    iptables $IPT_WAIT -t nat -I POSTROUTING -j MH_TETHER_NAT 2>/dev/null || true

    T="iptables $IPT_WAIT -t nat"
    $T -N "$IPT_TETHER_DNS" 2>/dev/null || true
    $T -F "$IPT_TETHER_DNS" 2>/dev/null || true
    for iface in ap+ swlan+ softap+ wlan1 wlan2 rndis+ ncm+ usb+ bt-pan; do
        if [ "$_dnsmode" = "dnat_vk" ]; then
            $T -A "$IPT_TETHER_DNS" -i "$iface" -p udp --dport 53 -j DNAT --to-destination 198.18.0.2:53 2>/dev/null || true
            $T -A "$IPT_TETHER_DNS" -i "$iface" -p tcp --dport 53 -j DNAT --to-destination 198.18.0.2:53 2>/dev/null || true
        else
            $T -A "$IPT_TETHER_DNS" -i "$iface" -p udp --dport 53 -j REDIRECT --to-ports "$DNS_PORT" 2>/dev/null || true
            $T -A "$IPT_TETHER_DNS" -i "$iface" -p tcp --dport 53 -j REDIRECT --to-ports "$DNS_PORT" 2>/dev/null || true
        fi
    done
    $T -C PREROUTING -j "$IPT_TETHER_DNS" 2>/dev/null || $T -I PREROUTING -j "$IPT_TETHER_DNS" 2>/dev/null || true

    if command -v ip6tables >/dev/null 2>&1; then
        ip6tables $IPT_WAIT -N MH_TETHER6 2>/dev/null || true
        ip6tables $IPT_WAIT -F MH_TETHER6 2>/dev/null || true
        for iface in ap+ swlan+ softap+ wlan1 wlan2 rndis+ ncm+ usb+ bt-pan; do
            ip6tables $IPT_WAIT -A MH_TETHER6 -i "$iface" -j DROP 2>/dev/null || true
        done
        ip6tables $IPT_WAIT -I FORWARD -j MH_TETHER6 2>/dev/null || true

        ip6tables $IPT_WAIT -N Z2_DNS6 2>/dev/null || true
        ip6tables $IPT_WAIT -F Z2_DNS6 2>/dev/null || true
        ip6tables $IPT_WAIT -A Z2_DNS6 -m mark --mark "$MH_MARK/$MH_MARK" -j RETURN 2>/dev/null || true
        ip6tables $IPT_WAIT -A Z2_DNS6 -p udp --dport 53 -j REJECT 2>/dev/null || true
        ip6tables $IPT_WAIT -A Z2_DNS6 -p tcp --dport 53 -j REJECT 2>/dev/null || true
        while ip6tables $IPT_WAIT -D OUTPUT -j Z2_DNS6 2>/dev/null; do :; done
        ip6tables $IPT_WAIT -I OUTPUT -j Z2_DNS6 2>/dev/null || true
    fi
}

tether_start() {
    TUN_TBL=""
    _n=0
    while [ "$_n" -lt 16 ]; do
        TUN_TBL=$(ip route show table all 2>/dev/null | awk '/^default dev MetaTun/ {for(i=1;i<=NF;i++) if($i=="table") {print $(i+1); exit}}')
        [ -n "$TUN_TBL" ] && break
        _n=$((_n + 1))
        sleep 0.5 2>/dev/null || sleep 1
    done
    [ -n "$TUN_TBL" ] || TUN_TBL=2022
    tether_apply_tun MetaTun "$TUN_TBL" redirect
}

dns_start() {
    dns_stop
    T="iptables $IPT_WAIT -t nat"
    $T -N "$IPT_DNS" 2>/dev/null || { dns_stop; return 1; }
    $T -F "$IPT_DNS" || { dns_stop; return 1; }
    $T -A "$IPT_DNS" -d 127.0.0.1 -p udp --dport 53 -j REDIRECT --to-ports "$DNS_PORT" || { dns_stop; return 1; }
    $T -A "$IPT_DNS" -d 127.0.0.1 -p tcp --dport 53 -j REDIRECT --to-ports "$DNS_PORT" || { dns_stop; return 1; }
    $T -A "$IPT_DNS" -m mark --mark "$MH_MARK/$MH_MARK" -j RETURN || { dns_stop; return 1; }
    $T -A "$IPT_DNS" -p udp --dport 53 -j REDIRECT --to-ports "$DNS_PORT" || { dns_stop; return 1; }
    $T -A "$IPT_DNS" -p tcp --dport 53 -j REDIRECT --to-ports "$DNS_PORT" || { dns_stop; return 1; }
    $T -I OUTPUT -j "$IPT_DNS" || { dns_stop; return 1; }

    $T -N "$IPT_DNS_PRE" 2>/dev/null || { dns_stop; return 1; }
    $T -F "$IPT_DNS_PRE" || { dns_stop; return 1; }
    $T -A "$IPT_DNS_PRE" -p udp --dport 53 -j REDIRECT --to-ports "$DNS_PORT" || { dns_stop; return 1; }
    $T -A "$IPT_DNS_PRE" -p tcp --dport 53 -j REDIRECT --to-ports "$DNS_PORT" || { dns_stop; return 1; }
    $T -I PREROUTING -j "$IPT_DNS_PRE" || { dns_stop; return 1; }

    if command -v ip6tables >/dev/null 2>&1; then
        ip6tables $IPT_WAIT -N Z2_DNS6 2>/dev/null || true
        ip6tables $IPT_WAIT -F Z2_DNS6 2>/dev/null || true
        ip6tables $IPT_WAIT -A Z2_DNS6 -m mark --mark "$MH_MARK/$MH_MARK" -j RETURN 2>/dev/null || true
        ip6tables $IPT_WAIT -A Z2_DNS6 -p udp --dport 53 -j REJECT 2>/dev/null || true
        ip6tables $IPT_WAIT -A Z2_DNS6 -p tcp --dport 53 -j REJECT 2>/dev/null || true
        ip6tables $IPT_WAIT -I OUTPUT -j Z2_DNS6 2>/dev/null || true
        ip6tables $IPT_WAIT -I FORWARD -j Z2_DNS6 2>/dev/null || true
    fi
}

ipt_bypass_rules() {
    _t="$1"; _chain="$2"; _if_flag="$3"; _ip_flag="$4"; _fam="$5"
    $_t -A "$_chain" "$_if_flag" lo -j RETURN || return 1
    if [ "$BYPASS_VPN" = 1 ]; then
        for _iface in tun+ MetaTun dummy+; do
            $_t -A "$_chain" "$_if_flag" "$_iface" -j RETURN || return 1
        done
    fi
    if [ "$BYPASS_PRIVATE" = 1 ]; then
        _priv="$NETS4"
        [ "$_fam" = 6 ] && _priv="$NETS6"
        for _n in $_priv; do
            $_t -A "$_chain" "$_ip_flag" "$_n" -j RETURN || return 1
        done
    fi
    $_t -A "$_chain" -m mark --mark "$FWMARK/$FWMARK" -j RETURN || return 1
    $_t -A "$_chain" -m mark --mark "$MH_MARK/$MH_MARK" -j RETURN || return 1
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
            echo "[ERR] Ядро не поддерживает xt_NFQUEUE ($B) — Zapret2/Гибрид невозможны на этом ядре"
        fi
        return 1
    fi

    T="$B $IPT_WAIT -t mangle"
    ipt_clear_one "$B"

    CB_OUT=""
    CB_IN=""
    if probe_mangle_rule "$B" -p tcp -m connbytes --connbytes-dir=original --connbytes-mode=packets --connbytes 1:6 -j RETURN; then
        CB_OUT="-m connbytes --connbytes-dir=original --connbytes-mode=packets --connbytes 1:6"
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

vk_stop() {
    tether_stop
    for _p in 5010 5011 5012 5013 5020; do
        ip_rule_del_pref "$_p"
    done
    ip route flush table 2023 2>/dev/null || true
    ipt_drop_chain "iptables $IPT_WAIT -t nat" OUTPUT VK_DNS
    ipt_drop_chain "iptables $IPT_WAIT" OUTPUT VK_DOT
}

vk_start() {
    vk_stop
    ip route replace default dev vktun0 table 2023 2>/dev/null || return 1
    ip route replace 198.18.0.0/16 dev vktun0 table 2023 2>/dev/null || true
    ip rule add pref 5010 to 10.0.0.0/8 lookup main 2>/dev/null || true
    ip rule add pref 5011 to 172.16.0.0/12 lookup main 2>/dev/null || true
    ip rule add pref 5012 to 192.168.0.0/16 lookup main 2>/dev/null || true
    ip rule add pref 5013 to 127.0.0.0/8 lookup main 2>/dev/null || true
    ip rule add pref 5020 from all uidrange 10000-99999 lookup 2023 2>/dev/null || return 1
    iptables $IPT_WAIT -t nat -N VK_DNS 2>/dev/null || true
    iptables $IPT_WAIT -t nat -F VK_DNS 2>/dev/null || true
    iptables $IPT_WAIT -t nat -A VK_DNS -m owner --uid-owner 10000-99999 -p udp --dport 53 -j DNAT --to-destination 198.18.0.2:53 2>/dev/null || true
    iptables $IPT_WAIT -t nat -A VK_DNS -m owner --uid-owner 10000-99999 -p tcp --dport 53 -j DNAT --to-destination 198.18.0.2:53 2>/dev/null || true
    iptables $IPT_WAIT -t nat -I OUTPUT 1 -j VK_DNS 2>/dev/null || true
    iptables $IPT_WAIT -N VK_DOT 2>/dev/null || true
    iptables $IPT_WAIT -F VK_DOT 2>/dev/null || true
    iptables $IPT_WAIT -A VK_DOT -m owner --uid-owner 10000-99999 -p tcp --dport 853 -j REJECT 2>/dev/null || true
    iptables $IPT_WAIT -A VK_DOT -m owner --uid-owner 10000-99999 -p udp --dport 443 -j REJECT 2>/dev/null || true
    iptables $IPT_WAIT -I OUTPUT 1 -j VK_DOT 2>/dev/null || true
    tether_apply_tun vktun0 2023 dnat_vk
    return 0
}

case "$1" in
    start)
        ipt_apply_one iptables 4 || exit 1
        ipt_apply_one ip6tables 6 || true
        ip_rule_del_pref 5000
        _WAN_IF=$(ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev") {print $(i+1); exit}}')
        DEF_TBL=""
        case "$_WAN_IF" in
            ""|MetaTun|tun*|dummy*) ;;
            *)
                DEF_TBL=$(ip route show table all 2>/dev/null | awk -v d="$_WAN_IF" '/^default / {ok=0; t="main"; for(i=1;i<=NF;i++) {if($i=="dev" && $(i+1)==d) ok=1; if($i=="table") t=$(i+1)} if(ok) {print t; exit}}')
                ;;
        esac
        if [ -z "$DEF_TBL" ]; then
            DEF_TBL=$(ip route show table all 2>/dev/null | awk '/^default / && $0 !~ /dev (MetaTun|tun|dummy)/ {t="main"; for(i=1;i<=NF;i++) if($i=="table") t=$(i+1); print t; exit}')
        fi
        [ -n "$DEF_TBL" ] && ip rule add pref 5000 fwmark "$FWMARK/$FWMARK" lookup "$DEF_TBL" 2>/dev/null || true
        ;;
    stop)
        ip_rule_del_pref 5000
        tether_stop
        ipt_clear_one iptables
        ipt_clear_one ip6tables
        dns_stop
        ;;
    dns-start)
        dns_start || exit 1
        ;;
    dns-stop)
        dns_stop
        ;;
    tether-start)
        tether_start
        ;;
    tether-start-vk)
        tether_apply_tun vktun0 2023 dnat_vk
        ;;
    tether-stop)
        tether_stop
        ;;
    vk-start)
        vk_start || exit 1
        ;;
    vk-stop)
        vk_stop
        ;;
    *)
        echo "Usage: $0 {start|stop|dns-start|dns-stop|tether-start|tether-stop|vk-start|vk-stop}"
        exit 1
        ;;
esac
