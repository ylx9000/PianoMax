#!/system/bin/sh
# PianoMax • Copyright (C) 2026 ylx9000 • PolyForm Noncommercial 1.0.0
. "$(dirname "$0")/lib/common.sh"
. "$PM_DIR/lib/apply.sh"
PM_COMP=ui

case "$1" in
    apply|on)
        pm_enter start
        if [ "$1" = on ]; then rm -f "$PM_OFF" || exit 1; fi
        [ ! -f "$PM_OFF" ] || { echo err:switched_off; exit 2; }
        if [ -f "$PM_STAGE" ] || [ -f "$PM_DIR/.tripped" ]; then
            pm_guard_start || { echo err:guard; exit 1; }
            echo err:cooling
            exit 2
        fi
        if [ -f "$PM_DIR/.restore_pending" ]; then
            sh "$PM_DIR/restore.sh" >/dev/null || { echo err:restore_failed; exit 1; }
        fi
        if ! pm_apply_all || ! pm_guard_start; then
            pm_atomic "$PM_DIR/.tripped" apply_failed
            sh "$PM_DIR/restore.sh" >/dev/null || { echo err:restore_failed; exit 1; }
            pm_guard_start >/dev/null
            echo err:apply_failed
            exit 1
        fi
        if [ "$PM_FAILS" -gt 0 ]; then echo "warn:partial:$PM_FAILS"; exit 0; fi
        echo ok:on ;;
    restore|off)
        pm_enter restore
        touch "$PM_OFF" || exit 1
        rm -f "$PM_DIR/.boot_probe"
        pm_guard_stop || { echo err:guard; exit 1; }
        sh "$PM_DIR/restore.sh" >/dev/null || { echo err:restore_failed; exit 1; }
        # Repair a broken profile only after a successful explicit shutdown.
        # Leave the trip latch and cooldown requirements untouched.
        if { [ -f "$PM_DIR/.tripped" ] || [ -f "$PM_DIR/.config_pending" ] || [ -f "$PM_STAGE" ]; } &&
           { [ -f "$PM_DIR/.config_pending" ] || ! pm_config_valid; }; then
            rm -f "$PM_DIR/.spoof" "$PM_DIR/.gov" &&
                pm_state_rebuild balanced || { echo err:config; exit 1; }
            pm_logn "repair: invalid profile reset to balanced while off"
        fi
        echo ok:off ;;
    status) sh "$PM_DIR/status.sh" ;;
    snapshot) sh "$PM_DIR/status.sh" --snapshot ;;
    *) echo "usage: tune.sh {on|apply|restore|status|snapshot}"; exit 1 ;;
esac
