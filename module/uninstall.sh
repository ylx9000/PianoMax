#!/system/bin/sh
# PianoMax - uninstall hook
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.

. "$(dirname "$0")/lib/common.sh"
PM_COMP=restore

rm -f "$PM_OFF"
pm_guard_stop

for p in /proc/[0-9]*; do
    c=$(tr '\000' ' ' < "$p/cmdline" 2>/dev/null) || continue
    case "$c" in
        *"$PM_DIR/boot-completed.sh"*) kill "${p##*/}" 2>/dev/null ;;
        *"$PM_DIR/service.sh"*) kill "${p##*/}" 2>/dev/null ;;
    esac
done

# Unlock /data/vendor/thermal/config before restore.sh reverts thermal tables once.
chattr -R -i /data/vendor/thermal/config 2>/dev/null
sh "$PM_DIR/restore.sh" >/dev/null 2>&1
start mi_thermald 2>/dev/null
settings delete global watchdog_timeout_millis 2>/dev/null
rm -f "$PM_STATE" "$PM_STATE.tmp" "$PM_TARGET" "$PM_STAGE" "$PM_TRIP" \
      "$PM_GPU" "$PM_BUS" "$PM_ZONES" "$PM_PROFILE" "$PM_DIR/.tripped" \
      "$PM_DIR/.override" "$PM_DIR/.override.tmp" "$PM_DIR/.refresh_cache" \
      "$PM_DIR/.gpu_cdev" "$PM_DIR/.ladder-policy0" "$PM_DIR/.ladder-policy6" \
      "$PM_DIR/.tz_types" "$PM_DIR/.tz_spoofable" "$PM_DIR/.tz_spoofable_core" \
      "$PM_DIR/.tz_silicon" "$PM_DIR/.tz_compute"
echo "PianoMax removed, factory values restored"