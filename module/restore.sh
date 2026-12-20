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
touch "$PM_DIR/.restore_pending" || exit 1
pm_restore_node() {
    pm_get _want "$saved" || return 1
    _mode_file="$PM_SAVED/modes$path"
    if [ "$(pm_cat "$path")" != "$_want" ]; then
        # Never relax permissions on nodes we did not pin.
        if [ -s "$_mode_file" ]; then chmod 644 "$path" 2>/dev/null || return 1; fi
        _write_ok=0
        if echo "$_want" > "$path" 2>/dev/null && [ "$(pm_cat "$path")" = "$_want" ]; then _write_ok=1; fi
    else
        _write_ok=1
    fi
    if [ -s "$_mode_file" ]; then
        pm_get _om "$_mode_file" && pm_num "$_om" && chmod "$_om" "$path" 2>/dev/null &&
            [ "$(stat -c %a "$path")" = "$_om" ] || return 1
        [ "$_write_ok" = 1 ] && rm -f "$_mode_file" || return 1
    fi
    [ "$_write_ok" = 1 ] && rm -f "$saved"
}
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
    # Pass 1: restore services, scaling_min_freq, and all non-cap nodes before scaling_max_freq.
    while IFS= read -r saved; do
        path=${saved#"$PM_SAVED"}
        case "$path" in
            "$CFG/policy0/scaling_max_freq"|"$CFG/policy6/scaling_max_freq")
                continue ;;
            /services/*)
                svc=${path##*/}
                if start "$svc" && [ "$(getprop "init.svc.$svc")" = running ] && rm -f "$saved"; then
                    pm_logn "service_restored: $svc"
                else
                    pm_loge "restore_failed: service=$svc"
                    PM_FAILS=$((PM_FAILS+1))
                fi
                continue ;;
            /sys/*|/proc/sys/*|/dev/cpuctl/*|/dev/cpuset/*) ;;
            *) continue ;;
        esac
        if ! pm_restore_node; then
            pm_loge "restore_failed: $path want=$(pm_cat "$saved") cur=$(pm_cat "$path")"
            PM_FAILS=$((PM_FAILS+1))
        fi
    done < "$PM_DIR/.restore_list"
    # Pass 2: restore scaling_max_freq last so max >= min always holds.
    for _cap in "$CFG/policy0/scaling_max_freq" "$CFG/policy6/scaling_max_freq"; do
        pm_restore_cap "$_cap" || { pm_loge "restore_failed: $_cap"; PM_FAILS=$((PM_FAILS+1)); }
    done
    rm -f "$PM_DIR/.restore_list"
fi
pm_restore_joyose || PM_FAILS=$((PM_FAILS + 1))
pm_restore_settings
rm -f "$PM_DIR/.refresh_cache" "$PM_DIR/.override" "$PM_STATE" "$PM_STATE.tmp" "$PM_DIR/.failures" "$PM_DIR/.boot_probe"
if [ "$PM_FAILS" -ne 0 ]; then
    touch "$PM_DIR/.restore_pending"
    pm_loge "restore_failed: failures=$PM_FAILS"
    echo "err:restore_failed"
    exit 1
fi
rm -f "$PM_DIR/.applying" "$PM_DIR/.module_tweaks" "$PM_DIR/.restore_retry" "$PM_DIR/.restore_pending" || exit 1
pm_logn "restore_done: snapshots restored"
echo "restore done"
