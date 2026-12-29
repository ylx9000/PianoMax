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

# Record clean cold-boot idle min freqs before any touch boost or profile switch.
mkdir -p -m 700 /dev/.pianomax-boot-min 2>/dev/null || true
chmod 700 /dev/.pianomax-boot-min 2>/dev/null || true
_bm0=$(cat "$CFG/policy0/scaling_min_freq" 2>/dev/null)
if ! pm_num "$_bm0" || [ "$_bm0" -le 0 ] || [ "$_bm0" -gt 1152000 ]; then _bm0=556800; fi
printf '%s\n' "$_bm0" > /dev/.pianomax-boot-min/policy0 2>/dev/null || true
_bm6=$(cat "$CFG/policy6/scaling_min_freq" 2>/dev/null)
if ! pm_num "$_bm6" || [ "$_bm6" -le 0 ] || [ "$_bm6" -gt 1401600 ]; then _bm6=1017600; fi
printf '%s\n' "$_bm6" > /dev/.pianomax-boot-min/policy6 2>/dev/null || true

chmod 755 "$PM_DIR"/*.sh "$PM_DIR"/lib/*.sh 2>/dev/null
chmod 755 "$PM_DIR/bin" "$PM_DIR/bin/pm-fast" 2>/dev/null
chmod 644 "$PM_DIR/manager.apk" "$PM_DIR/launcher.png" 2>/dev/null
_cur_rom=$(getprop ro.build.version.incremental 2>/dev/null)
if [ -f "$PM_DIR/.restore_pending" ] || [ -f "$PM_DIR/.applying" ] ||
   { [ -d "$PM_PERSIST/thermal" ] && [ ! -f "$PM_DIR/.thermal_mode" ]; } ||
   { [ -f "$PM_DIR/.thermal_mode" ] && [ ! -d "$PM_PERSIST/thermal" ]; }; then
    sh "$PM_DIR/tune.sh" off >/dev/null || exit 1
    pm_state_rebuild || exit 1
    pm_logw "boot_recovery: restored, left off"
fi
if [ -f "$PM_DIR/.ota_detected" ]; then
    _ota_info=$(pm_cat "$PM_DIR/.ota_detected")
    if ! sh "$PM_DIR/tune.sh" off >/dev/null 2>&1; then
        pm_loge "ota_guard: recovery incomplete, module remains off"
        exit 1
    fi
    rm -f "$PM_TARGET" "$PM_DIR/.spoof"
    pm_state_rebuild balanced || exit 1
    [ -n "$_cur_rom" ] && pm_atomic "$PM_DIR/.last_rom" "$_cur_rom" || exit 1
    rm -f "$PM_DIR/.ota_detected"
    pm_logw "ota_guard: restored after OTA ($_ota_info), left off"
fi
# Start persistent root HTTP daemon early so companion App connects immediately after boot.
if [ -x "$PM_DIR/bin/pm-fast" ]; then
    "$PM_DIR/bin/pm-fast" daemon </dev/null >/dev/null 2>&1 &
    pm_logn "daemon: launch requested"
fi
sh "$PM_DIR/tune.sh" apply >/dev/null 2>&1
if [ -n "$_cur_rom" ]; then
    pm_atomic "$PM_DIR/.last_rom" "$_cur_rom"
fi
if pm_guard_up && [ ! -f "$PM_DIR/.restore_pending" ]; then
    pm_guard_pid >/dev/null 2>&1 || pm_guard_start >/dev/null 2>&1
fi
pm_logn "up: guard=$(pm_guard_pid 2>/dev/null || echo down)"

# Silently install/update bundled manager.apk only on first install or hash change.
# Uses stdin streaming (-S) so system_server never needs read access to /data/adb (0700).
# If the matching hash was already installed and the user later removed the app, respect that choice.
if [ -f "$PM_DIR/manager.apk" ]; then
    (
        _wi=0
        while ! pm path android >/dev/null 2>&1 && [ $_wi -lt 45 ]; do
            sleep 2
            _wi=$((_wi + 1))
        done
        pm path android >/dev/null 2>&1 || exit 0
        _ilock=/dev/.pianomax-apk-install.lock
        mkdir "$_ilock" 2>/dev/null || exit 0
        trap 'rmdir "$_ilock" 2>/dev/null || true' EXIT
        mkdir -p -m 700 "$PM_PERSIST" 2>/dev/null || true
        _apk_hash=$(sha256sum "$PM_DIR/manager.apk" 2>/dev/null | cut -d' ' -f1)
        _old_hash=$(cat "$PM_PERSIST/.apk_sha256" 2>/dev/null)
        _installed=0
        pm path com.pianomax.app >/dev/null 2>&1 && _installed=1
        if [ -z "$_old_hash" ] || { [ "$_installed" = 1 ] && [ -n "$_apk_hash" ] && [ "$_apk_hash" != "$_old_hash" ]; }; then
            _apk_sz=$(wc -c < "$PM_DIR/manager.apk" 2>/dev/null)
            _apk_sz=${_apk_sz##* }
            if [ -n "$_apk_sz" ] && pm install -r -i com.android.shell -S "$_apk_sz" < "$PM_DIR/manager.apk" >/dev/null 2>&1; then
                [ -n "$_apk_hash" ] && pm_atomic "$PM_PERSIST/.apk_sha256" "$_apk_hash"
                pm_logn "manager_apk: installed hash=${_apk_hash:-unknown}"
            else
                pm_logw "manager_apk: install failed"
            fi
        elif [ "$_installed" = 0 ]; then
            pm_logn "manager_apk: user uninstalled, skipping auto-reinstall (run action.sh to restore)"
        fi
        [ -x "$PM_DIR/bin/pm-fast" ] && "$PM_DIR/bin/pm-fast" sync-auth >/dev/null 2>&1 || true
    ) </dev/null >/dev/null 2>&1 &
fi

(
    sleep 40
    rm -f "$PM_DIR/.boot_probe"
) </dev/null >/dev/null 2>&1 &

# On KernelSU and APatch, boot-completed.sh runs the watchdog; keep this fallback for Magisk.
_pm_mgr=$(pm_detect_root 2>/dev/null | cut -d '|' -f1)
if { [ "$_pm_mgr" = ksu ] || [ "$_pm_mgr" = apatch ]; } && [ -f "$PM_DIR/boot-completed.sh" ]; then
    pm_logd "watchdog: boot-completed.sh owns the loop on $_pm_mgr"
else
(
    while true; do
        sleep 30
        [ -f "$PM_DIR/guard.sh" ] || exit 0
        [ -f "$PM_DIR/disable" ] && exit 0
        [ -f "$PM_DIR/update" ] && continue
        if [ -x "$PM_DIR/bin/pm-fast" ] && ! pgrep -f 'pm-fast daemon' >/dev/null 2>&1; then
            pm_logw "watchdog: pm-fast daemon gone, restarting"
            "$PM_DIR/bin/pm-fast" daemon </dev/null >/dev/null 2>&1 &
        fi
        [ -f "$PM_OFF" ] && continue
        if pm_watchdog_needed; then
            pm_logw "watchdog: guard missing or heartbeat stale, restarting"
            pm_guard_start >/dev/null 2>&1
        fi
    done
) </dev/null >/dev/null 2>&1 &
fi
