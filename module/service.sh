#!/system/bin/sh
# PianoMax - late_start service
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.

. "$(dirname "$0")/lib/common.sh"
PM_COMP=service

[ -f "$PM_DIR/disable" ] && exit 0

i=0
while [ "$(getprop sys.boot_completed)" != "1" ]; do
    sleep 2
    i=$((i + 1))
    [ $i -gt 150 ] && { pm_logw "boot_wait: gave up after 150 rounds"; exit 0; }
done

sleep 8
[ -f "$PM_DIR/disable" ] && exit 0

[ "$(getprop ro.product.device)" = "piano" ] || exit 0

chmod 755 "$PM_DIR"/*.sh "$PM_DIR"/lib/*.sh 2>/dev/null
sh "$PM_DIR/tune.sh" apply >/dev/null 2>&1
if pm_guard_up && [ ! -f "$PM_DIR/.restore_pending" ]; then
    pm_guard_pid >/dev/null 2>&1 || pm_guard_start >/dev/null 2>&1
fi
pm_logn "up: guard=$(pm_guard_pid 2>/dev/null || echo down)"

(
    sleep 40
    rm -f "$PM_DIR/.boot_probe"
) </dev/null >/dev/null 2>&1 &

# On KernelSU and APatch, boot-completed.sh runs the watchdog; keep this fallback for Magisk.
if { [ -d /data/adb/ksu ] || [ -d /data/adb/ap ]; } && [ -f "$PM_DIR/boot-completed.sh" ]; then
    pm_logd "watchdog: boot-completed.sh owns the loop on KSU/APatch"
else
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
fi
