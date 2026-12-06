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
Z2_DIRECT_MARK=0x10000000
TCP_PORTS="80,443"
UDP_PORTS="443"
BYPASS_PRIVATE=1
BYPASS_VPN=1
DNS_PORT=1053
[ -f "$CONF" ] && . "$CONF"

NETS4="10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 169.254.0.0/16 127.0.0.0/8 224.0.0.0/4 255.255.255.255/32"
NETS6="fc00::/7 fe80::/10 ::1/128 ff00::/8"

ipt_port() { echo "$1" | tr '-' ':'; }

probe_nfq() {
    B="$1"
    T="$B $IPT_WAIT -t mangle"
    $T -N Z2_PROBE 2>/dev/null
    $T -F Z2_PROBE 2>/dev/null
    if $T -A Z2_PROBE -p tcp --dport 1 -j NFQUEUE --queue-num "$QNUM" --queue-bypass >/dev/null 2>&1; then
        $T -F Z2_PROBE 2>/dev/null
        $T -X Z2_PROBE 2>/dev/null
        return 0
    fi
    $T -F Z2_PROBE 2>/dev/null
    $T -X Z2_PROBE 2>/dev/null
    return 1
}

probe_connbytes() {
    B="$1"
    T="$B $IPT_WAIT -t mangle"
    $T -N Z2_PROBE 2>/dev/null
    $T -F Z2_PROBE 2>/dev/null
    if $T -A Z2_PROBE -p tcp -m connbytes --connbytes-dir=original --connbytes-mode=packets --connbytes 1:6 -j RETURN >/dev/null 2>&1; then
        $T -F Z2_PROBE 2>/dev/null
        $T -X Z2_PROBE 2>/dev/null
        return 0
    fi
    $T -F Z2_PROBE 2>/dev/null
    $T -X Z2_PROBE 2>/dev/null
    return 1
}

ipt_clear_one() {
    B="$1"
    command -v "$B" >/dev/null 2>&1 || return 0
    T="$B $IPT_WAIT -t mangle"
    while $T -D POSTROUTING -j "$IPT_POST" 2>/dev/null; do :; done
    while $T -D PREROUTING -j "$IPT_PRE" 2>/dev/null; do :; done
    $T -F "$IPT_POST" 2>/dev/null
    $T -X "$IPT_POST" 2>/dev/null
    $T -F "$IPT_PRE" 2>/dev/null
    $T -X "$IPT_PRE" 2>/dev/null
}

dns_stop() {
    T="iptables $IPT_WAIT -t nat"
    while $T -D OUTPUT -j "$IPT_DNS" 2>/dev/null; do :; done
    while $T -D PREROUTING -j "$IPT_DNS_PRE" 2>/dev/null; do :; done
    $T -F "$IPT_DNS" 2>/dev/null
    $T -X "$IPT_DNS" 2>/dev/null
    $T -F "$IPT_DNS_PRE" 2>/dev/null
    $T -X "$IPT_DNS_PRE" 2>/dev/null
    if command -v ip6tables >/dev/null 2>&1; then
        while ip6tables $IPT_WAIT -D OUTPUT -j Z2_DNS6 2>/dev/null; do :; done
        while ip6tables $IPT_WAIT -D FORWARD -j Z2_DNS6 2>/dev/null; do :; done
        ip6tables $IPT_WAIT -F Z2_DNS6 2>/dev/null
        ip6tables $IPT_WAIT -X Z2_DNS6 2>/dev/null
    fi
}

tether_stop() {
    while ip rule del pref 5100 2>/dev/null; do :; done
    while iptables $IPT_WAIT -D FORWARD -j MH_TETHER 2>/dev/null; do :; done
    iptables $IPT_WAIT -F MH_TETHER 2>/dev/null
    iptables $IPT_WAIT -X MH_TETHER 2>/dev/null
    while iptables $IPT_WAIT -t nat -D POSTROUTING -j MH_TETHER_NAT 2>/dev/null; do :; done
    iptables $IPT_WAIT -t nat -F MH_TETHER_NAT 2>/dev/null
    iptables $IPT_WAIT -t nat -X MH_TETHER_NAT 2>/dev/null
    while iptables $IPT_WAIT -t nat -D PREROUTING -j "$IPT_TETHER_DNS" 2>/dev/null; do :; done
    iptables $IPT_WAIT -t nat -F "$IPT_TETHER_DNS" 2>/dev/null
    iptables $IPT_WAIT -t nat -X "$IPT_TETHER_DNS" 2>/dev/null
    if command -v ip6tables >/dev/null 2>&1; then
        while ip6tables $IPT_WAIT -D FORWARD -j MH_TETHER6 2>/dev/null; do :; done
        ip6tables $IPT_WAIT -F MH_TETHER6 2>/dev/null
        ip6tables $IPT_WAIT -X MH_TETHER6 2>/dev/null
    fi
}

