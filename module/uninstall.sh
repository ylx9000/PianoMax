#!/system/bin/sh
# PianoMax - uninstall hook
# Runs in post-fs-data on KernelSU/Magisk (before system_server/pm/mi_thermald are up),
# so file-level cleanup executes synchronously and Binder-dependent cleanup defers until boot completes.
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.

# This same code runs from memory after KernelSU removes the module.
# Only discard a settings snapshot once a fresh read matches the original.
pm_finish_uninstall() {
    P=$1
    if [ -f "$P/joyose_disabled" ]; then
        pm enable --user 0 com.xiaomi.joyose >/dev/null 2>&1 &&
            pm list packages -e --user 0 com.xiaomi.joyose | grep -qx 'package:com.xiaomi.joyose' &&
            rm -f "$P/joyose_disabled"
    fi
    for sf in "$P"/secure.* "$P"/system.* "$P"/global.*; do
        [ -f "$sf" ] || continue
        bn=${sf##*/}
        ns=${bn%%.*}
        key=${bn#*.}
        val=$(cat "$sf") || continue
        [ -n "$val" ] || continue
        case "$val" in
            null|__UNSET__) val=null; settings delete "$ns" "$key" >/dev/null 2>&1 || continue ;;
            *) settings put "$ns" "$key" "$val" >/dev/null 2>&1 || continue ;;
        esac
        got=$(settings get "$ns" "$key" 2>/dev/null) && [ "$got" = "$val" ] && rm -f "$sf"
    done
    if pm path com.pianomax.app >/dev/null 2>&1; then
        pm uninstall com.pianomax.app >/dev/null 2>&1 || return 1
        pm path com.pianomax.app >/dev/null 2>&1 && return 1
    fi
    for sf in "$P"/secure.* "$P"/system.* "$P"/global.* "$P/joyose_disabled"; do
        [ ! -e "$sf" ] || return 1
    done
    return 0
}

if [ "$1" = --late ]; then
    P=$2
    i=0
    while [ "$i" -lt 300 ]; do
        [ -f "$P/uninstall_pending" ] || exit 0
        if [ "$i" -lt 15 ]; then delay=1; else delay=3; fi
        sleep "$delay"
        i=$((i+delay))
        [ -f "$P/uninstall_pending" ] || exit 0
        [ ! -e /data/adb/modules/pianomax/module.prop ] || continue
        [ "$(getprop sys.boot_completed)" = 1 ] && pm path android >/dev/null 2>&1 || continue
        if pm_finish_uninstall "$P"; then
            # Never erase a failure from the earlier file restore phase.
            rm -f "$P/uninstall_pending"
            rmdir "$P" 2>/dev/null || true
            exit 0
        fi
    done
    [ -f "$P/uninstall_pending" ] || exit 0
    if [ ! -e "$P/uninstall_incomplete" ]; then
        echo "late_timeout" > "$P/uninstall_incomplete" || exit 1
    fi
    rm -f "$P/uninstall_pending"
    exit 1
fi

. "$(dirname "$0")/lib/common.sh"
PM_COMP=restore
[ "$(getprop ro.product.device)" = piano ] || exit 1
mkdir -p -m 700 "$PM_PERSIST" || exit 1
touch "$PM_DIR/disable" || exit 1
_pm_failed=""
pm_guard_stop >/dev/null 2>&1 || _pm_failed=guard
if [ -x "$PM_DIR/bin/pm-fast" ]; then
    "$PM_DIR/bin/pm-fast" stop-daemon >/dev/null 2>&1 || true
fi
# No Binder or thermald dependency during post-fs-data.
. "$PM_DIR/lib/thermal.sh"
if [ -n "$_pm_failed" ] || ! pm_thermal_revert_start files-only; then
    _pm_failed=thermal
elif [ "$_PM_REV_NOOP" != 1 ]; then
    pm_retire_verified_backup || _pm_failed=thermal
fi
if [ -z "$_pm_failed" ] && [ -d "$PM_SAVED" ] && pm path android >/dev/null 2>&1; then
    sh "$PM_DIR/tune.sh" off >/dev/null 2>&1 || _pm_failed=restore
fi
for _lnk in /data/adb/ksu/bin/pm-fast /data/adb/ap/bin/pm-fast; do
    if [ -L "$_lnk" ] && [ "$(readlink "$_lnk")" = "/data/adb/modules/pianomax/bin/pm-fast" ]; then
        rm -f "$_lnk" 2>/dev/null || true
    fi
done
rm -f "$PM_PERSIST/daemon.json" "$PM_PERSIST/daemon.pid" "$PM_PERSIST/daemon.lock" "$PM_PERSIST/.apk_sha256"
if [ -z "$_pm_failed" ]; then
    rm -rf /dev/.pianomax-values /dev/.pianomax-runtime /dev/.pianomax-boot-min /dev/.pianomax-skip /dev/.pianomax-device /dev/.pianomax-ui
    rm -f "$PM_OFF" "$PM_DIR/.boot_probe" "$PM_PERSIST/uninstall_incomplete"
else
    touch "$PM_OFF"
    echo "$_pm_failed" > "$PM_PERSIST/uninstall_incomplete"
fi
if [ "$(getprop sys.boot_completed)" = 1 ] && pm path android >/dev/null 2>&1; then
    if pm_finish_uninstall "$PM_PERSIST"; then
        rm -f "$PM_PERSIST/uninstall_pending"
        [ -z "$_pm_failed" ] && rm -f "$PM_PERSIST/uninstall_incomplete"
        rmdir "$PM_PERSIST" 2>/dev/null || true
    else
        [ -n "$_pm_failed" ] || _pm_failed=settings_or_apk
        echo "$_pm_failed" > "$PM_PERSIST/uninstall_incomplete" || exit 1
        rm -f "$PM_PERSIST/uninstall_pending"
    fi
    if [ -n "$_pm_failed" ]; then
        echo "PianoMax: incomplete $_pm_failed restore, kept recovery files in $PM_PERSIST" >&2
        exit 1
    fi
    echo "PianoMax: removed and restored"
    exit 0
else
    _boot_id=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)
    printf 'boot=%s\n' "$_boot_id" > "$PM_PERSIST/uninstall_pending" || exit 1
    _late=$(cat "$PM_DIR/uninstall.sh") || exit 1
    nohup /system/bin/sh -c "$_late" sh --late "$PM_PERSIST" </dev/null >/dev/null 2>&1 &
fi
if [ -n "$_pm_failed" ]; then
    echo "PianoMax: incomplete $_pm_failed restore, kept recovery files in $PM_PERSIST" >&2
    exit 1
fi
echo "PianoMax: thermal restore verified, system cleanup runs after boot"
