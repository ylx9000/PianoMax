#!/system/bin/sh
# PianoMax • Copyright (C) 2026 ylx9000 • PolyForm Noncommercial 1.0.0
. "$(dirname "$0")/lib/common.sh"
. "$PM_DIR/lib/apply.sh"
PM_COMP=ui

case "$1" in
    apply|on)
        pm_enter start
        # Recovery is a terminal operation. Never chain recovery and apply at boot.
        if [ -e "$PM_DIR/.applying" ] || [ -e "$PM_DIR/.restore_pending" ] ||
           [ -e "$PM_PERSIST/thermal/.await_reload" ]; then
            if [ "$1" = apply ]; then
                touch "$PM_DIR/.restore_pending" "$PM_OFF" || exit 1
                pm_guard_stop && sh "$PM_DIR/restore.sh" >/dev/null || { echo err:restore_failed; exit 1; }
                echo ok:off
                exit 0
            fi
            echo err:restore_failed
            exit 1
        fi
        if [ "$1" = on ]; then
            if [ -f "$PM_OFF" ] && { [ -f "$PM_STAGE" ] || [ -f "$PM_DIR/.tripped" ]; }; then
                pm_build_zone_cache
                pm_thresholds
                pm_sample && [ "$PM_TMAX" -lt $((PM_TRIPC-10000)) ] &&
                    [ "$PM_TSKIN" -lt $((PM_TRIPS-5000)) ] &&
                    [ "$(getprop init.svc.mi_thermald)" = running ] || { echo err:cooling; exit 2; }
                rm -f "$PM_STAGE" "$PM_DIR/.level" "$PM_DIR/.tripped" || exit 1
            fi
            rm -f "$PM_OFF" || exit 1
        fi
        [ ! -f "$PM_OFF" ] || { echo err:switched_off; exit 2; }
        if [ -f "$PM_STAGE" ] || [ -f "$PM_DIR/.tripped" ]; then
            pm_guard_start || { echo err:guard; exit 1; }
            echo err:cooling
            exit 2
        fi
        if ! touch "$PM_DIR/.applying" || ! pm_apply_all || ! pm_guard_start ||
           ! rm -f "$PM_DIR/.applying"; then
            pm_loge "apply_fail: fails=$PM_FAILS"
            pm_atomic "$PM_DIR/.tripped" apply_failed
            sh "$PM_DIR/restore.sh" >/dev/null || { echo err:restore_failed; exit 1; }
            pm_guard_start >/dev/null
            echo err:apply_failed
            exit 1
        fi
        if [ "$PM_FAILS" -gt 0 ]; then echo "warn:partial:$PM_FAILS"; exit 0; fi
        echo ok:on ;;
    restore|off)
        [ "$(getprop ro.product.device)" = piano ] || { echo err:unsupported_device; exit 2; }
        touch "$PM_DIR/.restore_pending" && touch "$PM_OFF" || exit 1
        pm_enter restore
        rm -f "$PM_DIR/.boot_probe"
        pm_guard_stop || { echo err:guard; exit 1; }
        if ! sh "$PM_DIR/restore.sh" >/dev/null; then
            pm_loge "off_fail: restore_failed"
            echo err:restore_failed
            exit 1
        fi
        # Repair a broken profile only after a successful explicit shutdown.
        # Leave the trip latch and cooldown requirements untouched.
        if { [ -f "$PM_DIR/.tripped" ] || [ -f "$PM_DIR/.config_pending" ] || [ -f "$PM_STAGE" ]; } &&
           { [ -f "$PM_DIR/.config_pending" ] || ! pm_config_valid; }; then
            rm -f "$PM_DIR/.spoof" "$PM_DIR/.gov" &&
                pm_state_rebuild balanced || { echo err:config; exit 1; }
            pm_logn "repair: invalid profile reset to balanced while off"
        fi
        pm_logn "off_done: restored"
        echo ok:off ;;
    status) sh "$PM_DIR/status.sh" ;;
    snapshot) sh "$PM_DIR/status.sh" --snapshot ;;
    *) echo "usage: tune.sh {on|apply|restore|status|snapshot}"; exit 1 ;;
esac
