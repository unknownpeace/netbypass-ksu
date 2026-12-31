#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}/.." 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR=".."
Z2_DIR="$MODDIR/zapret2"
CONF="$MODDIR/config/zapret2.conf"
ACT="$MODDIR/action.sh"

. "$MODDIR/scripts/common.sh"
CURL_BIN=""
if [ -x "$MODDIR/bin/curl" ]; then
    CURL_BIN="$MODDIR/bin/curl"
elif command -v curl >/dev/null 2>&1; then
    CURL_BIN="$(command -v curl)"
fi
BB=$(find_busybox || true)
if [ -z "$CURL_BIN" ] && [ -z "$BB" ]; then
    echo "[ERR] Не найден ни curl, ни busybox для HTTP-проверок!"
    exit 1
fi

MODE="quick"
AUTO_APPLY=0
RESUME=0
CATS="yt,dc,cf,he"
CUSTOM_DOMAINS=""
TIMEOUT_SEC=3

while [ $# -gt 0 ]; do
    case "$1" in
        --all) MODE="all" ;;
        --quick) MODE="quick" ;;
        --auto) AUTO_APPLY=1 ;;
        --resume) RESUME=1 ;;
        --timeout=*) TIMEOUT_SEC="${1#--timeout=}" ;;
        --timeout) [ $# -ge 2 ] && { shift; TIMEOUT_SEC="$1"; } ;;
        --targets=*) CATS="${1#--targets=}" ;;
        --targets) [ $# -ge 2 ] && { shift; CATS="$1"; } ;;
        --domain=*) CUSTOM_DOMAINS="$CUSTOM_DOMAINS ${1#--domain=}" ;;
        --domain) [ $# -ge 2 ] && { shift; CUSTOM_DOMAINS="$CUSTOM_DOMAINS $1"; } ;;
        --domains=*) CUSTOM_DOMAINS="$CUSTOM_DOMAINS ${1#--domains=}" ;;
        --domains) [ $# -ge 2 ] && { shift; CUSTOM_DOMAINS="$CUSTOM_DOMAINS $1"; } ;;
    esac
    shift
done

case "$TIMEOUT_SEC" in
    [2-8]) ;;
    *) TIMEOUT_SEC=3 ;;
esac

TARGETS=""
add_target() { TARGETS="${TARGETS}${1}=${2}
"; }

DOM_CONF="$MODDIR/config/test_domains.conf"
if [ "$CATS" = "all" ] && [ -s "$DOM_CONF" ]; then
    while IFS='|' read -r _cat _lbl _url; do
        case "$_cat" in ''|'#'*) continue ;; esac
        [ -n "$_lbl" ] && [ -n "$_url" ] && add_target "$_lbl" "$_url"
    done < "$DOM_CONF"
else
    _old_ifs="$IFS"; IFS=","
    for c in $CATS; do
        IFS="$_old_ifs"
        [ -n "$c" ] || continue
        if [ -s "$DOM_CONF" ] && grep -q "^${c}|" "$DOM_CONF" 2>/dev/null; then
            while IFS='|' read -r _cat _lbl _url; do
                [ "$_cat" = "$c" ] && [ -n "$_lbl" ] && [ -n "$_url" ] && add_target "$_lbl" "$_url"
            done < "$DOM_CONF"
        fi
    done
    IFS="$_old_ifs"
fi

for d in $(printf '%s' "$CUSTOM_DOMAINS" | tr ',;' '  '); do
    d=$(printf '%s' "$d" | sed -e 's|^https\?://||' -e 's|/.*$||' -e 's|:.*$||' -e 's/[^a-zA-Z0-9.-]//g')
    [ -n "$d" ] && add_target "$d" "https://$d/"
done

[ -n "$TARGETS" ] || { add_target "YT" "https://www.youtube.com/generate_204"; add_target "DC" "https://discord.com/api/v10/gateway"; }

MAX_SCORE=$(printf '%s' "$TARGETS" | grep -c '=')
mkdir -p "$RUN_DIR"
echo "$$" > "$TEST_PID"

