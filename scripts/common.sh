#!/system/bin/sh
RUN_DIR="/data/adb/netbypass_ksu"
MH_PID="$RUN_DIR/mihomo.pid"
MH_LOG="$RUN_DIR/mihomo.log"
Z2_PID="$RUN_DIR/nfqws2.pid"
Z2_LOG="$RUN_DIR/zapret2.log"
NW_PID="$RUN_DIR/netwatch.pid"
WD_PID="$RUN_DIR/watchdog.pid"
TEST_PID="$RUN_DIR/test.pid"
TEST_LOG="$RUN_DIR/test.log"

alive_pid() {
    [ -n "$1" ] && [ -f "$1" ] || return 1
    IFS= read -r _p < "$1" 2>/dev/null || return 1
    [ -n "$_p" ] && kill -0 "$_p" 2>/dev/null || return 1
    if [ -n "$2" ]; then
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

rotate_log() {
    _f="$1"; _max="${2:-262144}"
    [ -f "$_f" ] || return 0
    _sz=$(wc -c < "$_f" 2>/dev/null || echo 0)
    if [ "$_sz" -gt "$_max" ]; then
        if tail -n 120 "$_f" > "$_f.tmp.$$" 2>/dev/null; then
            cat "$_f.tmp.$$" > "$_f" 2>/dev/null || true
            rm -f "$_f.tmp.$$"
        else
            rm -f "$_f.tmp.$$"
        fi
    fi
}

escape_cgroup() {
    for _p in "$@"; do
        [ -n "$_p" ] && [ -w /sys/fs/cgroup/cgroup.procs ] && echo "$_p" > /sys/fs/cgroup/cgroup.procs 2>/dev/null || true
    done
}

find_busybox() {
    for _b in /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox /data/adb/magisk/busybox /data/adb/modules/busybox-ndk/system/bin/busybox; do
        [ -x "$_b" ] && { echo "$_b"; return 0; }
    done
    _b=$(command -v busybox 2>/dev/null)
    [ -n "$_b" ] && [ -x "$_b" ] && { echo "$_b"; return 0; }
    return 1
}

wifi_active() {
    _found_wlan=0
    for _wi in /sys/class/net/wlan*; do
        [ -d "$_wi" ] || continue
        _found_wlan=1
        IFS= read -r _op < "$_wi/operstate" 2>/dev/null || _op=""
        IFS= read -r _ca < "$_wi/carrier" 2>/dev/null || _ca=""
        [ "$_op" = "up" ] && [ "$_ca" = "1" ] && return 0
    done
    [ "$_found_wlan" = 1 ] && return 1
    ip route get 1.1.1.1 2>/dev/null | grep -qE 'dev wlan[0-9]+' && return 0
    return 1
}
