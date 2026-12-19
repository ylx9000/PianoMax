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
# Clear stale trip/restore latches from previous builds on upgrade.
rm -f /data/adb/modules/pianomax/.restore_pending /data/adb/modules/pianomax/.tripped /data/adb/modules/pianomax/.stage /data/adb/modules/pianomax/.level "$MODPATH/.restore_pending" "$MODPATH/.tripped" 2>/dev/null || true

ui_print "- PianoMax for Xiaomi Pad 8 Pro (piano / SM8750P)"
ui_print "- CPU 3532800 / 4320000, GPU up to 1100 MHz, DDR 4761000, LLCC 1211000"
ui_print "- overdrive by default: 5 presets (powersave/balanced/performance/extreme/overdrive)"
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
