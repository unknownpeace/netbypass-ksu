#!/system/bin/sh
MODDIR="$(CDPATH= cd -- "${0%/*}" 2>/dev/null && pwd -P)"
[ "${0%/*}" = "$0" ] && MODDIR="."
CFG_DIR="$MODDIR/config"
Z2_DIR="$MODDIR/zapret2"
MH_BIN="$MODDIR/bin/mihomo"
Z2_BIN="$MODDIR/bin/nfqws2"
CURL_BIN="$MODDIR/bin/curl"
RUN_DIR="/data/adb/netbypass_ksu"
TMP="$RUN_DIR/update_tmp"

MH_API="https://api.github.com/repos/MetaCubeX/mihomo/releases/latest"
Z2_API="https://api.github.com/repos/bol-van/zapret2/releases/latest"
ZASH_API="https://api.github.com/repos/Zephyruso/zashboard/releases/latest"
CURL_API="https://api.github.com/repos/stunnel/static-curl/releases/latest"
MOD_UPD_URL="https://github.com/unknownpeace/netbypass-ksu/releases/latest/download/update.json"
ZASH_VER_FILE="$CFG_DIR/ui/.version"
TEST_DOM_URL="https://raw.githubusercontent.com/hyperion-cs/dpi-checkers/main/ru/tcp-16-20/suite.v2.json"
PRESET_URLS="https://git.zapret.moe/zapretdiscordyoutube/zapret2-youtube-discord/archive/main.tar.gz https://git2.zapret.moe/zapretdiscordyoutube/zapret2-youtube-discord/archive/main.tar.gz https://git3.zapret.moe/zapretdiscordyoutube/zapret2-youtube-discord/archive/main.tar.gz https://git4.zapret.moe/zapretdiscordyoutube/zapret2-youtube-discord/archive/main.tar.gz"
GH_MIRRORS="https://gh-proxy.com/ https://ghfast.top/"

case "$(uname -m)" in
    aarch64|arm64) MH_ARCH="arm64-v8"; Z2_ARCH="android-arm64"; CURL_ARCH="aarch64" ;;
    armv7*|arm*)   MH_ARCH="armv7";    Z2_ARCH="android-arm";   CURL_ARCH="arm" ;;
    *)             MH_ARCH="arm64-v8"; Z2_ARCH="android-arm64"; CURL_ARCH="aarch64" ;;
esac

. "$MODDIR/scripts/common.sh"
rm -rf "$TMP"
mkdir -p "$TMP"
PREV_MODE="none"
PREV_STOPPED=0
_upd_cleanup() {
    rm -rf "$TMP"
    rm -f "$RUN_DIR/update.pid"
}
trap '_upd_cleanup' EXIT
trap 'if [ "$PREV_STOPPED" = 1 ] && [ "$PREV_MODE" != "none" ]; then /system/bin/sh "$MODDIR/action.sh" start >/dev/null 2>&1 || true; fi; exit 1' INT TERM
BB=$(find_busybox) || { echo "[ERR] BusyBox not found"; exit 1; }

safe_tar_check() {
    "$BB" tar -tzf "$1" 2>/dev/null | grep -qE '(^/|^\.\./|/\.\./)' && return 1
    return 0
}

dl() {
    _cb=""
    [ -x "$CURL_BIN" ] && _cb="$CURL_BIN" || { command -v curl >/dev/null 2>&1 && _cb="$(command -v curl)"; }
    if [ -n "$_cb" ]; then
        "$_cb" -fsSL --connect-timeout 6 --max-time 90 -o "$2" "$1" 2>/dev/null && return 0
        "$_cb" --doh-url https://dns.google/dns-query --resolve dns.google:443:8.8.8.8 -fsSL --connect-timeout 6 --max-time 90 -o "$2" "$1" 2>/dev/null && return 0
    fi
    "$BB" timeout -k 2 90 "$BB" wget -q -T 10 -O "$2" "$1" >/dev/null 2>&1 && return 0
    case "$1" in
        https://github.com/*|https://api.github.com/*|https://raw.githubusercontent.com/*)
            for m in $GH_MIRRORS; do
                if [ -n "$_cb" ]; then
                    "$_cb" -fsSL --connect-timeout 6 --max-time 90 -o "$2" "${m}$1" 2>/dev/null && return 0
                fi
                "$BB" timeout -k 2 90 "$BB" wget -q -T 10 -O "$2" "${m}$1" >/dev/null 2>&1 && return 0
            done
            ;;
    esac
    return 1
}

MODE="all"
FORCE=0
for arg in "$@"; do
    case "$arg" in
        --force) FORCE=1 ;;
        --check) MODE="check" ;;
        --module) MODE="module" ;;
        --mihomo) MODE="mihomo" ;;
        --zapret2) MODE="zapret2" ;;
        --presets) MODE="presets" ;;
        --zashboard) MODE="zashboard" ;;
    esac
done

rm -rf "$TMP"
mkdir -p "$TMP"
ENGINE_MODE=none
[ -f "$CFG_DIR/zapret2.conf" ] && . "$CFG_DIR/zapret2.conf"
case "$ENGINE_MODE" in
    running) PREV_MODE="$ENGINE_MODE" ;;
    *)
        pidof mihomo >/dev/null 2>&1 && PREV_MODE="running"
        pidof nfqws2 >/dev/null 2>&1 && PREV_MODE="running"
        ;;
esac

update_mihomo() {
    CUR=$("$MH_BIN" -v 2>/dev/null | head -n 1 | grep -oE 'v[0-9]+\.[0-9]+\.[0-9]+' | head -n 1)
    echo "Mihomo current: ${CUR:-unknown}"
    dl "$MH_API" "$TMP/mh.json" || { echo "[ERR] Mihomo GitHub API failed"; return 1; }
    TAG=$(sed -n 's/.*"tag_name":[[:space:]]*"\([^"]*\)".*/\1/p' "$TMP/mh.json" | head -n 1)
    [ -n "$TAG" ] || { echo "[ERR] Cannot parse mihomo tag"; return 1; }
    echo "Mihomo latest: $TAG"
    [ "$MODE" = "check" ] && return 0
    if [ "$CUR" = "$TAG" ] && [ "$FORCE" -ne 1 ]; then
        echo "[OK] Mihomo up to date ($CUR)."
        return 0
    fi
    URL="https://github.com/MetaCubeX/mihomo/releases/download/${TAG}/mihomo-android-${MH_ARCH}-${TAG}.gz"
    dl "$URL" "$TMP/mh.gz" || { echo "[ERR] Mihomo download failed"; return 1; }
    "$BB" gzip -dc "$TMP/mh.gz" > "$TMP/mh_new" && chmod 0755 "$TMP/mh_new"
    [ -s "$TMP/mh_new" ] || { echo "[ERR] Empty mihomo binary"; return 1; }
    if [ -f "$RUN_DIR/config.yaml" ]; then
        "$TMP/mh_new" -t -d "$CFG_DIR" -f "$RUN_DIR/config.yaml" >/dev/null 2>&1 || { echo "[ERR] Config check failed on new mihomo"; return 1; }
    fi
    [ "$PREV_MODE" != "none" ] && [ "$PREV_STOPPED" != 1 ] && sh "$MODDIR/action.sh" stop >/dev/null && PREV_STOPPED=1
    cp -f "$MH_BIN" "$MH_BIN.bak" 2>/dev/null
    mv -f "$TMP/mh_new" "$MH_BIN" && chmod 0755 "$MH_BIN"
    rm -f "$MH_BIN.bak" 2>/dev/null || true
    echo "[OK] Updated mihomo to $TAG"
}

