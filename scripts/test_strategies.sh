#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}/.." 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR=".."
Z2_DIR="$MODDIR/zapret2"
CONF="$MODDIR/config/zapret2.conf"
ACT="$MODDIR/action.sh"
RUN_DIR="/data/adb/netbypass_ksu"
TEST_PID="$RUN_DIR/test.pid"

. "$MODDIR/scripts/common.sh"
BB=$(find_busybox || true)
if ! command -v curl >/dev/null 2>&1 && [ -z "$BB" ]; then
    echo "[ERR] Не найден ни curl, ни busybox для HTTP-проверок!"
    exit 1
fi

MODE="quick"
AUTO_APPLY=0
CATS="yt,gv,dc,cf"
CUSTOM_DOMAINS=""
TIMEOUT_SEC=3

while [ $# -gt 0 ]; do
    case "$1" in
        --all) MODE="all" ;;
        --quick) MODE="quick" ;;
        --auto) AUTO_APPLY=1 ;;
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
_old_ifs="$IFS"; IFS=","
for c in $CATS; do
    IFS="$_old_ifs"
    [ -n "$c" ] || continue
    if [ -s "$DOM_CONF" ] && grep -q "^${c}|" "$DOM_CONF" 2>/dev/null; then
        while IFS='|' read -r _cat _lbl _url; do
            [ "$_cat" = "$c" ] && [ -n "$_lbl" ] && [ -n "$_url" ] && add_target "$_lbl" "$_url"
        done < "$DOM_CONF"
        continue
    fi
    case "$c" in
        yt)
            add_target "youtube.com" "https://www.youtube.com/generate_204"
            add_target "youtu.be" "https://youtu.be/"
            add_target "i.ytimg.com" "https://i.ytimg.com/generate_204"
            add_target "yt3.ggpht.com" "https://yt3.ggpht.com/"
            add_target "youtubei.googleapis.com" "https://youtubei.googleapis.com/"
            add_target "manifest.googlevideo.com" "https://manifest.googlevideo.com/"
            ;;
        gv)
            add_target "rr2-3ggs.googlevideo" "https://rr2---sn-8ph2xajvh-3ggs.googlevideo.com/generate_204"
            add_target "rr5-3ggl.googlevideo" "https://rr5---sn-8ph2xajvh-3ggl.googlevideo.com/generate_204"
            add_target "rr1-5xge.googlevideo" "https://rr1---sn-8ph2xajvh-5xge.googlevideo.com/generate_204"
            add_target "rr1-n8vs.googlevideo" "https://rr1---sn-4axm-n8vs.googlevideo.com/generate_204"
            add_target "rr4-rnsl.googlevideo" "https://rr4---sn-q4flrnsl.googlevideo.com/generate_204"
            ;;
        dc)
            add_target "discord.com" "https://discord.com/api/v10/gateway"
            add_target "discord.gg" "https://discord.gg/"
            add_target "discord.media" "https://discord.media/"
            add_target "discordapp.com" "https://discordapp.com/"
            add_target "discordcdn.com" "https://discordcdn.com/"
            ;;
        cf)
            add_target "1.1.1.1" "https://1.1.1.1/cdn-cgi/trace"
            add_target "cloudflare.com" "https://www.cloudflare.com/cdn-cgi/trace"
            add_target "cloudflare.net" "https://cloudflare.net/"
            add_target "cloudflare-ech.com" "https://cloudflare-ech.com/"
            add_target "cf-32k" "https://speed.cloudflare.com/__down?bytes=32768"
            ;;
        tw)
            add_target "twitch.tv" "https://www.twitch.tv/"
            add_target "gql.twitch.tv" "https://gql.twitch.tv/"
            add_target "usher.ttvnw.net" "https://usher.ttvnw.net/"
            add_target "live-video.net" "https://live-video.net/"
            ;;
        gen)
            add_target "rutracker.org" "https://rutracker.org/"
            add_target "nyaa.si" "https://nyaa.si/"
            add_target "rutor.org" "https://rutor.org/"
            add_target "nnmclub.to" "https://nnmclub.to/"
            add_target "speedtest.net" "https://www.speedtest.net/"
            ;;
        soc)
            add_target "x.com" "https://x.com/"
            add_target "instagram.com" "https://www.instagram.com/"
            add_target "facebook.com" "https://www.facebook.com/"
            add_target "proton.me" "https://proton.me/"
            add_target "soundcloud.com" "https://soundcloud.com/"
            ;;
        tg)
            add_target "telegram.org" "https://telegram.org/"
            add_target "web.telegram.org" "https://web.telegram.org/"
            add_target "telegram.me" "https://telegram.me/"
            add_target "telegra.ph" "https://telegra.ph/"
            add_target "cdn.telegram.org" "https://cdn.telegram.org/"
            ;;
    esac