tether_start() {
    tether_stop
    TUN_TBL=""
    _n=0
    while [ "$_n" -lt 16 ]; do
        TUN_TBL=$(ip route show table all 2>/dev/null | awk '/^default dev MetaTun/ {for(i=1;i<=NF;i++) if($i=="table") {print $(i+1); exit}}')
        [ -n "$TUN_TBL" ] && break
        _n=$((_n + 1))
        sleep 0.5 2>/dev/null || sleep 1
    done
    [ -n "$TUN_TBL" ] || TUN_TBL=2022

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
        ip rule add pref 5100 iif "$iface" lookup "$TUN_TBL" 2>/dev/null || true
    done
    [ -w /proc/sys/net/ipv4/ip_forward ] && echo 1 > /proc/sys/net/ipv4/ip_forward 2>/dev/null || true
    iptables $IPT_WAIT -N MH_TETHER 2>/dev/null || true
    iptables $IPT_WAIT -F MH_TETHER 2>/dev/null || true
    iptables $IPT_WAIT -A MH_TETHER -i MetaTun -j ACCEPT 2>/dev/null || true
    iptables $IPT_WAIT -A MH_TETHER -o MetaTun -j ACCEPT 2>/dev/null || true
    iptables $IPT_WAIT -I FORWARD -j MH_TETHER 2>/dev/null || true

    iptables $IPT_WAIT -t nat -N MH_TETHER_NAT 2>/dev/null || true
    iptables $IPT_WAIT -t nat -F MH_TETHER_NAT 2>/dev/null || true
    iptables $IPT_WAIT -t nat -A MH_TETHER_NAT -o MetaTun -j MASQUERADE 2>/dev/null || true
    iptables $IPT_WAIT -t nat -I POSTROUTING -j MH_TETHER_NAT 2>/dev/null || true

    T="iptables $IPT_WAIT -t nat"
    $T -N "$IPT_TETHER_DNS" 2>/dev/null || true
    $T -F "$IPT_TETHER_DNS" 2>/dev/null || true
    for iface in ap+ swlan+ softap+ wlan1 wlan2 rndis+ ncm+ usb+ bt-pan; do
        $T -A "$IPT_TETHER_DNS" -i "$iface" -p udp --dport 53 -j REDIRECT --to-ports "$DNS_PORT" 2>/dev/null || true
        $T -A "$IPT_TETHER_DNS" -i "$iface" -p tcp --dport 53 -j REDIRECT --to-ports "$DNS_PORT" 2>/dev/null || true
    done
    $T -C PREROUTING -j "$IPT_TETHER_DNS" 2>/dev/null || $T -I PREROUTING -j "$IPT_TETHER_DNS" 2>/dev/null || true

    if command -v ip6tables >/dev/null 2>&1; then
        ip6tables $IPT_WAIT -N MH_TETHER6 2>/dev/null || true
        ip6tables $IPT_WAIT -F MH_TETHER6 2>/dev/null || true
        ip6tables $IPT_WAIT -A MH_TETHER6 -p udp --dport 53 -j REJECT 2>/dev/null || true
        ip6tables $IPT_WAIT -A MH_TETHER6 -p tcp --dport 53 -j REJECT 2>/dev/null || true
        ip6tables $IPT_WAIT -I FORWARD -j MH_TETHER6 2>/dev/null || true
    fi
}

dns_start() {
    dns_stop
    T="iptables $IPT_WAIT -t nat"
    $T -N "$IPT_DNS" 2>/dev/null || { dns_stop; return 1; }
    $T -F "$IPT_DNS" || { dns_stop; return 1; }
    $T -A "$IPT_DNS" -d 127.0.0.1 -p udp --dport 53 -j REDIRECT --to-ports "$DNS_PORT" || { dns_stop; return 1; }
    $T -A "$IPT_DNS" -d 127.0.0.1 -p tcp --dport 53 -j REDIRECT --to-ports "$DNS_PORT" || { dns_stop; return 1; }
    $T -A "$IPT_DNS" -m owner --uid-owner 0 -j RETURN || { dns_stop; return 1; }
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
        ip6tables $IPT_WAIT -A Z2_DNS6 -m owner --uid-owner 0 -j RETURN 2>/dev/null || true
        ip6tables $IPT_WAIT -A Z2_DNS6 -p udp --dport 53 -j REJECT 2>/dev/null || true
        ip6tables $IPT_WAIT -A Z2_DNS6 -p tcp --dport 53 -j REJECT 2>/dev/null || true
        ip6tables $IPT_WAIT -I OUTPUT -j Z2_DNS6 2>/dev/null || true
        ip6tables $IPT_WAIT -I FORWARD -j Z2_DNS6 2>/dev/null || true
    fi
}

