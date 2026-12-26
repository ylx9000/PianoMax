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
if [ -x "$PM_DIR/bin/pm-fast" ]; then
    "$PM_DIR/bin/pm-fast" daemon </dev/null >/dev/null 2>&1 &
fi
if [ -f "$PM_DIR/manager.apk" ] && pm path android >/dev/null 2>&1 && ! pm path com.pianomax.app >/dev/null 2>&1; then
    _ilock=/dev/.pianomax-apk-install.lock
    if mkdir "$_ilock" 2>/dev/null; then
        _apk_hash=$(sha256sum "$PM_DIR/manager.apk" 2>/dev/null | cut -d' ' -f1)
        _old_hash=$(cat "$PM_PERSIST/.apk_sha256" 2>/dev/null)
        if [ -z "$_old_hash" ]; then
            _apk_sz=$(wc -c < "$PM_DIR/manager.apk" 2>/dev/null)
            _apk_sz=${_apk_sz##* }
            if [ -n "$_apk_sz" ] && pm install -r -i com.android.shell -S "$_apk_sz" < "$PM_DIR/manager.apk" >/dev/null 2>&1; then
                mkdir -p -m 700 "$PM_PERSIST" 2>/dev/null || true
                [ -n "$_apk_hash" ] && pm_atomic "$PM_PERSIST/.apk_sha256" "$_apk_hash"
                pm_logn "manager_apk: installed from boot_completed"
            fi
        fi
        rmdir "$_ilock" 2>/dev/null || true
    fi
fi
if [ -x "$PM_DIR/bin/pm-fast" ] && pm path com.pianomax.app >/dev/null 2>&1; then
    "$PM_DIR/bin/pm-fast" sync-auth >/dev/null 2>&1 || true
fi

(
    while true; do
        sleep 30
        [ -f "$PM_DIR/guard.sh" ] || exit 0
        [ -f "$PM_DIR/disable" ] && exit 0
        if [ -x "$PM_DIR/bin/pm-fast" ] && ! pgrep -f 'pm-fast daemon' >/dev/null 2>&1; then
            pm_logw "watchdog: pm-fast daemon gone, restarting"
            "$PM_DIR/bin/pm-fast" daemon </dev/null >/dev/null 2>&1 &
        fi
        [ -f "$PM_OFF" ] && continue
        if pm_guard_up && [ ! -f "$PM_DIR/.restore_pending" ] && ! pm_guard_healthy >/dev/null 2>&1 && ! pm_writer_active; then
            pm_logw "watchdog: guard gone, restarting"
            pm_guard_start >/dev/null 2>&1
        fi
    done
) </dev/null >/dev/null 2>&1 &

exit 0
