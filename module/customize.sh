#!/system/bin/sh
# PianoMax - install hook
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.

umask 022
DEV=$(getprop ro.product.device 2>/dev/null)
if [ "$DEV" != "piano" ]; then
    abort "! PianoMax is only for Xiaomi Pad 8 Pro (piano), detected: $DEV"
fi

chmod 755 "$MODPATH"/*.sh 2>/dev/null
chmod 755 "$MODPATH"/lib/*.sh 2>/dev/null
chmod 755 "$MODPATH/webroot" "$MODPATH/webroot/control.sh" 2>/dev/null
# Preserve unfinished recovery evidence; otherwise carry profile forward and clear stale cooldown latches.
_old=/data/adb/modules/pianomax
if [ -f "$_old/module.prop" ] && [ "$_old" != "$MODPATH" ]; then
    for _pending in .restore_pending .applying; do
        if [ -f "$_old/$_pending" ]; then
            abort "! Resolve pending restore on the existing installation before upgrading"
        fi
    done
    if [ -f "$_old/.profile" ]; then
        IFS= read -r _profile < "$_old/.profile"
        case "$_profile" in
            省电|均衡|性能|极限|狂暴) printf '%s\n' "$_profile" > "$MODPATH/.profile" || abort "! Cannot preserve profile" ;;
        esac
    fi
    # Rebuild from the chosen preset, respecting explicit opt-outs on upgrade.
    # Never modify the running installation while staging an update.
    if [ "$_profile" = 狂暴 ]; then
        if [ "$(cat "$_old/.nolimit" 2>/dev/null)" = 0 ]; then
            echo 0 > "$MODPATH/.nolimit" || abort "! Cannot preserve no-throttling preference"
        fi
        _zones=$(cat "$_old/.zones" 2>/dev/null)
        case "$_zones" in
            kernel|module) echo "$_zones" > "$MODPATH/.zones" || abort "! Cannot preserve thermal policy" ;;
        esac
    fi
    # A migrated installation must restore old persistent settings before activation.
    touch "$MODPATH/.restore_pending" || abort "! Cannot schedule recovery"
fi
[ -s "$MODPATH/.profile" ] || echo 均衡 > "$MODPATH/.profile" || abort "! Cannot initialize profile"
rm -f "$MODPATH/.tripped" "$MODPATH/.stage" "$MODPATH/.level" "$MODPATH/.ota_detected" 2>/dev/null || true
_cur_rom=$(getprop ro.build.version.incremental 2>/dev/null)
if [ -n "$_cur_rom" ]; then
    printf '%s\n' "$_cur_rom" > "$MODPATH/.last_rom" 2>/dev/null || true
fi

ui_print "- PianoMax for Xiaomi Pad 8 Pro (piano / SM8750P)"
ui_print "- CPU 3532800 / 4320000, GPU up to 1100 MHz, DDR 4761000, LLCC 1211000"
ui_print "- Fresh install: Balanced. Selected profile: $(cat "$MODPATH/.profile")"
ui_print "- Overdrive keeps full clocks with optional no-throttling & 25C spoof. Risk of overheating."
[ ! -e "$MODPATH/.restore_pending" ] || ui_print "- Upgrade: restore first, stay off until enabled in WebUI"
ui_print "- open the WebUI from the KernelSU module card to configure"

if [ -f "$MODPATH/lib/common.sh" ]; then
    PM_DIR=$MODPATH
    . "$MODPATH/lib/common.sh"
    PM_ENV=$(pm_detect_root)
    PM_MGR=${PM_ENV%%|*}
    case "$PM_MGR" in
        ksu)        ui_print "- manager: KernelSU ($PM_ENV)" ;;
        apatch)     ui_print "- manager: APatch ($PM_ENV)" ;;
        magisk)     ui_print "- manager: Magisk ($PM_ENV)" ;;
        rootonly)   ui_print "- manager: none, bare root; supervisor features will be limited" ;;
        *)          ui_print "- manager: unrecognized ($PM_ENV); continuing with standard paths" ;;
    esac
fi

for _md in /data/adb/modules/*; do
    [ -d "$_md" ] || continue
    _mid=${_md##*/}
    [ "$_mid" = "pianomax" ] && continue
    [ -f "$_md/disable" ] || [ -f "$_md/remove" ] && continue
    _hit=""
    for _sub in "$_md/system" "$_md/vendor" "$_md/odm"; do
        [ -d "$_sub" ] || continue
        _hit=$(find "$_sub" -type f \( -name '*thermal*' -o -name 'perfboostsconfig.xml' \) 2>/dev/null | head -n 1)
        [ -n "$_hit" ] && break
    done
    if [ -n "$_hit" ]; then
        ui_print "! WARNING: potential conflicting module detected: $_mid"
    fi
done