ORIG_ENGINE=none
ENGINE_MODE=none
ORIG_ACTIVE="general ALT2.txt"
ORIG_WIFI="general ALT2.txt"
ORIG_MOBILE="general ALT.txt"
ORIG_AUTO_NET=1
[ -f "$CONF" ] && . "$CONF"
ORIG_ENGINE="$ENGINE_MODE"
ORIG_ACTIVE="$ACTIVE_PRESET"
ORIG_WIFI="$WIFI_PRESET"
ORIG_MOBILE="$MOBILE_PRESET"
ORIG_AUTO_NET="$AUTO_NET"

RESULTS=""
FINISHED_ALL=0
FINALIZED=0
APPLIED_BEST=0

# Isolated tunnel-bypass benchmark mode (keeps Mihomo + main nfqws2 running!)
BYPASS_MODE=0
BENCH_UID=9998
BENCH_GID=3003
BENCH_QNUM=201
BENCH_PREF=8989
BENCH_CURL="/data/local/tmp/.nb_bench_curl"
if [ "$ORIG_ENGINE" != "none" ] && [ -n "$CURL_BIN" ] && [ -n "$BB" ] && "$BB" setuidgid "${BENCH_UID}:${BENCH_GID}" true 2>/dev/null; then
    BYPASS_MODE=1
fi

bypass_setup() {
    cp "$CURL_BIN" "$BENCH_CURL" || return 1
    chmod 0755 "$BENCH_CURL" || return 1
    ip rule del pref "$BENCH_PREF" uidrange "${BENCH_UID}-${BENCH_UID}" goto 9010 2>/dev/null || true
    ip rule add pref "$BENCH_PREF" uidrange "${BENCH_UID}-${BENCH_UID}" goto 9010 || return 1
    iptables -w 5 -t mangle -D OUTPUT -m owner --uid-owner "$BENCH_UID" -p tcp --dport 443 -j NFQUEUE --queue-num "$BENCH_QNUM" --queue-bypass 2>/dev/null || true
    iptables -w 5 -t mangle -D OUTPUT -m owner --uid-owner "$BENCH_UID" -p udp --dport 443 -j NFQUEUE --queue-num "$BENCH_QNUM" --queue-bypass 2>/dev/null || true
    iptables -w 5 -t mangle -D ZAPRET2_POST -m owner --uid-owner "$BENCH_UID" -j RETURN 2>/dev/null || true
    iptables -w 5 -t mangle -I ZAPRET2_POST 1 -m owner --uid-owner "$BENCH_UID" -j RETURN 2>/dev/null || true
    iptables -w 5 -t mangle -I OUTPUT 1 -m owner --uid-owner "$BENCH_UID" -p tcp --dport 443 -j NFQUEUE --queue-num "$BENCH_QNUM" --queue-bypass || return 1
    iptables -w 5 -t mangle -I OUTPUT 1 -m owner --uid-owner "$BENCH_UID" -p udp --dport 443 -j NFQUEUE --queue-num "$BENCH_QNUM" --queue-bypass || true
    echo "$$" > "$TEST_BYPASS" || return 1
    return 0
}

bypass_teardown() {
    sh "$ACT" bench-z2-stop >/dev/null 2>&1 || true
    iptables -w 5 -t mangle -D OUTPUT -m owner --uid-owner "$BENCH_UID" -p tcp --dport 443 -j NFQUEUE --queue-num "$BENCH_QNUM" --queue-bypass 2>/dev/null || true
    iptables -w 5 -t mangle -D OUTPUT -m owner --uid-owner "$BENCH_UID" -p udp --dport 443 -j NFQUEUE --queue-num "$BENCH_QNUM" --queue-bypass 2>/dev/null || true
    iptables -w 5 -t mangle -D ZAPRET2_POST -m owner --uid-owner "$BENCH_UID" -j RETURN 2>/dev/null || true
    ip rule del pref "$BENCH_PREF" uidrange "${BENCH_UID}-${BENCH_UID}" goto 9010 2>/dev/null || true
    [ "$(cat "$TEST_BYPASS" 2>/dev/null)" = "$$" ] && rm -f "$TEST_BYPASS"
    rm -f "$BENCH_CURL"
}

