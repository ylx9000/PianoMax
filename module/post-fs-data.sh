#!/system/bin/sh
# PianoMax - boot recovery, OTA pre-unlock, cold boot GPU ladder unlock & stale cleanup
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.

. "$(dirname "$0")/lib/common.sh"
PM_COMP=boot

[ -f "$PM_DIR/disable" ] && exit 0
[ "$(getprop ro.product.device)" = "piano" ] || exit 0

rm -f "$PM_DIR/.writer"
rmdir "$PM_DIR/.lock_gc" 2>/dev/null || true
if [ -f "$PM_DIR/.boot_probe" ] || [ -f "$PM_DIR/.applying" ]; then
    touch "$PM_OFF" "$PM_DIR/.restore_pending" || exit 1
    rm -f "$PM_DIR/.boot_probe"
    pm_logw "boot_guard: interrupted startup, restore only"
    exit 0
fi
_cur_rom=$(getprop ro.build.version.incremental 2>/dev/null)
_prev_rom=$(pm_cat "$PM_DIR/.last_rom")
if [ -n "$_cur_rom" ] && [ -n "$_prev_rom" ] && [ "$_cur_rom" != "$_prev_rom" ]; then
    chattr -i /data/vendor/thermal /data/vendor/thermal/config /data/vendor/thermal/config/thermal-*.conf 2>/dev/null || true
    touch "$PM_OFF" || exit 1
    pm_atomic "$PM_DIR/.ota_detected" "$_prev_rom -> $_cur_rom" || exit 1
    pm_logw "ota_guard: rom changed $_prev_rom -> $_cur_rom, unlocked thermal files for safe revert"
    exit 0
fi
if [ ! -f "$PM_OFF" ]; then
    touch "$PM_DIR/.boot_probe" 2>/dev/null || true
fi
rm -f "$PM_DIR/.writer" "$PM_STATE" "$PM_STATE.tmp" "$PM_HEARTBEAT" "$PM_DIR/.state" "$PM_DIR/.state.tmp" "$PM_DIR/.override" "$PM_DIR/.override.tmp"
rm -f "$PM_DIR/.refresh_cache" "$PM_DIR/.heartbeat" "$PM_DIR/.ladder-policy0" "$PM_DIR/.ladder-policy6"

[ -f "$PM_OFF" ] && exit 0
# Respect kernel thermal policy on powersave/balanced; unlock cold-boot GPU ladder in module mode.
[ "$(pm_zones_kernel)" = no ] || exit 0
[ -d "$GPU" ] || exit 0

tp=$(pm_cat "$GPU/thermal_pwrlevel")
if [ "$tp" != "0" ]; then
    echo 0 2>/dev/null > "$GPU/thermal_pwrlevel"
    tp=$(pm_cat "$GPU/thermal_pwrlevel")
fi
if [ "$tp" = "0" ]; then
    pm_write_node "$GPU/max_pwrlevel" 0 || { pm_logw "gpu_ladder: rejected"; exit 0; }
    pm_logn "gpu_ladder: cold boot opened (tp=0)"
else
    pm_logd "gpu_prewarm: tp=$tp"
fi
