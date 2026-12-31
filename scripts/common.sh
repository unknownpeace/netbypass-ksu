#!/system/bin/sh
# NetBypass KSU — Common helpers, environment & locking

export PATH="/data/adb/ksu/bin:/data/adb/ap/bin:/system/bin:/system/xbin:/vendor/bin:$PATH"
export LANG=C.UTF-8

RUN_DIR="/data/adb/netbypass_ksu"
MH_PID="$RUN_DIR/mihomo.pid"
MH_LOG="$RUN_DIR/mihomo.log"
Z2_PID="$RUN_DIR/nfqws2.pid"
Z2_LOG="$RUN_DIR/zapret2.log"
WD_PID="$RUN_DIR/watchdog.pid"
TEST_PID="$RUN_DIR/test.pid"
TEST_BYPASS="$RUN_DIR/test.bypass"
TEST_LOG="$RUN_DIR/test.log"
CUSTOM_PRESETS_DIR="$RUN_DIR/custom_presets"

LOCK_DIR="$RUN_DIR/action.lock"
LOCK_HELD=0

get_mod_ver() {
    _v=$(sed -n 's/^version=//p' "${MODDIR:-.}/module.prop" 2>/dev/null | head -n 1)
    echo "${_v:-v2.7}"
}

find_busybox() {
    for _b in /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox /data/adb/magisk/busybox /data/adb/modules/busybox-ndk/system/bin/busybox; do
        [ -x "$_b" ] && { echo "$_b"; return 0; }
    done
    _b=$(command -v busybox 2>/dev/null)
    [ -n "$_b" ] && [ -x "$_b" ] && { echo "$_b"; return 0; }
    return 1
}

find_curl() {
    if [ -n "${MODDIR:-}" ] && [ -x "$MODDIR/bin/curl" ]; then
        echo "$MODDIR/bin/curl"
        return 0
    fi
    _c=$(command -v curl 2>/dev/null)
    [ -n "$_c" ] && [ -x "$_c" ] && { echo "$_c"; return 0; }
    return 1
}

alive_pid() {
    [ -n "$1" ] && [ -f "$1" ] || return 1
    IFS= read -r _p < "$1" 2>/dev/null || return 1
    [ -n "$_p" ] && kill -0 "$_p" 2>/dev/null || return 1
    if [ -n "${2:-}" ]; then
        if [ -r "/proc/$_p/comm" ]; then
            IFS= read -r _cm < "/proc/$_p/comm" 2>/dev/null || _cm=""
            case "$_cm" in
                *"$2"*) return 0 ;;
            esac
        fi
        if [ -r "/proc/$_p/cmdline" ]; then
            tr '\0' ' ' < "/proc/$_p/cmdline" 2>/dev/null | grep -q -- "$2" || return 1
        fi
    fi
    return 0
}

kill_pidfile() {
    _pf="$1"
    [ -f "$_pf" ] || return 0
    IFS= read -r _p < "$_pf" 2>/dev/null || _p=""
    rm -f "$_pf"
    [ -n "$_p" ] || return 0
    kill "$_p" 2>/dev/null || return 0
    _kw=0
    while [ "$_kw" -lt 10 ]; do
        kill -0 "$_p" 2>/dev/null || return 0
        sleep 0.2 2>/dev/null || { sleep 1; break; }
        _kw=$((_kw + 1))
    done
    kill -0 "$_p" 2>/dev/null && kill -9 "$_p" 2>/dev/null || true
}

kill_proc() {
    _pf="$1"; _name="$2"
    if [ -f "$_pf" ]; then
        IFS= read -r _p < "$_pf" 2>/dev/null || _p=""
        [ -n "$_p" ] && kill "$_p" 2>/dev/null
        rm -f "$_pf"
    fi
    for _p in $(pidof "$_name" 2>/dev/null); do kill "$_p" 2>/dev/null; done
    pidof "$_name" >/dev/null 2>&1 || return 0
    sleep 1
    for _p in $(pidof "$_name" 2>/dev/null); do kill -9 "$_p" 2>/dev/null; done
}