finalize_results() {
    [ "$FINALIZED" = 1 ] && return 0
    FINALIZED=1
    [ -n "$RESULTS" ] || return 0

    BEST_LINE=$(printf '%s' "$RESULTS" | grep -v '^$' | sort -t'|' -k1,1nr -k2,2n | head -n 1)
    BEST_SCORE=$(printf '%s' "$BEST_LINE" | cut -d'|' -f1)
    BEST_MS=$(printf '%s' "$BEST_LINE" | cut -d'|' -f2)
    BEST_NAME=$(printf '%s' "$BEST_LINE" | cut -d'|' -f3-)

    echo ""
    echo "=== Top 3 ==="
    printf '%s' "$RESULTS" | grep -v '^$' | sort -t'|' -k1,1nr -k2,2n | head -n 3 | while IFS='|' read -r s ms n; do
        echo "  [$s/$MAX_SCORE | ${ms}ms] $n"
    done

    if [ -n "$BEST_NAME" ] && [ "${BEST_SCORE:-0}" -gt 0 ]; then
        echo "Best: $BEST_NAME ($BEST_SCORE/$MAX_SCORE, ${BEST_MS}ms)"
        if [ "$AUTO_APPLY" = 1 ] && [ "$FINISHED_ALL" = 1 ]; then
            if wifi_active; then
                sh "$ACT" netpreset-quiet wifi "$BEST_NAME" >/dev/null 2>&1 || true
            else
                sh "$ACT" netpreset-quiet mobile "$BEST_NAME" >/dev/null 2>&1 || true
            fi
            sh "$ACT" preset-quiet "$BEST_NAME" >/dev/null 2>&1 || true
            APPLIED_BEST=1
            echo "[AUTO] Applied fastest preset: $BEST_NAME"
        fi
    else
        echo "[WARN] No tested preset passed checks on current network."
    fi
    echo "=== TEST FINISHED ==="
}

cleanup() {
    finalize_results
    if [ "$BYPASS_MODE" = 1 ]; then
        bypass_teardown
    else
        if [ "$APPLIED_BEST" = 0 ]; then
            sh "$ACT" netpreset-quiet wifi "$ORIG_WIFI" >/dev/null 2>&1 || true
            sh "$ACT" netpreset-quiet mobile "$ORIG_MOBILE" >/dev/null 2>&1 || true
            sh "$ACT" preset-quiet "$ORIG_ACTIVE" >/dev/null 2>&1 || true
        fi
        if [ "$ORIG_ENGINE" != "none" ]; then
            sh "$ACT" start >/dev/null 2>&1 || true
        else
            sh "$ACT" stop >/dev/null 2>&1 || true
        fi
    fi
    for _wp in $(ps -ef 2>/dev/null | awk -v p="$$" '$3 == p && (/busybox wget/ || /curl -sS/ || /\.nb_bench_curl/) && !/awk/ {print $2}'); do kill -9 "$_wp" 2>/dev/null; done
    rm -f "$RUN_DIR"/wget.tmp.* "$RUN_DIR"/wbody.* "$RUN_DIR"/chk_*.* "$RUN_DIR"/resume_done.$$ 2>/dev/null
    [ "$(cat "$TEST_PID" 2>/dev/null)" = "$$" ] && rm -f "$TEST_PID"
}
trap 'cleanup' EXIT
trap 'exit 0' INT TERM

QUICK_LIST="
general ALT9 1.9.5 (game filter).txt
general ALT2 + syndata.txt
general FAKE TLS AUTO.txt
general FAKE TLS AUTO v2.txt
general FAKE TLS AUTO ALT.txt
general SIMPLE FAKE.txt
general SIMPLE FAKE ALT.txt
general ALT.txt
general ALT2.txt
general ALT5.txt
general ALT10.txt
general ALT11.txt
ALL TCP & UDP multisplit_sni.txt
Default.txt
Ростелеком.txt
"

PRESETS_LIST="$QUICK_LIST"
if [ "$MODE" = "all" ]; then
    PRESETS_LIST=$({
        [ -d "$CUSTOM_PRESETS_DIR" ] && ls -1 "$CUSTOM_PRESETS_DIR" 2>/dev/null
        ls -1 "$Z2_DIR/presets" 2>/dev/null
    } | grep '\.txt$' | sort -u | while IFS= read -r _pn; do
        case "$_pn" in
            *" (game filter).txt")
                _base="${_pn% (game filter).txt}.txt"
                [ -f "$Z2_DIR/presets/$_base" ] && continue
                ;;
        esac
        printf '%s\n' "$_pn"
    done)