ipt_apply_one() {
    B="$1"
    FAM="$2"
    command -v "$B" >/dev/null 2>&1 || return 0
    if ! probe_nfq "$B"; then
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
    if probe_connbytes "$B"; then
        CB_OUT="-m connbytes --connbytes-dir=original --connbytes-mode=packets --connbytes 1:6"
        CB_IN="-m connbytes --connbytes-dir=reply --connbytes-mode=packets --connbytes 1:3"
    fi

    $T -N "$IPT_POST" 2>/dev/null || true
    $T -F "$IPT_POST" || return 1
    $T -N "$IPT_PRE" 2>/dev/null || true
    $T -F "$IPT_PRE" || return 1
    $T -C POSTROUTING -j "$IPT_POST" 2>/dev/null || $T -I POSTROUTING -j "$IPT_POST" || return 1
    $T -C PREROUTING -j "$IPT_PRE" 2>/dev/null || $T -I PREROUTING -j "$IPT_PRE" || return 1

    $T -A "$IPT_POST" -o lo -j RETURN || return 1
    if [ "$BYPASS_VPN" = 1 ]; then
        $T -A "$IPT_POST" -o tun+ -j RETURN || return 1
        $T -A "$IPT_POST" -o MetaTun -j RETURN || return 1
        $T -A "$IPT_POST" -o dummy+ -j RETURN || return 1
    fi
    if [ "$BYPASS_PRIVATE" = 1 ]; then
        PRIV="$NETS4"
        [ "$FAM" = 6 ] && PRIV="$NETS6"
        for n in $PRIV; do
            $T -A "$IPT_POST" -d "$n" -j RETURN || return 1
        done
    fi
    $T -A "$IPT_POST" -m mark --mark "$FWMARK/$FWMARK" -j RETURN || return 1
    $T -A "$IPT_POST" -m mark --mark "$MH_MARK/$MH_MARK" -j RETURN || return 1

    for p in $(echo "$TCP_PORTS" | tr ',' ' '); do
        [ -n "$p" ] && $T -A "$IPT_POST" -p tcp --dport "$(ipt_port "$p")" $CB_OUT \
            -j NFQUEUE --queue-num "$QNUM" --queue-bypass || return 1
    done
    for p in $(echo "$UDP_PORTS" | tr ',' ' '); do
        [ -n "$p" ] && $T -A "$IPT_POST" -p udp --dport "$(ipt_port "$p")" $CB_OUT \
            -j NFQUEUE --queue-num "$QNUM" --queue-bypass || return 1
    done

    $T -A "$IPT_PRE" -i lo -j RETURN || return 1
    if [ "$BYPASS_VPN" = 1 ]; then
        $T -A "$IPT_PRE" -i tun+ -j RETURN || return 1
        $T -A "$IPT_PRE" -i MetaTun -j RETURN || return 1
        $T -A "$IPT_PRE" -i dummy+ -j RETURN || return 1
    fi
    if [ "$BYPASS_PRIVATE" = 1 ]; then
        PRIV="$NETS4"
        [ "$FAM" = 6 ] && PRIV="$NETS6"
        for n in $PRIV; do
            $T -A "$IPT_PRE" -s "$n" -j RETURN || return 1
        done
    fi
    $T -A "$IPT_PRE" -m mark --mark "$FWMARK/$FWMARK" -j RETURN || return 1
    $T -A "$IPT_PRE" -m mark --mark "$MH_MARK/$MH_MARK" -j RETURN || return 1
    for p in $(echo "$TCP_PORTS" | tr ',' ' '); do
        [ -n "$p" ] && $T -A "$IPT_PRE" -p tcp --sport "$(ipt_port "$p")" $CB_IN \
            -j NFQUEUE --queue-num "$QNUM" --queue-bypass || return 1
    done
    return 0
}

case "$1" in
    start)
        ipt_apply_one iptables 4 || exit 1
        ipt_apply_one ip6tables 6 || true
        while ip rule del pref 5000 2>/dev/null; do :; done
        while ip rule del pref 5001 2>/dev/null; do :; done
        _WAN_IF=$(ip route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="dev") {print $(i+1); exit}}')
        DEF_TBL=""
        case "$_WAN_IF" in
            ""|MetaTun|tun*|dummy*) ;;
            *)
                DEF_TBL=$(ip route show table all 2>/dev/null | awk -v d="$_WAN_IF" '$0 ~ ("dev " d) && /^default / {t="main"; for(i=1;i<=NF;i++) if($i=="table") t=$(i+1); print t; exit}')
                ;;
        esac
        if [ -z "$DEF_TBL" ]; then
            DEF_TBL=$(ip route show table all 2>/dev/null | awk '/^default / && $0 !~ /dev (MetaTun|tun|dummy)/ {t="main"; for(i=1;i<=NF;i++) if($i=="table") t=$(i+1); print t; exit}')
        fi
        if [ -n "$DEF_TBL" ]; then
            ip rule add pref 5000 fwmark "$FWMARK/$FWMARK" lookup "$DEF_TBL" 2>/dev/null || true
            ip rule add pref 5001 fwmark "$Z2_DIRECT_MARK/$Z2_DIRECT_MARK" lookup "$DEF_TBL" 2>/dev/null || true
        fi
        ;;
    stop)
        while ip rule del pref 5000 2>/dev/null; do :; done
        while ip rule del pref 5001 2>/dev/null; do :; done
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
    tether-stop)
        tether_stop
        ;;
    *)
        echo "Usage: $0 {start|stop|dns-start|dns-stop|tether-start|tether-stop}"
        exit 1
        ;;
esac
