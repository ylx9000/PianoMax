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
pm_logn "restore_start: pending=$([ -f "$PM_DIR/.restore_pending" ] && echo 1 || echo 0) saved=$([ -d "$PM_SAVED" ] && echo 1 || echo 0)"

# Clear spoofing and revert vendor thermal tables first so stock limits settle before restoring caps.
if ! pm_clear_spoof; then
    pm_loge "restore_failed: clear_spoof"
    PM_FAILS=$((PM_FAILS+1))
fi
if ! pm_thermal_revert; then
    pm_loge "restore_failed: thermal_revert"
    PM_FAILS=$((PM_FAILS+1))
fi
if [ -d "$PM_SAVED" ]; then
    find "$PM_SAVED" -type f > "$PM_DIR/.restore_list" || PM_FAILS=$((PM_FAILS+1))
    # Raise a clamped ceiling first when the saved boot floor exceeds it.
    for _pol in policy0 policy6; do
        _base="$CFG/$_pol"
        _floor="$PM_SAVED$_base/scaling_min_freq"
        if pm_get _orig_min "$_floor" && pm_num "$_orig_min" &&
           pm_get _live_max "$_base/scaling_max_freq" && pm_num "$_live_max" &&
           [ "$_orig_min" -gt "$_live_max" ]; then
            pm_restore_cap "$_base/scaling_max_freq" || pm_logw "cap_wait: $_pol"
        fi
    done
    # Pass 1: restore services, scaling_min_freq, and all non-cap nodes before scaling_max_freq.
    while IFS= read -r saved; do
        path=${saved#"$PM_SAVED"}
        case "$path" in
            "$CFG/policy0/scaling_max_freq"|"$CFG/policy6/scaling_max_freq")
                continue ;;
            /services/*)
                svc=${path##*/}
                if start "$svc" && rm -f "$saved"; then
                    pm_logn "service_restored: $svc"
                else
                    pm_loge "restore_failed: service=$svc"
                    PM_FAILS=$((PM_FAILS+1))
                fi
                continue ;;
            /sys/*|/proc/sys/*|/dev/cpuctl/*|/dev/cpuset/*) ;;
            *) continue ;;
        esac
        if ! pm_get val "$saved"; then
            pm_loge "restore_failed: $path"; PM_FAILS=$((PM_FAILS+1))
            continue
        fi
        case "$path" in
            "$CFG"/policy*/scaling_min_freq)
                if ! { pm_get _top "${path%/*}/scaling_max_freq" && pm_num "$_top" && pm_range "$val" 1 "$_top"; }; then
                    pm_loge "floor_wait: $path"
                    PM_FAILS=$((PM_FAILS+1))
                    continue
                fi ;;
        esac
        _mode_file="$PM_SAVED/modes$path"
        _cur=$(pm_cat "$path")
        if [ "$_cur" != "$val" ]; then
            # Only pinned nodes had their permissions changed by PianoMax.
            [ ! -s "$_mode_file" ] || chmod 644 "$path" 2>/dev/null || true
            if ! { printf '%s\n' "$val" 2>/dev/null > "$path" && [ "$(pm_cat "$path")" = "$val" ]; }; then
                pm_loge "restore_failed: $path want=$val cur=$(pm_cat "$path")"
                PM_FAILS=$((PM_FAILS+1))
                continue
            fi
        fi
        if [ -s "$_mode_file" ]; then
            if ! { pm_get _om "$_mode_file" && pm_num "$_om" && chmod "$_om" "$path" 2>/dev/null &&
                   [ "$(stat -c %a "$path")" = "$_om" ] && rm -f "$_mode_file"; }; then
                pm_loge "restore_failed: mode $path"
                PM_FAILS=$((PM_FAILS+1))
                continue
            fi
        fi
        rm -f "$saved" || PM_FAILS=$((PM_FAILS+1))
    done < "$PM_DIR/.restore_list"
    # Pass 2: restore scaling_max_freq last so max >= min always holds.
    for _cap in "$CFG/policy0/scaling_max_freq" "$CFG/policy6/scaling_max_freq"; do
        pm_restore_cap "$_cap" || { pm_loge "restore_failed: $_cap"; PM_FAILS=$((PM_FAILS+1)); }
    done
    rm -f "$PM_DIR/.restore_list"
fi
pm_restore_joyose || PM_FAILS=$((PM_FAILS+1))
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
