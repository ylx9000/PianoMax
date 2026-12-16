#!/system/bin/sh
# PianoMax - cold boot GPU ladder unlock
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.
#
# Runs before zygote while thermal_pwrlevel is still 0 so the 1100 MHz bin
# stays exposed in the devfreq ladder.

. "$(dirname "$0")/lib/common.sh"
PM_COMP=boot

[ -f "$PM_DIR/disable" ] && exit 0
[ -f "$PM_OFF" ] && exit 0
[ "$(getprop ro.product.device)" = "piano" ] || exit 0

rm -f "$PM_STATE" "$PM_STATE.tmp" "$PM_DIR/.override" "$PM_DIR/.override.tmp"

[ -d "$GPU" ] || exit 0

tp=$(pm_cat "$GPU/thermal_pwrlevel")
pm_logd "gpu_prewarm: tp=$tp"

if [ "$tp" != "0" ]; then
    echo 0 > "$GPU/thermal_pwrlevel" 2>/dev/null
    sleep 1
    tp=$(pm_cat "$GPU/thermal_pwrlevel")
fi

if [ "$tp" = "0" ]; then
    # Open only max_pwrlevel so devfreq can still idle down before service.sh runs.
    echo 0 > "$GPU/max_pwrlevel" 2>/dev/null
    pm_logn "gpu_ladder: opened (all rungs exposed)"
else
    pm_logd "gpu_prewarm: tp already latched at $tp"
fi