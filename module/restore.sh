#!/system/bin/sh
# PianoMax • Copyright (C) 2026 ylx9000 • PolyForm Noncommercial 1.0.0
. "$(dirname "$0")/lib/common.sh"
. "$PM_DIR/lib/apply.sh"
. "$PM_DIR/lib/thermal.sh"
PM_COMP=restore
# Direct CLI restores also stop the guard. Nested restores already have a writer.
if [ -z "$PM_WRITER" ]; then exec sh "$PM_DIR/tune.sh" off; fi
pm_enter restore
_rs_own_batch=0
if [ "${PM_POLICY_BATCH_INHERIT:-0}" != 1 ]; then
    pm_policy_batch_begin && _rs_own_batch=1
fi
_rs_keep_targets=${PM_KEEP_TARGET_SNAPS:-0}
PM_FAILS=0
pm_logn "restore_start: pending=$([ -f "$PM_DIR/.restore_pending" ] && echo 1 || echo 0) saved=$([ -d "$PM_SAVED" ] && echo 1 || echo 0) keep_targets=$_rs_keep_targets"

pm_snap_matches() {
    pm_get _cur "$1" || return 1
    pm_value_matches "$1" "$_cur" "$2"
}

restore_mode() {
    _om=""
    pm_get _om "$2" || return 1
    case "$_om" in ''|*[!0-7]*|?????*) return 1 ;; esac
    _live_mode=$(stat -c %a "$1" 2>/dev/null) || return 1
    if [ "$_live_mode" != "$_om" ]; then
        chmod "$_om" "$1" 2>/dev/null || return 1
        [ "$(stat -c %a "$1" 2>/dev/null)" = "$_om" ] || return 1
    fi
    return 0
}

# Unseal overdrive thermal interfaces first so mi_thermald regains write access on reload.
if ! pm_od_unseal_all; then
    pm_loge "restore_failed: od_unseal_all"
    PM_FAILS=$((PM_FAILS+1))
fi
# Clear spoofing and start reverting vendor thermal tables asynchronously so Pass 1 overlaps mi_thermald reload.
if ! pm_clear_spoof; then
    pm_loge "restore_failed: clear_spoof"
    PM_FAILS=$((PM_FAILS+1))
fi
_pm_rev_started=0
if pm_thermal_revert_start; then
    _pm_rev_started=1
else
    pm_loge "restore_failed: thermal_revert"
    PM_FAILS=$((PM_FAILS+1))
