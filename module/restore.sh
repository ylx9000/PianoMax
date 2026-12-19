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

# Clear spoofing and revert vendor thermal tables first so stock limits settle before restoring caps.
pm_clear_spoof || PM_FAILS=$((PM_FAILS+1))
pm_thermal_revert || PM_FAILS=$((PM_FAILS+1))
if [ -d "$PM_SAVED" ]; then
    find "$PM_SAVED" -type f > "$PM_DIR/.restore_list" || PM_FAILS=$((PM_FAILS+1))
    # Pass 1: restore services, scaling_min_freq, and all non-cap nodes before scaling_max_freq.
    while IFS= read -r saved; do
        path=${saved#"$PM_SAVED"}
        case "$path" in
            "$CFG/policy0/scaling_max_freq"|"$CFG/policy6/scaling_max_freq")
                continue ;;
            /services/*)
                svc=${path##*/}
                start "$svc" && rm -f "$saved" || PM_FAILS=$((PM_FAILS+1))
                continue ;;
            /sys/*|/proc/sys/*|/dev/cpuctl/*|/dev/cpuset/*) ;;
            *) continue ;;
        esac
        if ! pm_get val "$saved"; then
            pm_loge "restore_failed: $path"; PM_FAILS=$((PM_FAILS+1))
            continue
        fi
        _cur=$(pm_cat "$path")
        if [ "$_cur" = "$val" ]; then
            if [ -s "$PM_SAVED/modes$path" ]; then
                pm_get _om "$PM_SAVED/modes$path" && pm_num "$_om" && chmod "$_om" "$path" 2>/dev/null || true
                rm -f "$PM_SAVED/modes$path"
            fi
            rm -f "$saved"
            continue
        fi
        chmod 644 "$path" 2>/dev/null || true
        if echo "$val" > "$path" 2>/dev/null && [ "$(pm_cat "$path")" = "$val" ]; then
            if [ -s "$PM_SAVED/modes$path" ]; then
                pm_get _om "$PM_SAVED/modes$path" && pm_num "$_om" && chmod "$_om" "$path" 2>/dev/null || true
                rm -f "$PM_SAVED/modes$path"
            fi
            rm -f "$saved"
        else
            pm_loge "restore_failed: $path"; PM_FAILS=$((PM_FAILS+1))
        fi
    done < "$PM_DIR/.restore_list"
    # Pass 2: restore scaling_max_freq last so max >= min always holds.
    for _cap in "$CFG/policy0/scaling_max_freq" "$CFG/policy6/scaling_max_freq"; do
        pm_restore_cap "$_cap" || { pm_loge "restore_failed: $_cap"; PM_FAILS=$((PM_FAILS+1)); }
    done
    rm -f "$PM_DIR/.restore_list"
fi
pm_restore_joyose
pm_restore_settings
rm -f "$PM_DIR/.refresh_cache" "$PM_DIR/.override" "$PM_STATE" "$PM_STATE.tmp" "$PM_DIR/.failures" "$PM_DIR/.boot_probe"
if [ "$PM_FAILS" -ne 0 ]; then
    touch "$PM_DIR/.restore_pending"
    pm_loge "restore_failed: failures=$PM_FAILS"
    echo "err:restore_failed"
    exit 1
fi
rm -f "$PM_DIR/.restore_pending" "$PM_DIR/.module_tweaks"
pm_logn "restore_done: snapshots restored"
echo "restore done"
