#!/system/bin/sh
# PianoMax - boot health probe and transient lock cleanup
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

rmdir "$PM_DIR/.reclaim" 2>/dev/null || true
rm -f "$PM_DIR/.restore_retry" "$PM_DIR/.writer" "$PM_STATE" "$PM_STATE.tmp" "$PM_DIR/.override" "$PM_DIR/.override.tmp"
rm -f "$PM_DIR/.refresh_cache" "$PM_DIR/.heartbeat" "$PM_DIR/.ladder-policy0" "$PM_DIR/.ladder-policy6"

# No early GPU changes before policy and recovery checks.
exit 0
