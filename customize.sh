#!/system/bin/sh
ui_print "- Installing NetBypass KSU (Mihomo + Zapret2)..."
chown -R 0:0 "$MODPATH"
find "$MODPATH" -type d -exec chmod 0755 {} +
find "$MODPATH" -type f -exec chmod 0644 {} +
chmod 0755 "$MODPATH/bin/mihomo" "$MODPATH/bin/nfqws2" "$MODPATH/action.sh" "$MODPATH/service.sh" "$MODPATH/uninstall.sh" "$MODPATH/update.sh"
chmod 0755 "$MODPATH/scripts"/*.sh

mkdir -p /data/adb/netbypass_ksu
if [ -f /data/adb/modules/netbypass_ksu/config/zapret2.conf ]; then
    ui_print "- Preserving existing zapret2.conf"
    cp -f /data/adb/modules/netbypass_ksu/config/zapret2.conf "$MODPATH/config/zapret2.conf"
fi
if [ -d /data/adb/modules/netbypass_ksu/zapret2/presets ]; then
    for pf in /data/adb/modules/netbypass_ksu/zapret2/presets/*.txt; do
        [ -f "$pf" ] || continue
        [ -f "$MODPATH/zapret2/presets/${pf##*/}" ] || cp -f "$pf" "$MODPATH/zapret2/presets/"
    done
fi
if [ -s /data/adb/netbypass_ksu/sub.url ]; then
    ui_print "- Keeping existing /data/adb/netbypass_ksu/sub.url"
else
    ui_print "- Note: Set Mihomo subscription URL in WebUI or /data/adb/netbypass_ksu/sub.url"
fi

ui_print "- NetBypass KSU installed! Open WebUI or Action to start."