rotate_log() {
    _f="$1"; _max="${2:-262144}"
    [ -f "$_f" ] || return 0
    _sz=$(wc -c < "$_f" 2>/dev/null || echo 0)
    if [ "${_sz:-0}" -gt "$_max" ]; then
        if tail -n 120 "$_f" > "$_f.tmp.$$" 2>/dev/null; then
            cat "$_f.tmp.$$" > "$_f" 2>/dev/null || true
        fi
        rm -f "$_f.tmp.$$"
    fi
}

escape_cgroup() {
    _cg_roots=""
    if [ -r /proc/mounts ]; then
        _cg_roots=$(awk '$3 ~ /^cgroup2?$/ && !seen[$2]++ {print $2}' /proc/mounts 2>/dev/null)
    fi
    [ -n "$_cg_roots" ] || _cg_roots="/sys/fs/cgroup /dev/memcg /dev/cpuset /dev/stune /dev/blkio"
    for _p in "$@"; do
        [ -n "$_p" ] || continue
        for _cg in $_cg_roots; do
            [ -w "$_cg/cgroup.procs" ] && echo "$_p" > "$_cg/cgroup.procs" 2>/dev/null || true
        done
        [ -w /sys/fs/cgroup/cgroup.procs ] && echo "$_p" > /sys/fs/cgroup/cgroup.procs 2>/dev/null || true
        [ -w "/proc/$_p/oom_score_adj" ] && echo -800 > "/proc/$_p/oom_score_adj" 2>/dev/null || true
    done
}

wifi_active() {
    _found_wlan=0
    for _wi in /sys/class/net/wlan*; do
        [ -d "$_wi" ] || continue
        _if="${_wi##*/}"
        case "$_if" in
            wlan1|wlan2|wlan[3-9]*) continue ;;
        esac
        _found_wlan=1
        IFS= read -r _op < "$_wi/operstate" 2>/dev/null || _op=""
        IFS= read -r _ca < "$_wi/carrier" 2>/dev/null || _ca=""
        [ "$_op" = "up" ] && [ "$_ca" = "1" ] && return 0
    done
    [ "$_found_wlan" = 1 ] && ip route get 1.1.1.1 2>/dev/null | grep -qE 'dev wlan[0-9]+' && return 0
    [ "$_found_wlan" = 1 ] && return 1
    ip route get 1.1.1.1 2>/dev/null | grep -qE 'dev wlan[0-9]+' && return 0
    return 1
}

has_tether_iface() {
    for _ti in /sys/class/net/ap* /sys/class/net/swlan* /sys/class/net/softap* /sys/class/net/rndis* /sys/class/net/ncm* /sys/class/net/usb* /sys/class/net/wlan1 /sys/class/net/wlan2 /sys/class/net/bt-pan; do
        [ -d "$_ti" ] || continue
        _tn="${_ti##*/}"
        if ip -4 -o addr show dev "$_tn" 2>/dev/null | grep -q 'inet '; then
            return 0
        fi
    done
    return 1
}

acquire_lock() {
    mkdir -p "$RUN_DIR"
    chmod 0700 "$RUN_DIR" 2>/dev/null || true
    _i=0
    _empty=0
    while ! mkdir "$LOCK_DIR" 2>/dev/null; do
        _lpid=$(cat "$LOCK_DIR/pid" 2>/dev/null)
        if [ -n "$_lpid" ]; then
            _empty=0
            if ! kill -0 "$_lpid" 2>/dev/null; then
                mv "$LOCK_DIR" "$LOCK_DIR.stale.$$" 2>/dev/null && rm -rf "$LOCK_DIR.stale.$$" 2>/dev/null || true
                continue
            fi
        else
            _empty=$((_empty + 1))
            if [ "$_empty" -ge 6 ]; then
                mv "$LOCK_DIR" "$LOCK_DIR.stale.$$" 2>/dev/null && rm -rf "$LOCK_DIR.stale.$$" 2>/dev/null || true
                _empty=0
                continue
            fi
        fi
        _i=$((_i + 1))
        [ "$_i" -ge 40 ] && return 1
        sleep 0.5 2>/dev/null || sleep 1
    done
    echo "$$" > "$LOCK_DIR/pid.tmp.$$" && mv -f "$LOCK_DIR/pid.tmp.$$" "$LOCK_DIR/pid"
    LOCK_HELD=1
    return 0
}