update_z2_core() {
    CUR=$("$Z2_BIN" --version 2>&1 | grep -o 'v[0-9][0-9.]*' | head -n 1)
    echo "Zapret2 current: ${CUR:-unknown}"
    dl "$Z2_API" "$TMP/z2.json" || { echo "[ERR] Zapret2 GitHub API failed"; return 1; }
    TAG=$(grep -o '"tag_name": *"[^"]*"' "$TMP/z2.json" | head -n 1 | sed 's/.*"tag_name": *"\([^"]*\)".*/\1/')
    [ -n "$TAG" ] || { echo "[ERR] Cannot parse zapret2 tag"; return 1; }
    echo "Zapret2 latest: $TAG"
    [ "$MODE" = "check" ] && return 0
    if [ "$CUR" = "$TAG" ] && [ "$FORCE" -ne 1 ]; then
        echo "[OK] Zapret2 up to date ($CUR)."
        return 0
    fi
    TAR_URL="https://github.com/bol-van/zapret2/releases/download/$TAG/zapret2-$TAG.tar.gz"
    dl "$TAR_URL" "$TMP/z2.tar.gz" || { echo "[ERR] Zapret2 download failed"; return 1; }
    mkdir -p "$TMP/z2_ext" && "$BB" tar -xzf "$TMP/z2.tar.gz" -C "$TMP/z2_ext" || return 1
    NEW_BIN=$("$BB" find "$TMP/z2_ext" -path "*/binaries/${Z2_ARCH}/nfqws2" -type f | head -n 1)
    [ -f "$NEW_BIN" ] || { echo "[ERR] ${Z2_ARCH}/nfqws2 not found"; return 1; }
    chmod 0755 "$NEW_BIN" && "$NEW_BIN" --version >/dev/null 2>&1 || return 1
    [ "$PREV_MODE" != "none" ] && [ "$PREV_STOPPED" != 1 ] && sh "$MODDIR/action.sh" stop >/dev/null && PREV_STOPPED=1
    cp -f "$Z2_BIN" "$Z2_BIN.bak" 2>/dev/null
    mv -f "$NEW_BIN" "$Z2_BIN" && chmod 0755 "$Z2_BIN"
    rm -f "$Z2_BIN.bak" 2>/dev/null || true
    LUA_DIR=$("$BB" find "$TMP/z2_ext" -maxdepth 3 -type d -name lua | head -n 1)
    [ -d "$LUA_DIR" ] && mkdir -p "$Z2_DIR/lua" && cp -rf "$LUA_DIR/." "$Z2_DIR/lua/"
    echo "[OK] Updated nfqws2 to $TAG"
}