fi
if [ -d "$PM_SAVED" ]; then
    rm -f "$PM_SAVED/gpu_deferred"
    if ! pm_walt_boost_off; then
        pm_loge "restore_failed: /proc/sys/walt/sched_boost vote release"
        PM_FAILS=$((PM_FAILS+1))
    fi
    # Restore the GPU pair in a legal order (lower level numbers mean higher clocks).
    _gpu_first=max_pwrlevel
    _gpu_last=min_pwrlevel
    if pm_get _old_cap "$PM_SAVED$GPU/max_pwrlevel" && pm_num "$_old_cap" &&
       pm_get _now_floor "$GPU/min_pwrlevel" && pm_num "$_now_floor" &&
       [ "$_old_cap" -gt "$_now_floor" ]; then
        _gpu_first=min_pwrlevel
        _gpu_last=max_pwrlevel
    fi
    {
        for _gpu_key in "$_gpu_first" "$_gpu_last"; do
            [ ! -f "$PM_SAVED$GPU/$_gpu_key" ] || echo "$PM_SAVED$GPU/$_gpu_key"
        done
        # Restore each WALT migrate pair in a legal order (down <= up on every write).
        # Lower down first when decreasing up; raise up first when increasing up.
        _WALT=/proc/sys/walt
        for _wp in "sched_upmigrate:sched_downmigrate" "sched_group_upmigrate:sched_group_downmigrate"; do
            _wu="${_wp%%:*}"; _wd="${_wp#*:}"
            _wus="$PM_SAVED$_WALT/$_wu"; _wds="$PM_SAVED$_WALT/$_wd"
            if [ -f "$_wus" ] && [ -f "$_wds" ]; then
                pm_get _wo_u "$_wus"; _wo_u=${_wo_u%% *}
                pm_get _wc_d "$_WALT/$_wd"; _wc_d=${_wc_d%% *}
                if pm_num "$_wo_u" && pm_num "$_wc_d" && [ "$_wo_u" -le "$_wc_d" ]; then
                    echo "$_wds"
                    echo "$_wus"
                else
                    echo "$_wus"
                    echo "$_wds"
                fi
            else
                [ ! -f "$_wus" ] || echo "$_wus"
                [ ! -f "$_wds" ] || echo "$_wds"
            fi
        done
        # Restore scaling_governor before policy*/walt/* so cpufreq-walt sysfs nodes exist.
        for _gpol in policy0 policy6; do
            [ ! -f "$PM_SAVED$CFG/$_gpol/scaling_governor" ] || echo "$PM_SAVED$CFG/$_gpol/scaling_governor"
        done
        # Restore core_ctl max_cpus before min_cpus so min <= max always holds.
        for _cc in cpu0 cpu6; do
            [ ! -f "$PM_SAVED/sys/devices/system/cpu/$_cc/core_ctl/max_cpus" ] || echo "$PM_SAVED/sys/devices/system/cpu/$_cc/core_ctl/max_cpus"
            [ ! -f "$PM_SAVED/sys/devices/system/cpu/$_cc/core_ctl/min_cpus" ] || echo "$PM_SAVED/sys/devices/system/cpu/$_cc/core_ctl/min_cpus"
        done
        find "$PM_SAVED" -type f \
            ! -path "$PM_SAVED$GPU/max_pwrlevel" ! -path "$PM_SAVED$GPU/min_pwrlevel" \
            ! -path "$PM_SAVED$CFG/policy0/scaling_governor" ! -path "$PM_SAVED$CFG/policy6/scaling_governor" \
            ! -path "$PM_SAVED/sys/devices/system/cpu/cpu0/core_ctl/max_cpus" ! -path "$PM_SAVED/sys/devices/system/cpu/cpu0/core_ctl/min_cpus" \
            ! -path "$PM_SAVED/sys/devices/system/cpu/cpu6/core_ctl/max_cpus" ! -path "$PM_SAVED/sys/devices/system/cpu/cpu6/core_ctl/min_cpus" \
            ! -path "$PM_SAVED$_WALT/sched_upmigrate" ! -path "$PM_SAVED$_WALT/sched_downmigrate" \
            ! -path "$PM_SAVED$_WALT/sched_group_upmigrate" ! -path "$PM_SAVED$_WALT/sched_group_downmigrate"
    } > "$PM_DIR/.restore_list" || PM_FAILS=$((PM_FAILS+1))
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
    # Batch unlock all mode-snapshotted non-procfs targets before Pass 1.
    if [ -d "$PM_SAVED/modes" ]; then
        _unlock_paths=""
        while IFS= read -r _umf; do
            _ut="${_umf#"$PM_SAVED/modes"}"
            case "$_ut" in
                /proc/sys/*) continue ;;
                /sys/*|/dev/cpuctl/*|/dev/cpuset/*)
                    [ -e "$_ut" ] && _unlock_paths="$_unlock_paths $_ut" ;;
            esac
        done <<PM_UMF
$(find "$PM_SAVED/modes" -type f 2>/dev/null)
PM_UMF
        if [ -n "${_unlock_paths# }" ]; then
            chmod 644 $_unlock_paths 2>/dev/null || true
        fi
    fi
    # Pass 1: restore services, scaling_min_freq, and all non-cap nodes before scaling_max_freq and bus_dcvs max_freq.
    _rm_batch=""
    _rm_n=0
    _bus_max_list=""
    _mode_pending=""
    while IFS= read -r saved; do
        path=${saved#"$PM_SAVED"}
        case "$path" in
            "$CFG/policy0/scaling_max_freq"|"$CFG/policy6/scaling_max_freq")
                continue ;;
            "$GPU/max_pwrlevel"|"$GPU/min_pwrlevel")
                [ "$_rs_keep_targets" = 1 ] && continue ;;
            "$BUS"/DDR/*/min_freq|"$BUS"/LLCC/*/min_freq)
                [ "$_rs_keep_targets" = 1 ] && continue ;;
            "$BUS"/*/*/max_freq)
                _bus_max_list="$_bus_max_list $path"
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
        if pm_cpu_vote "$path"; then
            if ! _vote=$(pm_vote_target "$path" "$saved"); then
                pm_loge "snap_restore_invalid: $path"
                PM_FAILS=$((PM_FAILS+1))
                continue
            fi
            [ "$_vote" = "${val% }" ] || pm_logn "cpu_vote_adjusted: $path target=$_vote"
            val=$_vote
        fi
        case "$path" in
            "$CFG"/policy*/scaling_min_freq)
                if ! { pm_get _top "${path%/*}/scaling_max_freq" && pm_num "$_top" && pm_range "$val" 1 "$_top"; }; then
                    pm_loge "floor_wait: $path"
                    PM_FAILS=$((PM_FAILS+1))
                    continue
                fi ;;
        esac
        case "$path" in
            "$CFG"/policy*/walt/*)
                _wt=0
                while [ ! -e "$path" ] && [ "$_wt" -lt 20 ]; do
                    sleep 0.05 2>/dev/null || sleep 1
                    _wt=$((_wt + 1))
                done ;;
        esac
        _mode_file="$PM_SAVED/modes$path"
        _value_ok=1
        _cur=""
        if ! pm_snap_matches "$path" "$val"; then
            case "$path" in
                /proc/sys/walt/sched_boost)
                    # Legacy snapshot only. Replaying the aggregate may add
                    # another vote. Keep recovery pending until a full reboot.
                    pm_loge "restore_failed: $path want=$val cur=$_cur reboot_required"
                    PM_FAILS=$((PM_FAILS+1))
                    continue ;;
                /proc/sys/walt/sched_upmigrate|/proc/sys/walt/sched_group_upmigrate)
                    _wdn_p="${path%upmigrate}downmigrate"
                    _wu1=${val%% *}
                    _wd_cur=$(pm_cat "$_wdn_p")
                    _wd1=${_wd_cur%% *}
                    if pm_num "$_wu1" && pm_num "$_wd1" && [ "$_wd1" -gt "$_wu1" ]; then
                        case "$_wd_cur" in
                            *" "*) pm_write_node "$_wdn_p" "$_wu1 $_wu1" >/dev/null 2>&1 || true ;;
                            *) pm_write_node "$_wdn_p" "$_wu1" >/dev/null 2>&1 || true ;;
                        esac
                    fi ;;
            esac
            if ! pm_write_node "$path" "$val"; then
                pm_get _cur "$path"
                pm_loge "restore_failed: $path want=$val cur=$_cur"
                PM_FAILS=$((PM_FAILS+1))
                _value_ok=0
            elif ! pm_snap_matches "$path" "$val"; then
                case "$path" in
                    /proc/sys/walt/sched_upmigrate|/proc/sys/walt/sched_downmigrate|/proc/sys/walt/sched_group_upmigrate|/proc/sys/walt/sched_group_downmigrate)
                        pm_logw "snap_restore_dynamic: $path want=$val cur=$_cur" ;;
                    "$CFG"/policy*/scaling_min_freq)
                        if pm_range "${_cur:-0}" 1 10000000; then
                            pm_logw "snap_restore_boosted: $path want=$val cur=$_cur (touch boost)"
                        else
                            pm_loge "restore_failed: $path want=$val cur=$_cur"
                            PM_FAILS=$((PM_FAILS+1))
                            _value_ok=0
                        fi ;;
                    */core_ctl/min_cpus)
                        _en_p="${path%/*}/enable"
                        _en_cur=$(pm_cat "$_en_p")
                        if [ "$_en_cur" = "0" ]; then
                            pm_write_node "$_en_p" 1 >/dev/null 2>&1 || true
                            pm_write_node "$path" "$val" >/dev/null 2>&1 || true
                            pm_write_node "$_en_p" 0 >/dev/null 2>&1 || true
                        fi
                        if pm_get _cur "$path" && [ "$_cur" = "$val" ]; then
                            pm_logn "snap_restore_core_ctl_ok: $path want=$val"
                        else
                            pm_loge "restore_failed: $path want=$val cur=$_cur"
                            PM_FAILS=$((PM_FAILS+1))
                            _value_ok=0
                        fi ;;
                    *)
                        pm_loge "restore_failed: $path want=$val cur=$_cur"
                        PM_FAILS=$((PM_FAILS+1))
                        _value_ok=0 ;;
                esac
            fi
        fi
        [ "$_value_ok" = 1 ] || continue
        if [ -f "$_mode_file" ]; then
            # Defer mode restore and snapshot deletion to the grouped batch below.
            _mode_pending="$_mode_pending $path"
            continue
        fi
        _rm_batch="$_rm_batch $saved"
        _rm_n=$((_rm_n + 1))
        if [ "$_rm_n" -ge 40 ]; then
            rm -f $_rm_batch || PM_FAILS=$((PM_FAILS+1))
            _rm_batch=""
            _rm_n=0
        fi
    done < "$PM_DIR/.restore_list"
    if [ -n "$_rm_batch" ]; then
        rm -f $_rm_batch || PM_FAILS=$((PM_FAILS+1))
    fi
    # Batch restore modes grouped by octal permission, then verify all with one stat call.
    if [ -n "${_mode_pending# }" ]; then
        _mg_444=""; _mg_644=""; _mg_664=""; _mg_666=""; _mg_other=""
        _mv_paths=""; _mv_want=" "
        for _mp in $_mode_pending; do
            _mf="$PM_SAVED/modes$_mp"
            _om=""
            if ! pm_get _om "$_mf"; then
                pm_loge "restore_failed: mode $_mp want=? cur=?"
                PM_FAILS=$((PM_FAILS+1))
                continue
            fi
            case "$_om" in
                ''|*[!0-7]*|?????*)
                    pm_loge "restore_failed: mode $_mp want=$_om cur=invalid"
                    PM_FAILS=$((PM_FAILS+1))
                    continue ;;
                444) _mg_444="$_mg_444 $_mp" ;;
                644) _mg_644="$_mg_644 $_mp" ;;
                664) _mg_664="$_mg_664 $_mp" ;;
                666) _mg_666="$_mg_666 $_mp" ;;
                *)   _mg_other="${_mg_other}${_om}|${_mp}
