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
    [ -n "$1" ] && [ -f "$1" ] && kill -0 "$(cat "$1" 2>/dev/null)" 2>/dev/null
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
    [ "$(cat /sys/class/net/wlan0/operstate 2>/dev/null)" = "up" ] && [ "$(cat /sys/class/net/wlan0/carrier 2>/dev/null)" = "1" ] && return 0
    ip route get 1.1.1.1 2>/dev/null | grep -q 'dev wlan0' && return 0
    return 1
}
