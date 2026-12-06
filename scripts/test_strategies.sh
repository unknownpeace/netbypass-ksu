#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}/.." 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR=".."
Z2_DIR="$MODDIR/zapret2"
CONF="$MODDIR/config/zapret2.conf"
ACT="$MODDIR/action.sh"
RUN_DIR="/data/adb/netbypass_ksu"
TEST_PID="$RUN_DIR/test.pid"

BB=""
for b in /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox /data/adb/magisk/busybox /data/adb/modules/busybox-ndk/system/bin/busybox; do
    [ -x "$b" ] && { BB="$b"; break; }
done
[ -z "$BB" ] && command -v busybox >/dev/null 2>&1 && BB=$(command -v busybox)
if ! command -v curl >/dev/null 2>&1 && [ -z "$BB" ]; then
    echo "[ERR] Не найден ни curl, ни busybox для HTTP-проверок!"
    exit 1
fi

MODE="quick"
AUTO_APPLY=0
CUSTOM_DOMAIN=""

while [ $# -gt 0 ]; do
    case "$1" in
        --all) MODE="all" ;;
        --quick) MODE="quick" ;;
        --auto) AUTO_APPLY=1 ;;
        --domain)
            [ $# -ge 2 ] || { echo "[ERR] --domain requires a value"; exit 1; }
            shift
            CUSTOM_DOMAIN="$1"
            ;;
        --domain=*) CUSTOM_DOMAIN="${1#--domain=}" ;;
    esac
    shift
done

mkdir -p "$RUN_DIR"
echo "$$" > "$TEST_PID"

ORIG_ENGINE=none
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

APPLIED_BEST=0
cleanup() {
    [ "$(cat "$TEST_PID" 2>/dev/null)" = "$$" ] && rm -f "$TEST_PID"
    if [ "$APPLIED_BEST" = 0 ]; then
        sh "$ACT" autonet "$ORIG_AUTO_NET" >/dev/null 2>&1 || true
        sh "$ACT" netpreset-quiet wifi "$ORIG_WIFI" >/dev/null 2>&1 || true
        sh "$ACT" netpreset-quiet mobile "$ORIG_MOBILE" >/dev/null 2>&1 || true
        sh "$ACT" preset-quiet "$ORIG_ACTIVE" >/dev/null 2>&1 || true
    fi
    case "$ORIG_ENGINE" in
        hybrid)  sh "$ACT" hybrid >/dev/null 2>&1 ;;
        mihomo)  sh "$ACT" mihomo >/dev/null 2>&1 ;;
        zapret2) sh "$ACT" zapret2 >/dev/null 2>&1 ;;
        none)    [ "$APPLIED_BEST" = 1 ] || sh "$ACT" stop >/dev/null 2>&1 ;;
    esac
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

PRESETS_LIST=""
if [ "$MODE" = "all" ]; then
    PRESETS_LIST=$(ls -1 "$Z2_DIR/presets" 2>/dev/null | grep '\.txt$' | sort)
else
    PRESETS_LIST="$QUICK_LIST"
fi

TOTAL=0
IFS='
'
for p in $PRESETS_LIST; do
    [ -n "$p" ] && [ -f "$Z2_DIR/presets/$p" ] && TOTAL=$((TOTAL + 1))
done

now_ms() {
    if [ -r /proc/uptime ]; then
        awk '{printf "%d", $1*1000}' /proc/uptime 2>/dev/null && return 0
    fi
    echo $(($(date +%s) * 1000))
}

check_url() {
    URL="$1"
    if command -v curl >/dev/null 2>&1; then
        _code=$(curl -sS -o /dev/null -w "%{http_code}" --connect-timeout 2 --max-time 4 "$URL" 2>/dev/null)
        case "$_code" in
            200|204|301|302|304|403|404) return 0 ;;
        esac
    elif [ -n "$BB" ]; then
        if "$BB" wget -S -O /dev/null -T 4 "$URL" 2>&1 | grep -qE 'HTTP/[0-9.]+ [234][0-9]{2}'; then
            return 0
        fi
    fi
    return 1
}

check_yt() {
    check_url "https://www.youtube.com/generate_204" && return 0
    check_url "https://www.youtube.com/" && return 0
    return 1
}

echo "=== Zapret2 Blockcheck v2.0 ($MODE: $TOTAL presets) ==="
[ -n "$CUSTOM_DOMAIN" ] && echo "Custom target: https://$CUSTOM_DOMAIN"
if [ "$ORIG_ENGINE" = "hybrid" ] || [ "$ORIG_ENGINE" = "mihomo" ]; then
    echo "Switching temporarily to Zapret2 for accurate DPI testing..."
fi
sh "$ACT" zapret2 --no-netwatch >/dev/null 2>&1 || true

RESULTS=""
IDX=0
for p in $PRESETS_LIST; do
    [ -n "$p" ] || continue
    [ -f "$Z2_DIR/presets/$p" ] || continue
    IDX=$((IDX + 1))

    sh "$ACT" preset "$p" --no-netwatch >/dev/null 2>&1
    if ! pidof nfqws2 >/dev/null 2>&1; then
        sh "$ACT" zapret2 --no-netwatch >/dev/null 2>&1 || { echo "[$IDX/$TOTAL] [SKIP] $p (start failed)"; continue; }
    fi
    sleep 1

    T0=$(now_ms)
    SCORE=0
    MAX_SCORE=4
    YT="FAIL"; DC="FAIL"; GV="FAIL"; CF="FAIL"; CU=""
    check_yt && { YT="OK"; SCORE=$((SCORE + 1)); }
    check_url "https://discord.com/api/v10/gateway" && { DC="OK"; SCORE=$((SCORE + 1)); }
    check_url "https://i.ytimg.com/generate_204" && { GV="OK"; SCORE=$((SCORE + 1)); }
    check_url "https://1.1.1.1/cdn-cgi/trace" && { CF="OK"; SCORE=$((SCORE + 1)); }
    if [ -n "$CUSTOM_DOMAIN" ]; then
        MAX_SCORE=5
        CU=" CU=FAIL"
        check_url "https://$CUSTOM_DOMAIN" && { CU=" CU=OK"; SCORE=$((SCORE + 1)); }
    fi
    T1=$(now_ms)
    ELAPSED=$((T1 - T0))
    [ "$ELAPSED" -lt 1 ] && ELAPSED=1

    echo "[$IDX/$TOTAL] [$SCORE/$MAX_SCORE | ${ELAPSED}ms] YT=$YT DC=$DC GV=$GV CF=$CF$CU | $p"
    RESULTS="${RESULTS}${SCORE}|${ELAPSED}|${p}
"
done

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
    if [ "$AUTO_APPLY" = 1 ]; then
        sh "$ACT" autonet "$ORIG_AUTO_NET" >/dev/null 2>&1 || true
        sh "$ACT" preset "$BEST_NAME" --no-netwatch >/dev/null 2>&1
        APPLIED_BEST=1
        echo "[AUTO] Applied fastest preset: $BEST_NAME"
    fi
else
    echo "[WARN] No tested preset passed checks on current network."
fi
echo "=== TEST FINISHED ==="
