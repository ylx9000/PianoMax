#!/system/bin/sh
# PianoMax - post-boot watchdog (KernelSU)
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.

. "$(dirname "$0")/lib/common.sh"
PM_COMP=boot

[ -f "$PM_DIR/disable" ] && exit 0
[ "$(getprop ro.product.device)" = "piano" ] || exit 0

sleep 30
pm_logd "boot_completed: check"

if pm_guard_up && [ ! -f "$PM_DIR/.restore_pending" ] && ! pm_guard_healthy >/dev/null 2>&1 && ! pm_writer_active; then
    pm_logw "boot_completed: guard missing, restarting"
    pm_guard_start >/dev/null 2>&1
fi

(
    while true; do
        sleep 30
        [ -f "$PM_DIR/guard.sh" ] || exit 0
        [ -f "$PM_DIR/disable" ] && exit 0
        [ -f "$PM_OFF" ] && continue
        if pm_guard_up && [ ! -f "$PM_DIR/.restore_pending" ] && ! pm_guard_healthy >/dev/null 2>&1 && ! pm_writer_active; then
            pm_logw "watchdog: guard gone, restarting"
            pm_guard_start >/dev/null 2>&1
        fi
    done
) </dev/null >/dev/null 2>&1 &

exit 0
