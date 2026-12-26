#!/system/bin/sh
# PianoMax • Copyright (C) 2026 ylx9000 • PolyForm Noncommercial 1.0.0
. "$(dirname "$0")/lib/common.sh"
. "$PM_DIR/lib/apply.sh"
PM_COMP=ui

case "$1" in
    apply|on)
        pm_enter start
        if [ -f "$PM_DIR/.restore_pending" ] || [ -f "$PM_DIR/.ota_detected" ] || [ -f "$PM_DIR/.applying" ]; then
            touch "$PM_OFF" || exit 1
            pm_guard_stop && sh "$PM_DIR/restore.sh" >/dev/null || { echo err:restore_failed; exit 1; }
            rm -f "$PM_DIR/.applying"
            echo ok:off
            exit 0
        fi
        if [ "$1" = on ]; then rm -f "$PM_OFF" || exit 1; fi
        [ ! -f "$PM_OFF" ] || { echo err:switched_off; exit 2; }
        if [ -f "$PM_STAGE" ] || [ -f "$PM_DIR/.tripped" ]; then
            pm_guard_start || { echo err:guard; exit 1; }
            echo err:cooling
            exit 2
        fi
        if ! touch "$PM_DIR/.applying" || ! pm_apply_all || ! pm_guard_start || ! rm -f "$PM_DIR/.applying"; then
            pm_loge "apply_fail: fails=$PM_FAILS"
            pm_atomic "$PM_DIR/.tripped" "${PM_REJECT:-apply_failed}"
            sh "$PM_DIR/restore.sh" >/dev/null || { echo err:restore_failed; exit 1; }
            rm -f "$PM_DIR/.applying"
            pm_guard_start >/dev/null
            case "$PM_REJECT" in
                silicon|gpu|ddr|skin|sensors) echo err:cooling; exit 2 ;;
            esac
            echo err:apply_failed
            exit 1
        fi
        if [ "$PM_FAILS" -gt 0 ]; then echo "warn:partial:$PM_FAILS"; exit 0; fi
        echo ok:on ;;
    restore|off)
        [ "$(getprop ro.product.device)" = piano ] || { echo err:unsupported_device; exit 2; }
        pm_enter restore
        touch "$PM_DIR/.restore_pending" && touch "$PM_OFF" || exit 1
        rm -f "$PM_DIR/.boot_probe" "$PM_DIR/.bgsync_state"
        if [ -f "$PM_DIR/.switch_gen" ]; then
            _sg=$(cat "$PM_DIR/.switch_gen" 2>/dev/null)
            case "$_sg" in ''|*[!0-9]*) _sg=0 ;; esac
            pm_atomic "$PM_DIR/.switch_gen" "$((_sg + 1))" || true
        fi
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
        # Only a verified explicit restore can release a non-thermal error latch.
        case "$(pm_cat "$PM_DIR/.tripped")" in
            silicon|gpu|ddr|skin|sensors) ;;
            *) rm -f "$PM_DIR/.tripped" "$PM_STAGE" "$PM_DIR/.level" ;;
        esac
        rm -f "$PM_DIR/.applying"
        pm_logn "off_done: restored"
        echo ok:off ;;
    status) sh "$PM_DIR/status.sh" ;;
    snapshot) sh "$PM_DIR/status.sh" --snapshot ;;
    *) echo "usage: tune.sh {on|apply|restore|status|snapshot}"; exit 1 ;;
esac