done
IFS="$_old_ifs"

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
    if [ "$APPLIED_BEST" = 0 ]; then
        sh "$ACT" autonet "$ORIG_AUTO_NET" >/dev/null 2>&1 || true
        sh "$ACT" netpreset-quiet wifi "$ORIG_WIFI" >/dev/null 2>&1 || true
        sh "$ACT" netpreset-quiet mobile "$ORIG_MOBILE" >/dev/null 2>&1 || true
        sh "$ACT" preset-quiet "$ORIG_ACTIVE" >/dev/null 2>&1 || true
    fi
    case "$ORIG_ENGINE" in
        hybrid)  sh "$ACT" hybrid >/dev/null 2>&1 || true ;;
        mihomo)  sh "$ACT" mihomo >/dev/null 2>&1 || true ;;
        zapret2) sh "$ACT" zapret2 >/dev/null 2>&1 || true ;;
        none)    [ "$APPLIED_BEST" = 1 ] || sh "$ACT" stop >/dev/null 2>&1 || true ;;
    esac
    [ "$APPLIED_BEST" = 1 ] && sh "$ACT" autonet "$ORIG_AUTO_NET" >/dev/null 2>&1 || true
    for _wp in $(ps -ef 2>/dev/null | awk '/busybox wget/ && !/awk/ {print $2}'); do kill -9 "$_wp" 2>/dev/null; done
    rm -f "$RUN_DIR"/wget.tmp.* "$RUN_DIR"/wbody.* "$RUN_DIR"/chk_*.* 2>/dev/null
    [ "$(cat "$TEST_PID" 2>/dev/null)" = "$$" ] && rm -f "$TEST_PID"
}
trap 'cleanup' EXIT
trap 'exit 0' INT TERM

QUICK_LIST="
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
[ "$MODE" = "all" ] && PRESETS_LIST=$(ls -1 "$Z2_DIR/presets" 2>/dev/null | grep '\.txt$' | sort)

TOTAL=0
OLD_IFS="$IFS"
IFS='
'
for p in $PRESETS_LIST; do
    [ -n "$p" ] && [ -f "$Z2_DIR/presets/$p" ] && TOTAL=$((TOTAL + 1))
done
IFS="$OLD_IFS"

now_ms() {
    if [ -r /proc/uptime ]; then
        awk '{printf "%d", $1*1000}' /proc/uptime 2>/dev/null && return 0
    fi
    echo $(($(date +%s) * 1000))
}

check_url() {
    URL="$1"; _tag="$2"
    _need_32k=0
    case "$URL" in *__down?bytes=32768*) _need_32k=1 ;; esac
    if command -v curl >/dev/null 2>&1; then
        if [ "$_need_32k" = 1 ]; then
            _sz=$(curl -sS -o /dev/null -w "%{size_download}" --connect-timeout 2 --max-time "$TIMEOUT_SEC" "$URL" 2>/dev/null || echo 0)
            [ "${_sz:-0}" -ge 20480 ] && return 0 || return 1
        fi
        _code=$(curl -sS -o /dev/null -w "%{http_code}" --connect-timeout 2 --max-time "$TIMEOUT_SEC" "$URL" 2>/dev/null)
        case "$_code" in 200|204|301|302|304|400|403|404) return 0 ;; esac
    elif [ -n "$BB" ]; then
        if [ "$_need_32k" = 1 ]; then
            _wbody="$RUN_DIR/wbody.${$}.${_tag}"
            "$BB" timeout -s KILL "$TIMEOUT_SEC" "$BB" wget -q -O "$_wbody" -T "$TIMEOUT_SEC" "$URL" >/dev/null 2>&1
            _sz=0
            [ -f "$_wbody" ] && _sz=$(wc -c < "$_wbody" 2>/dev/null || echo 0)
            rm -f "$_wbody"
            [ "${_sz:-0}" -ge 20480 ] && return 0 || return 1
        fi
        _wlog="$RUN_DIR/wget.tmp.${$}.${_tag}"
        "$BB" timeout -s KILL "$TIMEOUT_SEC" "$BB" wget -S -O /dev/null -T "$TIMEOUT_SEC" "$URL" > "$_wlog" 2>&1
        _rc=1
        grep -qE 'HTTP/[0-9.]+ [234][0-9]{2}' "$_wlog" 2>/dev/null && _rc=0
        rm -f "$_wlog"
        return "$_rc"
    fi
    return 1
}

echo "=== Zapret2 Blockcheck v2.1 ($MODE: $TOTAL presets, $MAX_SCORE targets, ${TIMEOUT_SEC}s) ==="
[ -n "$CUSTOM_DOMAINS" ] && echo "Custom domains:$CUSTOM_DOMAINS"
if [ "$ORIG_ENGINE" = "hybrid" ] || [ "$ORIG_ENGINE" = "mihomo" ]; then
    echo "Switching temporarily to Zapret2 for accurate DPI testing..."
fi
sh "$ACT" zapret2 --no-netwatch >/dev/null 2>&1 || true

IDX=0
IFS='
'
for p in $PRESETS_LIST; do
    IFS="$OLD_IFS"
    [ -n "$p" ] || continue
    [ -f "$Z2_DIR/presets/$p" ] || continue
    IDX=$((IDX + 1))

    sh "$ACT" preset-bench "$p" >/dev/null 2>&1
    if ! pidof nfqws2 >/dev/null 2>&1; then
        sh "$ACT" zapret2 --no-netwatch >/dev/null 2>&1 || { echo "[$IDX/$TOTAL] [SKIP] $p (start failed)"; continue; }
        sh "$ACT" preset-bench "$p" >/dev/null 2>&1 || { echo "[$IDX/$TOTAL] [SKIP] $p (start failed)"; continue; }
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
        (check_url "$_u" "$_ti" && echo OK > "$RUN_DIR/chk_${_ti}.$$" || echo FAIL > "$RUN_DIR/chk_${_ti}.$$") &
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
        [ "$_res" = "OK" ] && SCORE=$((SCORE + 1))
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

FINISHED_ALL=1
finalize_results
