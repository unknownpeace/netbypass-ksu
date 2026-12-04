#!/system/bin/sh
MODDIR="${0%/*}/.."
Z2_DIR="$MODDIR/zapret2"
ACT="$MODDIR/action.sh"
RUN_DIR="/data/adb/netbypass_ksu"
TEST_PID="$RUN_DIR/test.pid"

BB=""
for b in /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox /data/adb/magisk/busybox; do
    [ -x "$b" ] && { BB="$b"; break; }
done

MODE="quick"
AUTO_APPLY=0
CUSTOM_DOMAIN=""

while [ $# -gt 0 ]; do
    case "$1" in
        --all) MODE="all" ;;
        --quick) MODE="quick" ;;
        --auto) AUTO_APPLY=1 ;;
        --domain) shift; CUSTOM_DOMAIN="$1" ;;
        --domain=*) CUSTOM_DOMAIN="${1#--domain=}" ;;
    esac
    shift
done

mkdir -p "$RUN_DIR"
echo "$$" > "$TEST_PID"
trap 'rm -f "$TEST_PID"' EXIT
trap 'rm -f "$TEST_PID"; exit 0' INT TERM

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
        curl -fsS -o /dev/null --connect-timeout 2 --max-time 4 "$URL" >/dev/null 2>&1 && return 0
    elif [ -n "$BB" ]; then
        "$BB" wget -q --spider -T 3 "$URL" >/dev/null 2>&1 && return 0
    fi
    return 1
}

echo "=== Zapret2 Blockcheck ($MODE: $TOTAL presets) ==="
[ -n "$CUSTOM_DOMAIN" ] && echo "Custom target: https://$CUSTOM_DOMAIN"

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
    check_url "https://www.youtube.com/generate_204" && { YT="OK"; SCORE=$((SCORE + 1)); }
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
        sh "$ACT" preset "$BEST_NAME" >/dev/null 2>&1
        echo "[AUTO] Applied fastest preset: $BEST_NAME"
    fi
else
    echo "[WARN] No tested preset passed checks on current network."
fi
echo "=== TEST FINISHED ==="
