#!/system/bin/sh
# PianoMax • Copyright (C) 2026 ylx9000 • PolyForm Noncommercial 1.0.0
. "$(dirname "$0")/lib/common.sh"
. "$PM_DIR/lib/apply.sh"
. "$PM_DIR/lib/thermal.sh"
PM_COMP=restore
# Direct CLI restores also stop the guard. Nested restores already have a writer.
if [ -z "$PM_WRITER" ]; then exec sh "$PM_DIR/tune.sh" off; fi
pm_enter restore
PM_FAILS=0

# Keep the protection latch across a guard restart or a user toggling power.
pm_clear_spoof || PM_FAILS=$((PM_FAILS+1))
if [ -d "$PM_SAVED" ]; then
    find "$PM_SAVED" -type f > "$PM_DIR/.restore_list" || PM_FAILS=$((PM_FAILS+1))
    while IFS= read -r saved; do
        path=${saved#"$PM_SAVED"}
        case "$path" in
            "$CFG/policy0/scaling_max_freq"|"$CFG/policy6/scaling_max_freq")
                pm_restore_cap "$path" || { pm_loge "restore_failed: $path"; PM_FAILS=$((PM_FAILS+1)); }
                continue ;;
            /services/*)
                svc=${path##*/}
                start "$svc" && rm -f "$saved" || PM_FAILS=$((PM_FAILS+1))
                continue ;;
            /sys/*|/proc/sys/*|/dev/cpuctl/*) ;;
            *) continue ;;
        esac
        pm_get val "$saved" && echo "$val" > "$path" && [ "$(pm_cat "$path")" = "$val" ] &&
            rm -f "$saved" || { pm_loge "restore_failed: $path"; PM_FAILS=$((PM_FAILS+1)); }
    done < "$PM_DIR/.restore_list"
    rm -f "$PM_DIR/.restore_list"
fi
pm_thermal_revert || PM_FAILS=$((PM_FAILS+1))
pm_restore_settings
rm -f "$PM_DIR/.refresh_cache" "$PM_DIR/.override" "$PM_STATE" "$PM_STATE.tmp" "$PM_DIR/.failures"
if [ "$PM_FAILS" -ne 0 ]; then
    touch "$PM_DIR/.restore_pending"
    pm_loge "restore_failed: failures=$PM_FAILS"
    echo "err:restore_failed"
    exit 1
fi
rm -f "$PM_DIR/.restore_pending" "$PM_DIR/.module_tweaks"
pm_logn "restore_done: applied snapshots subject to current CPU limits"
echo "restore done"