fi

TOTAL=0
OLD_IFS="$IFS"
IFS='
'
for p in $PRESETS_LIST; do
    [ -n "$p" ] && find_preset_file "$p" >/dev/null 2>&1 && TOTAL=$((TOTAL + 1))
done
IFS="$OLD_IFS"

now_ms() {
    if [ -r /proc/uptime ]; then
        awk '{printf "%.0f", $1*1000}' /proc/uptime 2>/dev/null && return 0
    fi
    echo $(($(date +%s) * 1000))
}

curl_ms() {
    awk -v t="${1:-0}" 'BEGIN { printf "%.0f", (t+0)*1000 }' 2>/dev/null || printf '0'
}

curl_fail_tag() {
    _c_rc="$1"; _c_val="$2"; _c_32k="$3"; _c_ms="$4"
    _sfx=""
    [ -n "$_c_ms" ] && [ "$_c_ms" != "0" ] && _sfx=":${_c_ms}ms"
    case "$_c_rc" in
        28) printf 'FAIL(TMO%s)' "$_sfx" ;;
        35|51|58|59|60|77|83|90|91) printf 'FAIL(TLS%s)' "$_sfx" ;;
        52|55|56) printf 'FAIL(RST%s)' "$_sfx" ;;
        6) printf 'FAIL(DNS%s)' "$_sfx" ;;
        7) printf 'FAIL(CON%s)' "$_sfx" ;;
        0)
            if [ "$_c_32k" = 1 ]; then
                printf 'FAIL(SZ%s%s)' "${_c_val:-0}" "$_sfx"
            else
                printf 'FAIL(HTTP%s%s)' "${_c_val:-000}" "$_sfx"
            fi
            ;;
        *) printf 'FAIL(E%s%s)' "$_c_rc" "$_sfx" ;;
    esac
}

