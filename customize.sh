#!/system/bin/sh
MOD_VER=$(sed -n 's/^version=//p' "$MODPATH/module.prop" 2>/dev/null)
ui_print "- Installing NetBypass KSU ${MOD_VER:-v2.7} (Mihomo + Zapret2)..."
ARCH=$(uname -m 2>/dev/null)
case "$ARCH" in
    aarch64|arm64) ;;
    *) ui_print "! [WARN] Architecture $ARCH detected (bundled binaries target arm64)" ;;
esac

if command -v iptables >/dev/null 2>&1; then
    iptables -w 3 -t mangle -N Z2_INST_PROBE 2>/dev/null
    if iptables -w 3 -t mangle -A Z2_INST_PROBE -p tcp --dport 1 -j NFQUEUE --queue-num 200 --queue-bypass >/dev/null 2>&1; then
        ui_print "- Kernel xt_NFQUEUE: OK"
    else
        ui_print "! [WARN] Kernel lacks xt_NFQUEUE! Zapret2 DPI bypass needs xt_NFQUEUE (Mihomo VPN still works)."
    fi
    iptables -w 3 -t mangle -F Z2_INST_PROBE 2>/dev/null
    iptables -w 3 -t mangle -X Z2_INST_PROBE 2>/dev/null
fi

chown -R 0:0 "$MODPATH"
find "$MODPATH" -type d -exec chmod 0755 {} +
find "$MODPATH" -type f -exec chmod 0644 {} +
chmod 0755 "$MODPATH/bin/mihomo" "$MODPATH/bin/nfqws2" "$MODPATH/bin/curl" "$MODPATH/action.sh" "$MODPATH/service.sh" "$MODPATH/uninstall.sh" "$MODPATH/update.sh"
chmod 0755 "$MODPATH/scripts"/*.sh

mkdir -p /data/adb/netbypass_ksu
chmod 0700 /data/adb/netbypass_ksu 2>/dev/null || true
chmod 0600 /data/adb/netbypass_ksu/sub.url /data/adb/netbypass_ksu/nodes.txt 2>/dev/null || true
rm -f /data/adb/netbypass_ksu/config.hybrid.yaml
if [ -s /data/adb/modules/netbypass_ksu/config/zapret2.conf ]; then
    ui_print "- Preserving & migrating existing zapret2.conf"
    _tmp_conf="$MODPATH/config/zapret2.conf.mig.$$"
    sed -e 's/^BOOT_MODE=mihomo$/BOOT_MODE=auto/' \
        -e 's/^BOOT_MODE=zapret2$/BOOT_MODE=auto/' \
        -e 's/^BOOT_MODE=hybrid$/BOOT_MODE=auto/' \
        -e 's/^ENGINE_MODE=mihomo$/ENGINE_MODE=running/' \
        -e 's/^ENGINE_MODE=zapret2$/ENGINE_MODE=running/' \
        -e 's/^ENGINE_MODE=hybrid$/ENGINE_MODE=running/' \
        -e '/^Z2_DOH=/d' \
        /data/adb/modules/netbypass_ksu/config/zapret2.conf > "$_tmp_conf"
    if [ -s "$_tmp_conf" ] && /system/bin/sh -n "$_tmp_conf" >/dev/null 2>&1; then
        mv -f "$_tmp_conf" "$MODPATH/config/zapret2.conf"
        chmod 0644 "$MODPATH/config/zapret2.conf"
    else
        rm -f "$_tmp_conf"
        ui_print "! [WARN] Old zapret2.conf invalid, using default"
    fi
fi
if [ -d /data/adb/modules/netbypass_ksu/zapret2/presets ]; then
    for pf in /data/adb/modules/netbypass_ksu/zapret2/presets/*.txt; do
        [ -f "$pf" ] || continue
        if [ ! -f "$MODPATH/zapret2/presets/${pf##*/}" ]; then
            cp -f "$pf" "$MODPATH/zapret2/presets/"
            chmod 0644 "$MODPATH/zapret2/presets/${pf##*/}"
        fi
    done
fi
if [ -s /data/adb/netbypass_ksu/sub.url ]; then
    ui_print "- Keeping existing /data/adb/netbypass_ksu/sub.url"
else
    ui_print "- Note: Set Mihomo subscription URL in WebUI or /data/adb/netbypass_ksu/sub.url"
fi

ui_print "- NetBypass KSU installed! Open WebUI or Action to start."
