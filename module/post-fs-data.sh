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
_cur_rom=$(getprop ro.build.version.incremental 2>/dev/null)
_prev_rom=$(pm_cat "$PM_DIR/.last_rom")
rm -f "$PM_DIR/.writer"
rmdir "$PM_DIR/.lock_gc" 2>/dev/null || true
if [ -n "$_cur_rom" ] && [ -n "$_prev_rom" ] && [ "$_cur_rom" != "$_prev_rom" ]; then
    chattr -i /data/vendor/thermal /data/vendor/thermal/config /data/vendor/thermal/config/thermal-*.conf 2>/dev/null || true
    touch "$PM_OFF" || exit 1
    pm_atomic "$PM_DIR/.ota_detected" "$_prev_rom -> $_cur_rom" || exit 1
    pm_logw "ota_guard: rom changed $_prev_rom -> $_cur_rom, unlocked thermal files for safe revert"
    exit 0
fi
if [ ! -f "$PM_OFF" ]; then
    touch "$PM_DIR/.boot_probe"
fi

rm -f "$PM_DIR/.writer" "$PM_STATE" "$PM_STATE.tmp" "$PM_DIR/.override" "$PM_DIR/.override.tmp"
rm -f "$PM_DIR/.refresh_cache" "$PM_DIR/.heartbeat" "$PM_DIR/.ladder-policy0" "$PM_DIR/.ladder-policy6"

[ -f "$PM_OFF" ] && exit 0
# Respect the default kernel policy before Android starts.
[ "$(pm_zones_kernel)" = no ] || exit 0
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
