#!/system/bin/sh
# PianoMax - cold boot GPU ladder unlock & stale snapshot cleanup
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.

. "$(dirname "$0")/lib/common.sh"
PM_COMP=boot

[ -f "$PM_DIR/disable" ] && exit 0
[ "$(getprop ro.product.device)" = "piano" ] || exit 0

if [ -f "$PM_DIR/.boot_probe" ]; then
    rm -f "$PM_DIR/.boot_probe"
    touch "$PM_DIR/disable"
    pm_logw "boot_guard: previous boot did not complete, module disabled"
    exit 0
fi
if [ ! -f "$PM_OFF" ]; then
    touch "$PM_DIR/.boot_probe"
fi

rm -f "$PM_DIR/.writer" "$PM_STATE" "$PM_STATE.tmp" "$PM_DIR/.override" "$PM_DIR/.override.tmp"
rm -f "$PM_DIR/.refresh_cache" "$PM_DIR/.heartbeat" "$PM_DIR/.ladder-policy0" "$PM_DIR/.ladder-policy6"

[ -f "$PM_OFF" ] && exit 0
[ -d "$GPU" ] || exit 0

tp=$(pm_cat "$GPU/thermal_pwrlevel")
if [ "$tp" != "0" ]; then
    echo 0 > "$GPU/thermal_pwrlevel" 2>/dev/null
    tp=$(pm_cat "$GPU/thermal_pwrlevel")
fi
if [ "$tp" = "0" ]; then
    echo 0 > "$GPU/max_pwrlevel" 2>/dev/null
    pm_logn "gpu_ladder: cold boot opened (tp=0)"
else
    pm_logd "gpu_prewarm: tp=$tp"
fi