check_url() {
    URL="$1"; _tag="$2"
    _need_32k=0
    case "$URL" in *__down?bytes=32768*) _need_32k=1 ;; esac
    if [ "$BYPASS_MODE" = 1 ] && [ -x "$BENCH_CURL" ]; then
        if [ "$_need_32k" = 1 ]; then
            _raw=$("$BB" setuidgid "${BENCH_UID}:${BENCH_GID}" "$BENCH_CURL" --doh-url https://dns.google/dns-query --resolve dns.google:443:8.8.8.8 -sS -o /dev/null -w "%{size_download}:%{time_total}" --connect-timeout 2 --max-time "$TIMEOUT_SEC" "$URL" 2>/dev/null)
            _rc=$?
            _sz="${_raw%%:*}"; _tm="${_raw#*:}"
            _ms=$(curl_ms "$_tm")
            if [ "$_rc" -eq 0 ] && [ "${_sz:-0}" -ge 20480 ]; then
                printf 'OK(32K:%sms)' "$_ms"
                return 0
            fi
            curl_fail_tag "$_rc" "$_sz" 1 "$_ms"
            return 1
        fi
        _raw=$("$BB" setuidgid "${BENCH_UID}:${BENCH_GID}" "$BENCH_CURL" --doh-url https://dns.google/dns-query --resolve dns.google:443:8.8.8.8 -sS -o /dev/null -w "%{http_code}:%{time_total}" --connect-timeout 2 --max-time "$TIMEOUT_SEC" "$URL" 2>/dev/null)
        _rc=$?
        _code="${_raw%%:*}"; _tm="${_raw#*:}"
        _ms=$(curl_ms "$_tm")
        case "$_code" in 200|204|301|302|303|307|308|400|403|404|405) printf 'OK(%s:%sms)' "$_code" "$_ms"; return 0 ;; esac
        curl_fail_tag "$_rc" "$_code" 0 "$_ms"
        return 1
    fi
    if [ -n "$CURL_BIN" ]; then
        if [ "$_need_32k" = 1 ]; then
            _raw=$("$CURL_BIN" --doh-url https://dns.google/dns-query --resolve dns.google:443:8.8.8.8 -sS -o /dev/null -w "%{size_download}:%{time_total}" --connect-timeout 2 --max-time "$TIMEOUT_SEC" "$URL" 2>/dev/null)
            _rc=$?
            _sz="${_raw%%:*}"; _tm="${_raw#*:}"; _ms=$(curl_ms "$_tm")
            if [ "$_rc" -eq 0 ] && [ "${_sz:-0}" -ge 20480 ]; then
                printf 'OK(32K:%sms)' "$_ms"
                return 0
            fi
            _raw=$("$CURL_BIN" -sS -o /dev/null -w "%{size_download}:%{time_total}" --connect-timeout 2 --max-time "$TIMEOUT_SEC" "$URL" 2>/dev/null)
            _rc=$?
            _sz="${_raw%%:*}"; _tm="${_raw#*:}"; _ms=$(curl_ms "$_tm")
            if [ "$_rc" -eq 0 ] && [ "${_sz:-0}" -ge 20480 ]; then
                printf 'OK(32K:%sms)' "$_ms"
                return 0
            fi
            curl_fail_tag "$_rc" "$_sz" 1 "$_ms"
            return 1
        fi
        _raw=$("$CURL_BIN" --doh-url https://dns.google/dns-query --resolve dns.google:443:8.8.8.8 -sS -o /dev/null -w "%{http_code}:%{time_total}" --connect-timeout 2 --max-time "$TIMEOUT_SEC" "$URL" 2>/dev/null)
        _rc=$?
        _code="${_raw%%:*}"; _tm="${_raw#*:}"; _ms=$(curl_ms "$_tm")
        case "$_code" in 200|204|301|302|303|307|308|400|403|404|405) printf 'OK(%s:%sms)' "$_code" "$_ms"; return 0 ;; esac
        if [ -z "$_code" ] || [ "$_code" = "000" ]; then
            _raw=$("$CURL_BIN" -sS -o /dev/null -w "%{http_code}:%{time_total}" --connect-timeout 2 --max-time "$TIMEOUT_SEC" "$URL" 2>/dev/null)
            _rc=$?
            _code="${_raw%%:*}"; _tm="${_raw#*:}"; _ms=$(curl_ms "$_tm")
            case "$_code" in 200|204|301|302|303|307|308|400|403|404|405) printf 'OK(%s:%sms)' "$_code" "$_ms"; return 0 ;; esac
        fi
        curl_fail_tag "$_rc" "$_code" 0 "$_ms"
        return 1
    elif [ -n "$BB" ]; then
        if [ "$_need_32k" = 1 ]; then
            _wbody="$RUN_DIR/wbody.${$}.${_tag}"
            "$BB" timeout -s KILL "$TIMEOUT_SEC" "$BB" wget -q -O "$_wbody" -T "$TIMEOUT_SEC" "$URL" >/dev/null 2>&1
            _sz=0
            [ -f "$_wbody" ] && _sz=$(wc -c < "$_wbody" 2>/dev/null || echo 0)
            rm -f "$_wbody"
            if [ "${_sz:-0}" -ge 20480 ]; then printf 'OK'; return 0; fi
            printf 'FAIL'
            return 1
        fi
        _wlog="$RUN_DIR/wget.tmp.${$}.${_tag}"
        "$BB" timeout -s KILL "$TIMEOUT_SEC" "$BB" wget -S -O /dev/null -T "$TIMEOUT_SEC" "$URL" > "$_wlog" 2>&1
        _rc=1
        grep -qE 'HTTP/[0-9.]+ [234][0-9]{2}' "$_wlog" 2>/dev/null && _rc=0
        rm -f "$_wlog"
        if [ "$_rc" -eq 0 ]; then printf 'OK'; else printf 'FAIL'; fi
        return "$_rc"
    fi
    printf 'FAIL'
    return 1
}

echo "=== Zapret2 Blockcheck v2.2 ($MODE: $TOTAL presets, $MAX_SCORE targets, ${TIMEOUT_SEC}s) ==="
[ -n "$CUSTOM_DOMAINS" ] && echo "Custom domains:$CUSTOM_DOMAINS"
if [ "$BYPASS_MODE" = 1 ]; then
    if bypass_setup; then
        echo "Mode: BYPASS (tunnel & main Zapret2 stay running, queue $BENCH_QNUM, uid $BENCH_UID)"
    else
        echo "[WARN] Bypass setup failed, falling back to pause mode"
        bypass_teardown
        BYPASS_MODE=0
    fi
