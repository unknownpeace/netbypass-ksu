#!/system/bin/sh
MODDIR="${0%/*}/.."
CONF="$MODDIR/config/zapret2.conf"
IPT_POST="ZAPRET2_POST"
IPT_PRE="ZAPRET2_PRE"
IPT_WAIT="-w 5"

QNUM=200
FWMARK=0x40000000
TCP_PORTS="80,443"
UDP_PORTS="443"
BYPASS_PRIVATE=1
BYPASS_VPN=1
[ -f "$CONF" ] && . "$CONF"

NETS4="10.0.0.0/8 172.16.0.0/12 192.168.0.0/16 169.254.0.0/16 127.0.0.0/8"
NETS6="fc00::/7 fe80::/10 ::1/128"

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

ipt_apply_one() {
    B="$1"
    FAM="$2"
    command -v "$B" >/dev/null 2>&1 || return 0
    probe_nfq "$B" || { echo "[ERR] $B lacks xt_NFQUEUE"; return 1; }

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

    for p in $(echo "$TCP_PORTS" | tr ',' ' '); do
        [ -n "$p" ] && $T -A "$IPT_POST" -p tcp --dport "$(ipt_port "$p")" $CB_OUT \
            -j NFQUEUE --queue-num "$QNUM" --queue-bypass || return 1
    done
    for p in $(echo "$UDP_PORTS" | tr ',' ' '); do
        [ -n "$p" ] && $T -A "$IPT_POST" -p udp --dport "$(ipt_port "$p")" $CB_OUT \
            -j NFQUEUE --queue-num "$QNUM" --queue-bypass || return 1
    done

    $T -A "$IPT_PRE" -i lo -j RETURN || return 1
    if [ "$BYPASS_PRIVATE" = 1 ]; then
        PRIV="$NETS4"
        [ "$FAM" = 6 ] && PRIV="$NETS6"
        for n in $PRIV; do
            $T -A "$IPT_PRE" -s "$n" -j RETURN || return 1
        done
    fi
    $T -A "$IPT_PRE" -m mark --mark "$FWMARK/$FWMARK" -j RETURN || return 1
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
        ;;
    stop)
        ipt_clear_one iptables
        ipt_clear_one ip6tables
        ;;
    *)
        echo "Usage: $0 {start|stop}"
        exit 1
        ;;
esac