release_lock() {
    if [ "$LOCK_HELD" = 1 ]; then
        _own=$(cat "$LOCK_DIR/pid" 2>/dev/null || true)
        [ -z "$_own" ] || [ "$_own" = "$$" ] && rm -rf "$LOCK_DIR" 2>/dev/null
        LOCK_HELD=0
    fi
}

conf_set() {
    _key="$1"; _val=$(printf '%s' "$2" | tr -d '\r\n'); _quoted="${3:-0}"
    _cf="${CONF:-$MODDIR/config/zapret2.conf}"
    if [ "$_quoted" = 1 ]; then
        _esc=$(printf '%s' "$_val" | sed 's/\\/\\\\/g; s/"/\\"/g; s/\$/\\$/g; s/`/\\`/g')
        _line="$_key=\"$_esc\""
    else
        _line="$_key=$_val"
    fi
    if [ -f "$_cf" ] && grep -qxF -- "$_line" "$_cf" 2>/dev/null; then
        return 0
    fi
    _tmp="$_cf.tmp.$$"
    if [ -f "$_cf" ]; then
        awk -v k="$_key" 'index($0, k "=") != 1' "$_cf" > "$_tmp" 2>/dev/null || : > "$_tmp"
    else
        : > "$_tmp"
    fi
    printf '%s\n' "$_line" >> "$_tmp"
    chmod 0600 "$_tmp" 2>/dev/null || true
    mv -f "$_tmp" "$_cf" 2>/dev/null || { rm -f "$_tmp"; return 1; }
}

b64_decode_file() {
    _b64="$1"; _out="$2"
    if [ -z "$_b64" ]; then
        : > "$_out"
        return 0
    fi
    _raw="$_out.raw.$$"
    if command -v base64 >/dev/null 2>&1; then
        if ! printf '%s' "$_b64" | base64 -d > "$_raw" 2>/dev/null; then
            rm -f "$_raw"
            return 1
        fi
    else
        _bb=$(find_busybox || true)
        [ -n "$_bb" ] || { rm -f "$_out"; echo "[ERR] base64 не найден"; return 1; }
        if ! printf '%s' "$_b64" | "$_bb" base64 -d > "$_raw" 2>/dev/null; then
            rm -f "$_raw"
            return 1
        fi
    fi
    tr -d '\r' < "$_raw" > "$_out"
    rm -f "$_raw"
    return 0
}

proc_rss_kb() {
    _pid="$1"
    [ -n "$_pid" ] && [ -r "/proc/$_pid/status" ] || { echo 0; return 1; }
    awk '/^VmRSS:/{print $2; exit}' "/proc/$_pid/status" 2>/dev/null || echo 0
}

find_preset_file() {
    _p="$1"
    case "$_p" in ""|*/*|*..*|.*) return 1 ;; esac
    if [ -f "$CUSTOM_PRESETS_DIR/$_p" ]; then
        echo "$CUSTOM_PRESETS_DIR/$_p"
        return 0
    fi
    if [ -n "${Z2_DIR:-}" ] && [ -f "$Z2_DIR/presets/$_p" ]; then
        echo "$Z2_DIR/presets/$_p"
        return 0
    fi
    return 1
}

update_ksu_desc() {
    command -v ksud >/dev/null 2>&1 || return 0
    _kd_txt="$1"
    [ -n "$_kd_txt" ] || return 0
    KSU_MODULE=netbypass_ksu ksud module config set override.description "$_kd_txt" >/dev/null 2>&1 || true
}