fi
if [ "$BYPASS_MODE" = 0 ]; then
    if [ "$ORIG_ENGINE" != "none" ]; then
        echo "Pausing Mihomo temporarily for accurate DPI testing..."
    fi
    sh "$ACT" bench-prep >/dev/null 2>&1 || true
fi

RESUME_FILE=""
if [ "$RESUME" = 1 ] && [ -s "$TEST_LOG" ]; then
    RESUME_FILE="$RUN_DIR/resume_done.$$"
    sed -n 's/^\[[0-9][0-9]*\/[0-9][0-9]*\] \[.* | //p' "$TEST_LOG" 2>/dev/null | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' > "$RESUME_FILE"
    _r_cnt=$(wc -l < "$RESUME_FILE" 2>/dev/null | tr -d ' ')
    echo "Resuming benchmark: skipping ${_r_cnt:-0} already-tested presets."
fi

IDX=0
IFS='
'
for p in $PRESETS_LIST; do
    IFS="$OLD_IFS"
    [ -n "$p" ] || continue
    find_preset_file "$p" >/dev/null 2>&1 || continue
    IDX=$((IDX + 1))
    if [ -n "$RESUME_FILE" ] && grep -Fxq "$p" "$RESUME_FILE" 2>/dev/null; then
        continue
    fi

    if [ "$BYPASS_MODE" = 1 ]; then
        sh "$ACT" bench-z2 "$p" >/dev/null 2>&1 || { echo "[$IDX/$TOTAL] [SKIP] $p (bench start failed)"; continue; }
    else
        sh "$ACT" preset-bench "$p" >/dev/null 2>&1
        if ! pidof nfqws2 >/dev/null 2>&1; then
            sh "$ACT" bench-prep >/dev/null 2>&1 || { echo "[$IDX/$TOTAL] [SKIP] $p (start failed)"; continue; }
            sh "$ACT" preset-bench "$p" >/dev/null 2>&1 || { echo "[$IDX/$TOTAL] [SKIP] $p (start failed)"; continue; }
        fi
    fi
    sleep 0.2 2>/dev/null || sleep 1

    T0=$(now_ms)
    _ti=0
    _batch=0
    IFS='
'
    for _t in $TARGETS; do
        IFS="$OLD_IFS"
        [ -n "$_t" ] || continue
        _ti=$((_ti + 1))
        _u="${_t#*=}"
        rm -f "$RUN_DIR/chk_${_ti}.$$"
        ( _out=$(check_url "$_u" "$_ti"); printf '%s\n' "${_out:-FAIL}" > "$RUN_DIR/chk_${_ti}.$$" ) &
        _batch=$((_batch + 1))
        if [ "$_batch" -ge 10 ]; then
            wait
            _batch=0
        fi
        IFS='
'
    done
    IFS="$OLD_IFS"
    wait

    SCORE=0
    _row=""
    _ti=0
    IFS='
'
    for _t in $TARGETS; do
        IFS="$OLD_IFS"
        [ -n "$_t" ] || continue
        _ti=$((_ti + 1))
        _lbl="${_t%%=*}"
        IFS= read -r _res < "$RUN_DIR/chk_${_ti}.$$" 2>/dev/null || _res="FAIL"
        rm -f "$RUN_DIR/chk_${_ti}.$$"
        case "$_res" in OK|OK\(*) SCORE=$((SCORE + 1)) ;; esac
        _row="${_row} ${_lbl}=${_res}"
        IFS='
'
    done
    IFS="$OLD_IFS"
    T1=$(now_ms)
    ELAPSED=$((T1 - T0))
    [ "$ELAPSED" -lt 1 ] && ELAPSED=1

    echo "[$IDX/$TOTAL] [$SCORE/$MAX_SCORE | ${ELAPSED}ms]$_row | $p"
    RESULTS="${RESULTS}${SCORE}|${ELAPSED}|${p}
"
    IFS='
'
done
IFS="$OLD_IFS"
[ -n "$RESUME_FILE" ] && rm -f "$RESUME_FILE" 2>/dev/null || true

FINISHED_ALL=1
finalize_results