update_presets() {
    echo "Downloading zapret2 presets & lists..."
    OK_DL=0
    for u in $PRESET_URLS; do
        dl "$u" "$TMP/presets.tar.gz" && { OK_DL=1; break; }
    done
    [ "$OK_DL" = 1 ] || { echo "[ERR] Failed to download presets"; return 1; }
    mkdir -p "$TMP/p_ext" && "$BB" tar -xzf "$TMP/presets.tar.gz" -C "$TMP/p_ext" || return 1
    P_DIR=$("$BB" find "$TMP/p_ext" -type d -name presets | head -n 1)
    [ -d "$P_DIR" ] || return 1
    ROOT_P=$(dirname "$P_DIR")
    mkdir -p "$Z2_DIR/presets" && cp -rf "$ROOT_P/presets/." "$Z2_DIR/presets/"
    "$BB" find "$Z2_DIR/presets" -type f -exec chmod 0644 {} + 2>/dev/null || true
    for d in lua lists bin; do
        if [ -d "$ROOT_P/$d" ]; then
            mkdir -p "$Z2_DIR/$d"
            if [ "$d" = "lua" ]; then
                for _lf in "$ROOT_P/lua"/*; do
                    [ -e "$_lf" ] || continue
                    _lbn="${_lf##*/}"
                    case "$_lbn" in
                        zapret-lib.lua|zapret-antidpi.lua|zapret-auto.lua|zapret-obfs.lua|zapret-pcap.lua|zapret-tests.lua|zapret-wgobfs.lua)
                            [ -f "$Z2_DIR/lua/$_lbn" ] && continue
                            ;;
                    esac
                    cp -rf "$_lf" "$Z2_DIR/lua/"
                done
            else
                cp -rf "$ROOT_P/$d/." "$Z2_DIR/$d/"
            fi
            "$BB" find "$Z2_DIR/$d" -type d -exec chmod 0755 {} + 2>/dev/null || true
            "$BB" find "$Z2_DIR/$d" -type f -exec chmod 0644 {} + 2>/dev/null || true
        fi
    done
    echo "[OK] Updated presets ($(ls "$Z2_DIR/presets" 2>/dev/null | wc -l) total) & hostlists."
    if dl "$TEST_DOM_URL" "$TMP/suite.v2.json" && grep -q '"host"' "$TMP/suite.v2.json" 2>/dev/null; then
        awk '
        BEGIN { print "# NetBypass KSU — Тестовые домены (hyperion-cs/dpi-checkers suite.v2.json)"; print "# Формат: категория|метка|url" }
        /"host"[[:space:]]*:/ {
            id=""; prov=""; host=""
            if (match($0, /"id"[[:space:]]*:[[:space:]]*"[^"]*"/)) {
                id = substr($0, RSTART, RLENGTH); sub(/.*:[[:space:]]*"/, "", id); sub(/"$/, "", id)
            }
            if (match($0, /"provider"[[:space:]]*:[[:space:]]*"[^"]*"/)) {
                prov = substr($0, RSTART, RLENGTH); sub(/.*:[[:space:]]*"/, "", prov); sub(/"$/, "", prov)
            }
            if (match($0, /"host"[[:space:]]*:[[:space:]]*"[^"]*"/)) {
                host = substr($0, RSTART, RLENGTH); sub(/.*:[[:space:]]*"/, "", host); sub(/"$/, "", host)
            }
            if (host != "") {
                cat = "other"
                if (prov == "Cloudflare") cat = "cf"
                else if (prov == "Hetzner") cat = "he"
                else if (prov == "AWS" || prov == "Google Cloud") cat = "aws"
                else if (prov == "DigitalOcean" || prov == "OVH") cat = "do"
                else if (prov == "Fastly" || prov == "Akamai" || prov == "Gcore" || prov == "CDN77") cat = "cdn"
                lbl = host
                printf "%s|%s|https://%s/\n", cat, lbl, host
            }
        }' "$TMP/suite.v2.json" > "$TMP/test_domains.conf"
        if grep -q '|https://' "$TMP/test_domains.conf" 2>/dev/null; then
            {
                grep -E '^(#|yt\||dc\|)' "$CFG_DIR/test_domains.conf" 2>/dev/null || true
                grep -v '^#' "$TMP/test_domains.conf"
            } > "$TMP/test_domains.merged"
            mv -f "$TMP/test_domains.merged" "$CFG_DIR/test_domains.conf"
            chmod 0644 "$CFG_DIR/test_domains.conf" 2>/dev/null || true
            echo "[OK] Updated test domains list from hyperion-cs/dpi-checkers."
        fi
    fi
}

