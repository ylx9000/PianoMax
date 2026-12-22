#!/system/bin/sh
# PianoMax - boot recovery and stale snapshot cleanup
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.

. "$(dirname "$0")/lib/common.sh"
PM_COMP=boot

[ -f "$PM_DIR/disable" ] && exit 0
[ "$(getprop ro.product.device)" = "piano" ] || exit 0

# Never touch GPU thermal state at early boot. Keep late service available for rollback.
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
    touch "$PM_OFF" || exit 1
    pm_atomic "$PM_DIR/.ota_detected" "$_prev_rom -> $_cur_rom" || exit 1
    pm_logw "ota_guard: rom changed $_prev_rom -> $_cur_rom, scheduled restore"
    exit 0
fi
if [ ! -f "$PM_OFF" ]; then
    touch "$PM_DIR/.boot_probe"
fi

rm -f "$PM_DIR/.writer" "$PM_STATE" "$PM_STATE.tmp" "$PM_DIR/.override" "$PM_DIR/.override.tmp"
rm -f "$PM_DIR/.refresh_cache" "$PM_DIR/.heartbeat" "$PM_DIR/.ladder-policy0" "$PM_DIR/.ladder-policy6"

exit 0
