#!/system/bin/sh
# NetBypass KSU — Zapret2 (nfqws2) engine management

z2_running() {
    alive_pid "$Z2_PID" nfqws2 && return 0
    pidof nfqws2 >/dev/null 2>&1
}

resolve_preset() {
    if [ "$AUTO_NET" = 1 ]; then
        if wifi_active; then
            NET_TYPE="Wi-Fi"
            ACTIVE_PRESET="$WIFI_PRESET"
        else
            NET_TYPE="Mobile"
            ACTIVE_PRESET="$MOBILE_PRESET"
        fi
    else
        NET_TYPE="Manual"
    fi
}

preset_argv() {
    tr -d '\r' < "$1" | awk '
    BEGIN { group_filled = 0; pending_new = 0 }
    {
        line = $0
        n = length(line)
        i = 1
        while (i <= n) {
            c = substr(line, i, 1)
            if (c == " " || c == "\t") { i++; continue }
            if (c == "#") break
            tok = ""
            q = ""
            while (i <= n) {
                c = substr(line, i, 1)
                if (q != "") {
                    if (c == q) {
                        q = ""
                    } else if (c == "\\" && q == "\"" && i < n) {
                        i++
                        tok = tok substr(line, i, 1)
                    } else {
                        tok = tok c
                    }
                } else {
                    if (c == " " || c == "\t" || c == "#") break
                    if (c == "\"" || c == "\047") {
                        q = c
                    } else {
                        tok = tok c
                    }
                }
                i++
            }
            if (tok == "" || tok ~ /^--wf-/ || tok ~ /^--dpi-desync/) continue
            if (tok == "--new") {
                pending_new = group_filled
                continue
            }
            if (pending_new == 1) {
                print "--new"
                pending_new = 0
            }
            print tok
            group_filled = 1
        }
    }'
}

z2_prep_args() {
    _pf="$1"; _af="$2"
    _body="$_af.body.$$"
    preset_argv "$_pf" > "$_body"
    if [ ! -s "$_body" ]; then
        rm -f "$_body"
        return 1
    fi
    {
        printf '%s\n' "--qnum=$QNUM" "--fwmark=$FWMARK" "--uid=$NFQWS_UID" "--lua-gc=60" "--ctrack-timeouts=60:300:60:60" "--ipcache-lifetime=3600"
        cat "$_body"
    } > "$_af"
    rm -f "$_body"
    return 0
}

z2_exec() {
    _af="$1"; shift
    while IFS= read -r _line; do
        [ -n "$_line" ] || continue
        set -- "$@" "$_line"
    done < "$_af"
    (cd "$Z2_DIR" && "$Z2_BIN" "$@")
}

z2_dry_run() {
    _pf="$1"; _af="$2"; _log="$3"
    z2_prep_args "$_pf" "$_af" || return 2
    z2_exec "$_af" --dry-run > "$_log" 2>&1
}

start_z2_core() {
    if [ "${Z2_ENABLED:-1}" != 1 ]; then
        kill_proc "$Z2_PID" nfqws2
        if ! /system/bin/sh "$FW" start; then
            echo "[ERR] Firewall setup failed"
            return 1
        fi
        return 0
    fi
    [ -x "$Z2_BIN" ] || { echo "[ERR] nfqws2 binary missing"; return 1; }
    resolve_preset
    PRESET_PATH=$(find_preset_file "$ACTIVE_PRESET" || true)
    [ -f "$PRESET_PATH" ] || { echo "[ERR] Preset not found: $ACTIVE_PRESET"; return 1; }

    ARGFILE="$RUN_DIR/nfqws2.args"
    if ! z2_dry_run "$PRESET_PATH" "$ARGFILE" "$RUN_DIR/dryrun.log"; then
        _rc=$?
        if [ "$_rc" = 2 ]; then
            echo "[ERR] Empty preset: $ACTIVE_PRESET"
        else
            echo "[ERR] Dry-run failed for $ACTIVE_PRESET:"
            tail -n 5 "$RUN_DIR/dryrun.log"
        fi
        return 1
    fi

    OUT_TARGET="/dev/null"
    if [ "$LOG_ENABLED" = 1 ]; then
        rotate_log "$Z2_LOG" 262144
        OUT_TARGET="$Z2_LOG"
    fi
    rm -f "$Z2_PID"
    z2_exec "$ARGFILE" --daemon --pidfile="$Z2_PID" >> "$OUT_TARGET" 2>&1

    n=0
    while [ "$n" -lt 30 ]; do
        [ -f "$Z2_PID" ] && kill -0 "$(cat "$Z2_PID" 2>/dev/null)" 2>/dev/null && break
        n=$((n + 1))
        sleep 0.1 2>/dev/null || sleep 1
    done
    z2_running || { echo "[ERR] nfqws2 failed to start"; return 1; }
    escape_cgroup "$(cat "$Z2_PID" 2>/dev/null || pidof nfqws2)"

    if ! /system/bin/sh "$FW" start; then
        stop_z2
        echo "[ERR] Firewall setup failed"
        return 1
    fi
    return 0
}

stop_z2() {
    /system/bin/sh "$FW" stop >/dev/null 2>&1 || true
    kill_proc "$Z2_PID" nfqws2
}

reload_z2() {
    if [ "${Z2_ENABLED:-1}" != 1 ]; then
        kill_proc "$Z2_PID" nfqws2
        /system/bin/sh "$FW" z2-stop >/dev/null 2>&1 || true
        return 0
    fi
    if ! z2_running && [ "$ENGINE_MODE" != "running" ]; then
        return 0
    fi
    resolve_preset
    PRESET_PATH=$(find_preset_file "$ACTIVE_PRESET" || true)
    [ -f "$PRESET_PATH" ] || { echo "[ERR] Preset not found: $ACTIVE_PRESET"; return 1; }
    if ! z2_dry_run "$PRESET_PATH" "$RUN_DIR/nfqws2.args.next" "$RUN_DIR/dryrun.log"; then
        _rc=$?
        rm -f "$RUN_DIR/nfqws2.args.next"
        if [ "$_rc" = 2 ]; then
            echo "[ERR] Empty preset: $ACTIVE_PRESET"
        else
            echo "[ERR] Dry-run failed for $ACTIVE_PRESET:"
            tail -n 5 "$RUN_DIR/dryrun.log"
        fi
        return 1
    fi
    rm -f "$RUN_DIR/nfqws2.args.next"
    kill_proc "$Z2_PID" nfqws2
    if ! start_z2_core; then
        /system/bin/sh "$FW" z2-stop >/dev/null 2>&1 || true
        kill_proc "$Z2_PID" nfqws2
        return 1
    fi
    has_tether_iface && /system/bin/sh "$FW" tether-ensure >/dev/null 2>&1 || true
    echo "[OK] Zapret2 reloaded ($NET_TYPE: $ACTIVE_PRESET)"
}