" ;;
            esac
            _mv_paths="$_mv_paths $_mp"
            _mv_want="$_mv_want$_mp=$_om "
        done
        [ -n "${_mg_444# }" ] && chmod 444 $_mg_444 2>/dev/null || true
        [ -n "${_mg_644# }" ] && chmod 644 $_mg_644 2>/dev/null || true
        [ -n "${_mg_664# }" ] && chmod 664 $_mg_664 2>/dev/null || true
        [ -n "${_mg_666# }" ] && chmod 666 $_mg_666 2>/dev/null || true
        if [ -n "$_mg_other" ]; then
            while IFS='|' read -r _om _mp; do
                [ -n "$_mp" ] && chmod "$_om" "$_mp" 2>/dev/null || true
            done <<PM_MGO
$_mg_other
PM_MGO
        fi
        if [ -n "${_mv_paths# }" ]; then
            _mv_stat=$(stat -c '%a %n' $_mv_paths 2>/dev/null)
            _mv_live=" "
            while read -r _la _lp; do
                [ -n "$_lp" ] && _mv_live="$_mv_live$_lp=$_la "
            done <<PM_MVL
$_mv_stat
PM_MVL
            _rm_m=""; _rm_mn=0
            for _mp in $_mv_paths; do
                _wm=${_mv_want#*" $_mp="}; _wm=${_wm%% *}
                _lm=${_mv_live#*" $_mp="}
                if [ "$_lm" != "$_mv_live" ]; then _lm=${_lm%% *}; else _lm=""; fi
                if [ "$_lm" = "$_wm" ]; then
                    _rm_m="$_rm_m $PM_SAVED/modes$_mp $PM_SAVED$_mp"
                    _rm_mn=$((_rm_mn + 2))
                    if [ "$_rm_mn" -ge 40 ]; then
                        rm -f $_rm_m || PM_FAILS=$((PM_FAILS+1))
                        _rm_m=""; _rm_mn=0
                    fi
                else
                    pm_loge "restore_failed: mode $_mp want=$_wm cur=${_lm:-none}"
                    PM_FAILS=$((PM_FAILS+1))
                fi
            done
            if [ -n "$_rm_m" ]; then
                rm -f $_rm_m || PM_FAILS=$((PM_FAILS+1))
            fi
        fi
    fi
fi
pm_restore_joyose || PM_FAILS=$((PM_FAILS+1))
pm_restore_settings
if [ "$_pm_rev_started" = 1 ]; then
    if ! pm_thermal_revert_finish; then
        pm_loge "restore_failed: thermal_revert"
        PM_FAILS=$((PM_FAILS+1))
    fi
fi
if [ -d "$PM_SAVED" ]; then
    # Pass 2: restore bus_dcvs max_freq (after min_freq) and scaling_max_freq after mi_thermald reload finishes.
    for _bm in $_bus_max_list; do
        if ! pm_restore_one_snap "$_bm"; then
            pm_loge "restore_failed: $_bm"
            PM_FAILS=$((PM_FAILS+1))
        fi
    done
    for _cap in "$CFG/policy0/scaling_max_freq" "$CFG/policy6/scaling_max_freq"; do
        [ "$_rs_keep_targets" = 1 ] && continue
        pm_restore_cap "$_cap" || { pm_loge "restore_failed: $_cap"; PM_FAILS=$((PM_FAILS+1)); }
    done
    [ "$_rs_own_batch" = 1 ] && { pm_policy_batch_end || PM_FAILS=$((PM_FAILS+1)); }
    if [ "$_rs_own_batch" != 1 ] && [ -d "$PM_SAVED/relock" ] && [ "${PM_POLICY_BATCH_INHERIT:-0}" != 1 ]; then
        for _retry in "$CFG"/policy[06]/scaling_governor "$CFG"/policy[06]/scaling_min_freq "$CFG"/policy[06]/scaling_max_freq "$GPU"/max_pwrlevel "$GPU"/min_pwrlevel; do
            pm_relock_policy "$_retry" || PM_FAILS=$((PM_FAILS+1))
        done
    fi
    rm -f "$PM_SAVED/.conflicts_static" "$PM_DIR/.restore_list"
fi
[ "$_rs_own_batch" = 1 ] && pm_policy_batch_end || true
rm -f "$PM_DIR/.refresh_cache" "$PM_DIR/.override" "$PM_STATE" "$PM_STATE.tmp" "$PM_HEARTBEAT" "$PM_DIR/.state" "$PM_DIR/.state.tmp" "$PM_DIR/.heartbeat" "$PM_DIR/.failures" "$PM_DIR/.skips" "$PM_DIR/.skip_details" "$PM_DIR/.boot_probe" "$PM_DIR/.bgsync_state"
if [ "$PM_FAILS" -ne 0 ]; then
    touch "$PM_DIR/.restore_pending"
    pm_loge "restore_failed: failures=$PM_FAILS"
    echo "err:restore_failed"
    exit 1
fi
if ! rm -f "$PM_DIR/.restore_pending" "$PM_DIR/.module_tweaks"; then
    pm_loge "restore_failed: cannot clear recovery markers"
    echo "err:restore_failed"
    exit 1
fi
pm_logn "restore_done: snapshots restored"
echo "restore done"
