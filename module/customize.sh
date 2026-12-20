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
# Preserve pending recovery evidence on upgrade.
_old=/data/adb/modules/pianomax
if [ -f "$_old/module.prop" ] && [ "$_old" != "$MODPATH" ]; then
    [ -f /data/adb/modules/.pianomax_off ] || abort "! Restore and switch off the existing module before upgrading"
    if [ -f "$_old/.profile" ]; then
        IFS= read -r _profile < "$_old/.profile"
        case "$_profile" in
            省电|均衡|性能|极限|狂暴) printf '%s\n' "$_profile" > "$MODPATH/.profile" || abort "! Cannot preserve profile" ;;
        esac
    fi
fi
for _state in /data/adb/.pianomax/secure.* /data/adb/.pianomax/system.* /data/adb/.pianomax/global.*; do
    [ ! -s "$_state" ] || abort "! Old settings still require restoration"
done
for _latch in .restore_pending .tripped .stage .level .applying .config_pending .module_tweaks .thermal_mode; do
    if [ -f "/data/adb/modules/pianomax/$_latch" ]; then
        abort "! Resolve outstanding recovery on the existing installation before upgrading"
    fi
done
[ ! -e /data/adb/.pianomax/joyose_disabled ] && [ ! -e /data/adb/.pianomax/thermal ] || abort "! Existing thermal backup requires recovery first"

ui_print "- PianoMax for Xiaomi Pad 8 Pro (piano / SM8750P)"
ui_print "- Overdrive changes vendor thermal policies. Stop on abnormal heat or power draw."
ui_print "- CPU 3532800 / 4320000, GPU up to 1100 MHz, DDR 4761000, LLCC 1211000"
ui_print "- balanced by default: 5 presets (powersave/balanced/performance/extreme/overdrive)"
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