update_zashboard() {
    CUR=""
    [ -f "$ZASH_VER_FILE" ] && CUR=$(tr -d '\r\n' < "$ZASH_VER_FILE" 2>/dev/null)
    echo "Zashboard current: ${CUR:-unknown}"
    dl "$ZASH_API" "$TMP/zash.json" || { echo "[ERR] Zashboard GitHub API failed"; return 1; }
    TAG=$(sed -n 's/.*"tag_name":[[:space:]]*"\([^"]*\)".*/\1/p' "$TMP/zash.json" | head -n 1)
    [ -n "$TAG" ] || { echo "[ERR] Cannot parse Zashboard tag"; return 1; }
    echo "Zashboard latest: $TAG"
    [ "$MODE" = "check" ] && return 0
    if [ "$CUR" = "$TAG" ] && [ "$FORCE" -ne 1 ]; then
        echo "[OK] Zashboard up to date ($CUR)."
        return 0
    fi
    URL="https://github.com/Zephyruso/zashboard/releases/download/${TAG}/dist.zip"
    dl "$URL" "$TMP/zash.zip" || { echo "[ERR] Zashboard download failed"; return 1; }
    mkdir -p "$TMP/zash_ext"
    "$BB" unzip -oq "$TMP/zash.zip" -d "$TMP/zash_ext" || { echo "[ERR] Zashboard unzip failed"; return 1; }
    IDX=$("$BB" find "$TMP/zash_ext" -maxdepth 3 -name index.html -type f | head -n 1)
    [ -f "$IDX" ] || { echo "[ERR] Zashboard index.html not found in archive"; return 1; }
    SRC_UI=$(dirname "$IDX")
    rm -rf "$CFG_DIR/ui.new" "$CFG_DIR/ui.bak"
    mkdir -p "$CFG_DIR/ui.new" && cp -rf "$SRC_UI/." "$CFG_DIR/ui.new/" || { rm -rf "$CFG_DIR/ui.new"; return 1; }
    printf '%s\n' "$TAG" > "$CFG_DIR/ui.new/.version"
    chmod -R 0644 "$CFG_DIR/ui.new" 2>/dev/null || true
    "$BB" find "$CFG_DIR/ui.new" -type d -exec chmod 0755 {} + 2>/dev/null || true
    [ -d "$CFG_DIR/ui" ] && mv "$CFG_DIR/ui" "$CFG_DIR/ui.bak"
    if mv "$CFG_DIR/ui.new" "$CFG_DIR/ui"; then
        rm -rf "$CFG_DIR/ui.bak"
        echo "[OK] Updated Zashboard to $TAG"
    else
        [ -d "$CFG_DIR/ui.bak" ] && mv "$CFG_DIR/ui.bak" "$CFG_DIR/ui"
        echo "[ERR] Failed to replace Zashboard ui dir"
        return 1
    fi
}

update_curl() {
    CUR=$("$CURL_BIN" --version 2>/dev/null | head -n 1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' | head -n 1)
    echo "curl current: ${CUR:-unknown}"
    dl "$CURL_API" "$TMP/curl.json" || { echo "[ERR] curl GitHub API failed"; return 1; }
    TAG=$(sed -n 's/.*"tag_name":[[:space:]]*"\([^"]*\)".*/\1/p' "$TMP/curl.json" | head -n 1)
    [ -n "$TAG" ] || { echo "[ERR] Cannot parse curl tag"; return 1; }
    echo "curl latest: $TAG"
    [ "$MODE" = "check" ] && return 0
    if [ "$CUR" = "${TAG#v}" ] && [ "$FORCE" -ne 1 ]; then
        echo "[OK] curl up to date ($CUR)."
        return 0
    fi
    TAR_URL="https://github.com/stunnel/static-curl/releases/download/${TAG}/curl-linux-${CURL_ARCH}-musl-${TAG}.tar.xz"
    dl "$TAR_URL" "$TMP/curl.tar.xz" || { echo "[ERR] curl download failed"; return 1; }
    mkdir -p "$TMP/curl_ext"
    if ! "$BB" tar -xJf "$TMP/curl.tar.xz" -C "$TMP/curl_ext" 2>/dev/null; then
        if command -v xz >/dev/null 2>&1; then
            xz -dc "$TMP/curl.tar.xz" | "$BB" tar -xf - -C "$TMP/curl_ext" || return 1
        else
            echo "[WARN] xz not supported by BusyBox, skipping curl update"
            return 0
        fi
    fi
    NEW_CURL=$("$BB" find "$TMP/curl_ext" -name curl -type f | head -n 1)
    [ -f "$NEW_CURL" ] || { echo "[ERR] curl binary not found in archive"; return 1; }
    chmod 0755 "$NEW_CURL" && "$NEW_CURL" --version >/dev/null 2>&1 || return 1
    cp -f "$NEW_CURL" "$CURL_BIN.new" && chmod 0755 "$CURL_BIN.new" && mv -f "$CURL_BIN.new" "$CURL_BIN"
    echo "[OK] Updated curl to $TAG"
}

update_module() {
    CUR_VER=$(sed -n 's/^version=//p' "$MODDIR/module.prop" 2>/dev/null | head -n 1)
    CUR_CODE=$(sed -n 's/^versionCode=//p' "$MODDIR/module.prop" 2>/dev/null | head -n 1)
    echo "Module current: ${CUR_VER:-unknown} (code ${CUR_CODE:-0})"
    dl "$MOD_UPD_URL" "$TMP/mod_upd.json" || { echo "[ERR] Module update.json fetch failed"; return 1; }
    NEW_VER=$(sed -n 's/.*"version":[[:space:]]*"\([^"]*\)".*/\1/p' "$TMP/mod_upd.json" | head -n 1)
    NEW_CODE=$(sed -n 's/.*"versionCode":[[:space:]]*\([0-9]*\).*/\1/p' "$TMP/mod_upd.json" | head -n 1)
    SCRIPTS_URL=$(sed -n 's/.*"scriptsUrl":[[:space:]]*"\([^"]*\)".*/\1/p' "$TMP/mod_upd.json" | head -n 1)
    [ -n "$NEW_VER" ] && [ -n "$NEW_CODE" ] || { echo "[ERR] Cannot parse update.json"; return 1; }
    echo "Module latest: $NEW_VER (code $NEW_CODE)"
    [ "$MODE" = "check" ] && return 0
    if [ "${NEW_CODE:-0}" -le "${CUR_CODE:-0}" ] && [ "$FORCE" -ne 1 ]; then
        echo "[OK] Module up to date ($CUR_VER)."
        return 0
    fi
    [ -n "$SCRIPTS_URL" ] || { echo "[ERR] scriptsUrl missing in update.json"; return 1; }
    case "$SCRIPTS_URL" in
        https://github.com/unknownpeace/netbypass-ksu/releases/download/*) ;;
        *) echo "[ERR] Untrusted scriptsUrl: $SCRIPTS_URL"; return 1 ;;
    esac
    dl "$SCRIPTS_URL" "$TMP/scripts.tar.gz" || { echo "[ERR] Module scripts download failed"; return 1; }
    safe_tar_check "$TMP/scripts.tar.gz" || { echo "[ERR] Unsafe paths in scripts archive"; return 1; }
    mkdir -p "$TMP/mod_ext"
    "$BB" tar -xzf "$TMP/scripts.tar.gz" -C "$TMP/mod_ext" || { echo "[ERR] Module scripts unpack failed"; return 1; }
    [ -s "$TMP/mod_ext/module.prop" ] && [ -s "$TMP/mod_ext/action.sh" ] && [ -s "$TMP/mod_ext/scripts/common.sh" ] && [ -s "$TMP/mod_ext/scripts/mihomo.sh" ] && [ -s "$TMP/mod_ext/scripts/diag.sh" ] || {
        echo "[ERR] Incomplete scripts archive"
        return 1
    }
    for _sf in "$TMP/mod_ext"/*.sh "$TMP/mod_ext/scripts"/*.sh; do
        [ -f "$_sf" ] || continue
        /system/bin/sh -n "$_sf" >/dev/null 2>&1 || { echo "[ERR] Syntax check failed: ${_sf##*/}"; return 1; }
    done
    if [ "$PREV_MODE" != "none" ] && [ "$PREV_STOPPED" != 1 ]; then
        /system/bin/sh "$MODDIR/action.sh" stop >/dev/null || { echo "[ERR] Failed to stop running engine before update"; return 1; }
        PREV_STOPPED=1
    fi
    for _f in module.prop action.sh service.sh customize.sh uninstall.sh update.sh; do
        if [ -f "$TMP/mod_ext/$_f" ]; then
            cp -f "$TMP/mod_ext/$_f" "$MODDIR/$_f.new" && mv -f "$MODDIR/$_f.new" "$MODDIR/$_f" || { rm -f "$MODDIR/$_f.new"; echo "[ERR] Failed to copy $_f"; return 1; }
        fi
    done
    if [ -d "$TMP/mod_ext/scripts" ]; then
        mkdir -p "$MODDIR/scripts"
        cp -rf "$TMP/mod_ext/scripts/." "$MODDIR/scripts/" || { echo "[ERR] Failed to copy scripts/"; return 1; }
    fi
    if [ -d "$TMP/mod_ext/webroot" ]; then
        mkdir -p "$MODDIR/webroot"
        cp -rf "$TMP/mod_ext/webroot/." "$MODDIR/webroot/" || { echo "[ERR] Failed to copy webroot/"; return 1; }
    fi
    for _cf in config.template.yaml test_domains.conf; do
        if [ -f "$TMP/mod_ext/config/$_cf" ]; then
            cp -f "$TMP/mod_ext/config/$_cf" "$CFG_DIR/$_cf" || { echo "[ERR] Failed to copy $_cf"; return 1; }
        fi
    done
    chmod 0644 "$MODDIR/module.prop" "$CFG_DIR/config.template.yaml" "$CFG_DIR/test_domains.conf" 2>/dev/null || true
    chmod -R 0644 "$MODDIR/webroot" 2>/dev/null || true
    find "$MODDIR/webroot" -type d -exec chmod 0755 {} + 2>/dev/null || true
    chmod 0755 "$MODDIR"/*.sh "$MODDIR/scripts"/*.sh 2>/dev/null || true
    echo "[OK] Updated module scripts to $NEW_VER (code $NEW_CODE)"
}

RC=0
case "$MODE" in
    check)     update_module || RC=1; update_mihomo || RC=1; update_z2_core || RC=1; update_zashboard || RC=1; update_curl || RC=1 ;;
    module)    update_module || RC=1 ;;
    mihomo)    update_mihomo || RC=1 ;;
    zapret2)   update_z2_core || RC=1 ;;
    presets)   update_presets || RC=1 ;;
    zashboard) update_zashboard || RC=1 ;;
    curl)      update_curl || RC=1 ;;
    all|*)     update_presets || RC=1; update_module || RC=1; update_mihomo || RC=1; update_z2_core || RC=1; update_zashboard || RC=1; update_curl || RC=1 ;;
esac

rm -rf "$TMP"
if [ "$MODE" != "check" ] && [ "$PREV_MODE" != "none" ]; then
    echo "Restoring active engine..."
    sh "$MODDIR/action.sh" start
fi
exit "$RC"
