#!/system/bin/sh
# PianoMax - shared tunable write pipeline (sourced by tune.sh and guard.sh)
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.

# Keep mi_thermald alive: tsens uses level-triggered IRQs on this SoC.
ensure_thermald() {
    if [ "$(getprop init.svc.mi_thermald)" != "running" ]; then
        start mi_thermald >/dev/null 2>&1
        sleep 1
        pm_logw "thermald: was down at apply start, restarted"
    fi
}

# Only restore modes that this boot's apply actually changed.
disable_compute_zones() {
    pm_build_zone_cache
    [ -n "$PM_CTX_ZONES_KERNEL" ] || pm_zones_kernel_var
    if [ "$PM_CTX_ZONES_KERNEL" = yes ]; then
        for _f in "$PM_SAVED"/sys/class/thermal/thermal_zone*/mode; do
            [ -f "$_f" ] || continue
            _node=${_f#"$PM_SAVED"}
            _zm=""
            if ! { echo enabled > "$_node" && pm_get _zm "$_node" && [ "$_zm" = enabled ] && rm -f "$_f"; }; then
                pm_loge "zones: failed to re-enable $_node"
                return 1
            fi
        done
        return 0
    fi
    if [ "$PM_COMPUTE_ZONES" = " " ]; then
        pm_loge "zones: compute zone list is empty"
        return 1
    fi
    for z in $PM_COMPUTE_ZONES; do
        node="/sys/class/thermal/thermal_zone$z"
        if ! { pm_get _type "$node/type" && pm_zone_spoofable "$z" "$_type"; }; then
            pm_loge "zones: refused unexpected zone $z"
            return 1
        fi
        pm_get _m "$node/mode" && [ "$_m" = enabled ] || continue
        if ! { pm_wr "$node/mode" disabled && pm_get _m "$node/mode" && [ "$_m" = disabled ]; }; then
            pm_loge "zones: failed to disable zone $z type=$_type"
            return 1
        fi
    done
    if [ "$PM_CTX_NOLIMIT" = 1 ]; then
        for z in $PM_OD_EXTRA_ZONES; do
            node="/sys/class/thermal/thermal_zone$z"
            if ! { pm_get _type "$node/type" && pm_zone_is_od_extra "$z" "$_type"; }; then
                continue
            fi
            pm_get _m "$node/mode" && [ "$_m" = enabled ] || continue
            pm_wr_opt "$node/mode" disabled
        done
    fi
    return 0
}

pin_boost_daemons() {
    [ -n "$PM_CTX_KEY" ] || pm_load_ctx
    _pbd_list="perfd perfd.dyn qti-perfd perf-l2 vendor.tcpdump"
    if [ "$PM_CTX_KEY" = overdrive ] && pm_cooler_lock_on; then
        _pbd_list="$_pbd_list poweropt-service"
    fi
    for svc in $_pbd_list; do
        [ "$(getprop "init.svc.$svc" 2>/dev/null)" = "running" ] || continue
        mkdir -p "$PM_SAVED/services" && touch "$PM_SAVED/services/$svc" || continue
        stop "$svc" >/dev/null 2>&1 || continue
        pm_logn "boost: daemon $svc stopped"
    done
}

# Reversible read-only seal for overdrive thermal interfaces (snapshots stock mode).
pm_od_seal_mode() {
    _sm_p=$1
    [ -e "$_sm_p" ] || return 0
    _sm_f="$PM_SAVED/od_modes/${_sm_p#/}"
    if [ ! -s "$_sm_f" ]; then
        _sm_m=$(stat -c %a "$_sm_p" 2>/dev/null)
        pm_num "$_sm_m" && mkdir -p "${_sm_f%/*}" && pm_atomic "$_sm_f" "$_sm_m" || return 0
    fi
    chmod 444 "$_sm_p" 2>/dev/null || true
}

pm_od_unseal_all() {
    [ -d "$PM_SAVED/od_modes" ] || return 0
    _ufail=0
    _od_files=$(find "$PM_SAVED/od_modes" -type f 2>/dev/null) || return 1
    for _uf in $_od_files; do
        _up="/${_uf#"$PM_SAVED/od_modes/"}"
        _um=""
        if ! pm_get _um "$_uf"; then
            _ufail=1
            continue
        fi
        if [ ! -e "$_up" ]; then
            pm_loge "od_unseal_fail: missing $_up"
            _ufail=1
            continue
        else
            if ! { chmod "$_um" "$_up" 2>/dev/null && [ "$(stat -c %a "$_up" 2>/dev/null)" = "$_um" ]; }; then
                pm_loge "od_unseal_fail: $_up want=$_um"
                _ufail=1
                continue
            fi
        fi
        rm -f "$_uf" || _ufail=1
    done
    # Directory cleanup is optional. Never discard an unprocessed snapshot.
    if [ "$_ufail" = 0 ]; then
        find "$PM_SAVED/od_modes" -depth -type d -exec rmdir {} \; 2>/dev/null || true
    fi
    return "$_ufail"
}

pm_restore_one_snap() {
    _rs_p=$1
    _rs_saved="$PM_SAVED$_rs_p"
    [ -f "$_rs_saved" ] || return 0
    pm_get _rs_val "$_rs_saved" || return 1
    case "$_rs_p" in
        */max_freq)
            _rs_min="${_rs_p%max_freq}min_freq"
            if [ -e "$_rs_min" ] && pm_get _rs_lmin "$_rs_min" &&
               pm_num "$_rs_lmin" && pm_num "$_rs_val" && [ "$_rs_lmin" -gt "$_rs_val" ]; then
                pm_write_node "$_rs_min" "$_rs_val" >/dev/null 2>&1 || true
            fi ;;
    esac
    _rs_mf="$PM_SAVED/modes$_rs_p"
    _rs_ok=1
    _rs_cur=""
    if ! pm_get _rs_cur "$_rs_p" || [ "$_rs_cur" != "$_rs_val" ]; then
        case "$_rs_p" in
            /proc/sys/*) ;;
            *) [ -s "$_rs_mf" ] && chmod 644 "$_rs_p" 2>/dev/null || true ;;
        esac
        if ! { pm_write_node "$_rs_p" "$_rs_val" &&
               pm_get _rs_cur "$_rs_p" && [ "$_rs_cur" = "$_rs_val" ]; }; then
            pm_loge "snap_restore_fail: $_rs_p want=$_rs_val got=${_rs_cur:-none}"
            _rs_ok=0
        fi
    fi
    if [ -f "$_rs_mf" ]; then
        _rs_om=""
        if ! { pm_get _rs_om "$_rs_mf" &&
               case "$_rs_om" in ''|*[!0-7]*|?????*) false ;; *) true ;; esac &&
               { [ "$(stat -c %a "$_rs_p" 2>/dev/null)" = "$_rs_om" ] ||
                 { chmod "$_rs_om" "$_rs_p" 2>/dev/null &&
                   [ "$(stat -c %a "$_rs_p" 2>/dev/null)" = "$_rs_om" ]; }; }; }; then
            pm_loge "snap_mode_fail: $_rs_p want=${_rs_om:-?}"
            return 1
        fi
    fi
    [ "$_rs_ok" = 1 ] || return 1
    rm -f "$_rs_mf" "$_rs_saved"
}

# Differential restore for switches between module-managed high tiers.
pm_downgrade_tier() {
    _dt_from=$1
    _dt_to=$2
    _dt_fail=0
    if [ "$_dt_from" = overdrive ]; then
        pm_od_release_extras || _dt_fail=1
        pm_build_zone_cache
        for _dz in $PM_OD_EXTRA_ZONES; do
            pm_restore_one_snap "/sys/class/thermal/thermal_zone$_dz/mode" || _dt_fail=1
            if [ -f "$PM_SAVED/emulated/$_dz" ]; then
                if printf '0\n' 2>/dev/null > "/sys/class/thermal/thermal_zone$_dz/emul_temp"; then
                    rm -f "$PM_SAVED/emulated/$_dz"
                else
                    _dt_fail=1
                fi
            fi
        done
        if [ -f "$PM_SAVED/services/poweropt-service" ]; then
            if start poweropt-service && rm -f "$PM_SAVED/services/poweropt-service"; then
                pm_logn "service_restored: poweropt-service"
            else
                pm_loge "restore_failed: service=poweropt-service"
                _dt_fail=1
            fi
        fi
        for _dt_p in "$GPU/default_pwrlevel" "$GPU/throttling" "$GPU/bus_split" "$GPU/devfreq/min_freq" \
            "$TM/dynamic_tj" "$TM/cpu_nolimit_temp" \
            /dev/cpuset/top-app/cpus /dev/cpuset/background/cpus /dev/cpuset/system-background/cpus \
            /proc/sys/walt/sched_disable_mvp_thres; do
            pm_restore_one_snap "$_dt_p" || _dt_fail=1
        done
        for _dt_df in "$PM_SAVED"/sys/class/devfreq/*/min_freq; do
            [ -f "$_dt_df" ] || continue
            pm_restore_one_snap "${_dt_df#"$PM_SAVED"}" || _dt_fail=1
        done
        for _dt_df in "$PM_SAVED"/sys/class/devfreq/*/max_freq; do
            [ -f "$_dt_df" ] || continue
            pm_restore_one_snap "${_dt_df#"$PM_SAVED"}" || _dt_fail=1
        done
    fi
    if [ "$_dt_to" = performance ]; then
        pm_restore_one_snap "$GPU/devfreq/mod_percent" || _dt_fail=1
        for _dt_bm in "$PM_SAVED"/sys/devices/system/cpu/bus_dcvs/*/*/max_freq; do
            [ -f "$_dt_bm" ] || continue
            pm_restore_one_snap "${_dt_bm#"$PM_SAVED"}" || _dt_fail=1
        done
        for _dt_p in /dev/cpuctl/foreground/cpu.uclamp.min \
            /proc/sys/walt/walt_low_latency_task_threshold \
            /proc/sys/walt/sched_pipeline_util_thres \
            /sys/module/lpm_levels/parameters/lpm_ipi_prediction \
            /sys/module/lpm_levels/parameters/lpm_prediction \
            /sys/module/lpm_levels/parameters/bias_hyst; do
            pm_restore_one_snap "$_dt_p" || _dt_fail=1
        done
    fi
    [ "$_dt_fail" = 0 ] || return 1
    pm_logn "downgrade_tier: from=$_dt_from to=$_dt_to"
}

pm_od_release_extras() {
    _rel_fail=0
    pm_od_unseal_all || _rel_fail=1
    for _rel_key in force_no_nap force_clk_on force_bus_on force_rail_on; do
        _rel_node="$GPU/$_rel_key"
        _rel_snap="$PM_SAVED$_rel_node"
        [ -f "$_rel_snap" ] || continue
        if ! { pm_get _rel_old "$_rel_snap" && [ -n "$_rel_old" ] &&
               pm_get _rel_live "$_rel_node" &&
               { [ "$_rel_live" = "$_rel_old" ] ||
                 { printf '%s\n' "$_rel_old" > "$_rel_node" &&
                   pm_get _rel_live "$_rel_node" && [ "$_rel_live" = "$_rel_old" ]; }; } &&
               rm -f "$_rel_snap"; }; then
            pm_loge "restore_failed: od_extra $_rel_key"
            _rel_fail=1
        fi
    done
    return "$_rel_fail"
}

pm_od_seal_thermal() {
    pm_nolimit_on || return 0
    for _sp in "$TM/cpu_limits" "$GPU/thermal_pwrlevel" "$TM/sconfig" "$TM/temp_state" "$TM/market_download_limit"; do
        [ -e "$_sp" ] && pm_od_seal_mode "$_sp"
    done
}

# The vendor cpu_limits interface is optional and write-only. Do not
# override a read-only thermal policy. Verify CPU caps independently.
pm_cpu_limits_wr() {
    _cl_path="$TM/cpu_limits"
    [ -e "$_cl_path" ] || return 0
    _cl_mode=$(stat -c %a "$_cl_path" 2>/dev/null)
    _cl_relock=0
    case "$_cl_mode" in
        [2367]??) ;;
        *)
            if chmod 664 "$_cl_path" 2>/dev/null; then
                _cl_relock=1
            else
                pm_record_skip unlock "$_cl_path" 1
                if [ "$PM_CL_NOTICE" != "mode=$_cl_mode" ]; then
                    pm_logd "cpu_limits: unlock failed mode=$_cl_mode; checking cpufreq caps"
                    PM_CL_NOTICE="mode=$_cl_mode"
                fi
                return 0
            fi ;;
    esac
    _cl_err=0
    for _ci in 0 1 2 3 4 5 6 7; do
        if [ "$_ci" -lt 6 ]; then _cl_v=$1; else _cl_v=$2; fi
        printf 'cpu%s %s\n' "$_ci" "$_cl_v" 2>/dev/null > "$_cl_path" || _cl_err=$((_cl_err+1))
    done
    [ "$_cl_relock" = 1 ] && chmod "$_cl_mode" "$_cl_path" 2>/dev/null || true
    if [ "$_cl_err" -gt 0 ]; then
        pm_record_skip write "$_cl_path" "$_cl_err"
        pm_logd "cpu_limits: skipped=$_cl_err/8 mode=$_cl_mode"
    fi
    return 0
}

pm_gpu_clear_latch() {
    [ -d "$GPU" ] || return 0
    _cdev=$(pm_cat "$PM_DIR/.gpu_cdev")
    _ct=""
    [ -n "$_cdev" ] && pm_get _ct "$_cdev/type"
    if [ -n "$_cdev" ] && [ "$_ct" = "gpu" ]; then
        echo 0 2>/dev/null > "$_cdev/cur_state"
    else
        for _c in /sys/class/thermal/cooling_device*; do
            [ -d "$_c" ] || continue
            pm_get _t "$_c/type" || continue
            [ "$_t" = "gpu" ] || continue
            echo "$_c" 2>/dev/null > "$PM_DIR/.gpu_cdev"
            echo 0 2>/dev/null > "$_c/cur_state"
            break
        done
    fi
    if [ -e "$GPU/thermal_pwrlevel" ]; then
        _tp_sealed=0
        if [ -f "$PM_SAVED/od_modes/${GPU#/}/thermal_pwrlevel" ]; then
            _tp_sealed=1
            chmod 644 "$GPU/thermal_pwrlevel" 2>/dev/null || true
        fi
        echo 0 2>/dev/null > "$GPU/thermal_pwrlevel" || pm_logw "gpu: thermal level unchanged"
        [ "$_tp_sealed" = 1 ] && chmod 444 "$GPU/thermal_pwrlevel" 2>/dev/null || true
    fi
    return 0
}

pin_cpu() {
    [ -n "$PM_CTX_KEY" ] || pm_load_ctx
    a=$PM_CTX_A; b=$PM_CTX_B
    pm_remember "$CFG/policy0/scaling_max_freq" && pm_remember "$CFG/policy6/scaling_max_freq" || return 1
    _pc_lock=0
    [ "$PM_CTX_KEY" = overdrive ] && pm_cooler_lock_on && _pc_lock=1
    PM_GOV=performance
    if [ "$_pc_lock" != 1 ]; then
        pm_get PM_GOV "$CFG/policy0/scaling_governor"
        case "$PM_GOV" in performance|"")
            pm_get _agov "$CFG/policy0/scaling_available_governors"
            case "$_agov" in
                *walt*) PM_GOV=walt ;; *schedutil*) PM_GOV=schedutil ;;
            esac ;;
        esac
    fi
    case "$PM_CTX_GOV" in
        performance|walt|schedutil|powersave) PM_GOV="$PM_CTX_GOV" ;;
    esac
    pm_wr "$CFG/policy0/scaling_governor" "$PM_GOV"
    pm_wr "$CFG/policy6/scaling_governor" "$PM_GOV"
    if [ "$PM_CTX_ZONES_KERNEL" = no ]; then
        for _ci in 0 1 2 3 4 5 6 7; do
            pm_wr_opt "/sys/devices/system/cpu/cpu$_ci/online" 1
        done
        for _mp_dir in /sys/kernel/msm_performance/parameters /sys/module/msm_performance/parameters; do
            [ -d "$_mp_dir" ] || continue
            pm_wr_opt "$_mp_dir/cpu_max_freq" "0:4294967295 1:4294967295 2:4294967295 3:4294967295 4:4294967295 5:4294967295 6:4294967295 7:4294967295"
            pm_wr_opt "$_mp_dir/cpu_min_freq" "0:0 1:0 2:0 3:0 4:0 5:0 6:0 7:0"
        done
        for _pc in /sys/class/thermal/cooling_device*; do
            [ -d "$_pc" ] || continue
            pm_get _pct "$_pc/type" || continue
            case "$_pct" in pause-cpu*) echo 0 2>/dev/null > "$_pc/cur_state" ;; esac
        done
        pm_cpu_limits_wr "$a" "$b"
        [ -e "$TM/sconfig" ] && pm_wr_opt "$TM/sconfig" -1
        [ -e "$TM/temp_state" ] && pm_wr_opt "$TM/temp_state" 0
        [ -e "$TM/market_download_limit" ] && pm_wr_opt "$TM/market_download_limit" 0
        if [ "$PM_CTX_KEY" = overdrive ] || [ "$PM_CTX_NOLIMIT" = 1 ]; then
            [ -e "$TM/dynamic_tj" ] && pm_wr_opt "$TM/dynamic_tj" 1105105
            [ -e "$TM/cpu_nolimit_temp" ] && pm_wr_opt "$TM/cpu_nolimit_temp" 55000
        fi
    fi
    # Lower scaling_min_freq before scaling_max_freq so max >= min always holds (e.g. Perf HAL boost).
    _cm0=""; _cm6=""
    pm_get _cm0 "$CFG/policy0/scaling_min_freq"
    pm_get _cm6 "$CFG/policy6/scaling_min_freq"
    if pm_num "$_cm0" && [ "$_cm0" -gt "$a" ]; then pm_wr_opt "$CFG/policy0/scaling_min_freq" "$a"; fi
    if pm_num "$_cm6" && [ "$_cm6" -gt "$b" ]; then pm_wr_opt "$CFG/policy6/scaling_min_freq" "$b"; fi
    pm_write_cap "$CFG/policy0/scaling_max_freq" "$a" || return 1
    pm_write_cap "$CFG/policy6/scaling_max_freq" "$b" || return 1
    pm_get _p0 "$CFG/policy0/scaling_max_freq" && pm_get _p6 "$CFG/policy6/scaling_max_freq" &&
        pm_range "$_p0" 1 10000000 && pm_range "$_p6" 1 10000000 || return 1
    # Retry once if perf HAL launch boost momentarily clamps or raises the ceiling (~600 ms on SM8750P).
    if [ "$_p0" != "$a" ] || [ "$_p6" != "$b" ]; then
        sleep 0.7 2>/dev/null || sleep 1
        [ "$PM_CTX_ZONES_KERNEL" = no ] && pm_cpu_limits_wr "$a" "$b"
        pm_get _cm0 "$CFG/policy0/scaling_min_freq"
        pm_get _cm6 "$CFG/policy6/scaling_min_freq"
        if pm_num "$_cm0" && [ "$_cm0" -gt "$a" ]; then pm_wr_opt "$CFG/policy0/scaling_min_freq" "$a"; fi
        if pm_num "$_cm6" && [ "$_cm6" -gt "$b" ]; then pm_wr_opt "$CFG/policy6/scaling_min_freq" "$b"; fi
        pm_write_cap "$CFG/policy0/scaling_max_freq" "$a" || return 1
        pm_write_cap "$CFG/policy6/scaling_max_freq" "$b" || return 1
        pm_get _p0 "$CFG/policy0/scaling_max_freq" && pm_get _p6 "$CFG/policy6/scaling_max_freq" || return 1
    fi
    if [ "$_p0" != "$a" ] || [ "$_p6" != "$b" ]; then
        pm_get _lm0 "$CFG/policy0/scaling_min_freq"; pm_get _lm6 "$CFG/policy6/scaling_min_freq"
        pm_logw "apply_cpu: transient_clamp want=$a/$b got=$_p0/$_p6 min=$_lm0/$_lm6"
    fi

    # Lock scaling_min_freq on extreme/performance or restore original only when within ceiling.
    m0=$PM_CTX_MIN0; m6=$PM_CTX_MIN6
    if pm_num "$m0" && [ -e "$CFG/policy0/scaling_min_freq" ]; then
        [ "$m0" -le "$a" ] || m0=$a
        pm_wr_opt "$CFG/policy0/scaling_min_freq" "$m0"
    elif [ -s "$PM_SAVED/${CFG#/}/policy0/scaling_min_freq" ]; then
        pm_get _ov "$PM_SAVED/${CFG#/}/policy0/scaling_min_freq"
        # Keep the boot snapshot until exit so a transient boost cannot exceed the ceiling.
        if pm_range "$_ov" 1 "$_p0"; then
            pm_wr_opt "$CFG/policy0/scaling_min_freq" "$_ov"
        fi
    fi
    if pm_num "$m6" && [ -e "$CFG/policy6/scaling_min_freq" ]; then
        [ "$m6" -le "$b" ] || m6=$b
        pm_wr_opt "$CFG/policy6/scaling_min_freq" "$m6"
    elif [ -s "$PM_SAVED/${CFG#/}/policy6/scaling_min_freq" ]; then
        pm_get _ov "$PM_SAVED/${CFG#/}/policy6/scaling_min_freq"
        # Keep the boot snapshot until exit so a transient boost cannot exceed the ceiling.
        if pm_range "$_ov" 1 "$_p6"; then
            pm_wr_opt "$CFG/policy6/scaling_min_freq" "$_ov"
        fi
    fi
    for _pol in policy0 policy6; do
        _cp="$CFG/$_pol"
        _want=$a; [ "$_pol" != policy6 ] || _want=$b
        if ! { pm_get _mx "$_cp/scaling_max_freq" && pm_range "$_mx" 1 10000000 &&
               pm_get _mn "$_cp/scaling_min_freq" && pm_range "$_mn" 1 "$_mx"; }; then
            pm_get _mn "$_cp/scaling_min_freq"; pm_get _mx "$_cp/scaling_max_freq"
            pm_loge "cpu_bounds: policy=$_pol want=$_want min=$_mn max=$_mx"
            return 1
        fi
    done
    pm_get _ac0 "$CFG/policy0/scaling_max_freq"; pm_get _ac6 "$CFG/policy6/scaling_max_freq"
    pm_logn "apply_cpu: c0=$_ac0 c6=$_ac6 min=${m0:-auto}/${m6:-auto}"
}

# KGSL uses smaller numbers for faster levels. Unknown caps are not permission in kernel mode.
pm_gpu_allowed() {
    pm_get _gpu_tp "$GPU/thermal_pwrlevel" && pm_range "$_gpu_tp" 0 13 &&
        pm_range "$1" "$_gpu_tp" 13
}

pm_gpu_pair() {
    [ -n "$PM_CTX_ZONES_KERNEL" ] || pm_zones_kernel_var
    pm_range "$1" 0 12 && pm_range "$2" "$1" 13 || return 1
    if [ "$PM_CTX_ZONES_KERNEL" = yes ]; then
        pm_gpu_allowed "$1" || return 2
    fi
    pm_remember "$GPU/min_pwrlevel" && pm_remember "$GPU/max_pwrlevel" || return 1
    pm_get _cur_minp "$GPU/min_pwrlevel" && pm_range "$_cur_minp" 0 13 || return 1
    if [ "$PM_CTX_ZONES_KERNEL" = yes ]; then
        pm_gpu_allowed "$1" || return 2
    fi
    if [ "$_cur_minp" -lt "$1" ]; then
        pm_wr "$GPU/min_pwrlevel" "$2" || return 1
        [ "$PM_CTX_ZONES_KERNEL" != yes ] || pm_gpu_allowed "$1" || return 2
        pm_wr "$GPU/max_pwrlevel" "$1" || return 1
    else
        pm_wr "$GPU/max_pwrlevel" "$1" || return 1
        [ "$PM_CTX_ZONES_KERNEL" != yes ] || pm_gpu_allowed "$1" || return 2
        pm_wr "$GPU/min_pwrlevel" "$2" || return 1
    fi
    [ "$PM_CTX_ZONES_KERNEL" != yes ] || pm_gpu_allowed "$1" || return 2
    pm_get _gpu_max "$GPU/max_pwrlevel" && pm_get _gpu_min "$GPU/min_pwrlevel" &&
        [ "$_gpu_max" = "$1" ] && [ "$_gpu_min" = "$2" ] || return 1
    rm -f "$PM_SAVED/gpu_deferred"
}

pin_gpu() {
    [ -d "$GPU" ] || return 0
    pm_load_ctx
    _pk=$PM_CTX_KEY
    lvl=$PM_CTX_GPU
    minp=$PM_CTX_GPU_MINP
    [ "$minp" -ge "$lvl" ] || minp=$lvl
    if [ "$PM_CTX_ZONES_KERNEL" = no ]; then
        pm_gpu_clear_latch
    fi
    pm_gpu_pair "$lvl" "$minp"
    case $? in
        0) ;;
        2) if [ ! -e "$PM_SAVED/gpu_deferred" ]; then
               mkdir -p "$PM_SAVED" && touch "$PM_SAVED/gpu_deferred" || return 1
               pm_logw "gpu_defer: level=$lvl thermal=${_gpu_tp:-unknown}"
           fi
           return 0 ;;
        *) PM_FAILS=$((PM_FAILS+1)) ;;
    esac
    if [ "$PM_CTX_ZONES_KERNEL" = no ]; then
        if [ "$_pk" = overdrive ] && pm_cooler_lock_on; then
            pm_wr "$GPU/idle_timer" 10000000
            pm_wr "$GPU/ifpc" 0
        else
            pm_wr "$GPU/idle_timer" 500
            pm_wr "$GPU/ifpc" 1
        fi
        pm_wr "$GPU/wake_nice" -20
        pm_wr "$GPU/wake_timeout" 300
        if [ "$_pk" = overdrive ] || [ "$_pk" = extreme ] || [ "$PM_CTX_NOLIMIT" = 1 ]; then
            pm_wr_opt "$GPU/devfreq/mod_percent" 100
        fi
        if [ "$_pk" = overdrive ] || [ "$PM_CTX_NOLIMIT" = 1 ]; then
            pm_pin_opt "$GPU/throttling" 0
            if pm_cooler_lock_on; then
                pm_wr_opt "$GPU/default_pwrlevel" 0
                pm_pin_opt "$GPU/bus_split" 0
                if [ -e "$GPU/devfreq/min_freq" ] && [ -e "$GPU/max_gpuclk" ]; then
                    pm_get _gtop "$GPU/max_gpuclk"
                    pm_num "$_gtop" && pm_wr_opt "$GPU/devfreq/min_freq" "$_gtop"
                fi
            else
                pm_restore_one_snap "$GPU/default_pwrlevel" >/dev/null 2>&1 || true
                pm_restore_one_snap "$GPU/devfreq/min_freq" >/dev/null 2>&1 || true
            fi
        fi
    fi
    pm_get _gcm "$GPU/clock_mhz"; pm_get _gtpl "$GPU/thermal_pwrlevel"; pm_get _gmhz "$GPU/max_gpuclk"
    pm_logn "apply_gpu: cur_mhz=$_gcm tp=$_gtpl max_lvl=$lvl min_lvl=$minp max_hz=$_gmhz"
}

# Match Go's ordering when crossing the previous cap or floor.
pm_bus_caps() {
    pm_num "$2" && [ "$2" -gt 0 ] || return 1
    for _bc_node in "$BUS/$1"/*memlat*/max_freq "$BUS/$1"/*bwmon*/max_freq; do
        [ -f "$_bc_node" ] || continue
        pm_get _bc_live "$_bc_node" && pm_num "$_bc_live" || continue
        if { [ "$3" = raise ] && [ "$_bc_live" -lt "$2" ]; } ||
           { [ "$3" = lower ] && [ "$_bc_live" -gt "$2" ]; }; then
            pm_wr "$_bc_node" "$2" || continue
            if ! pm_get _bc_live "$_bc_node" || [ "$_bc_live" != "$2" ]; then
                PM_FAILS=$((PM_FAILS+1))
                pm_logw "bus_cap: mismatch $_bc_node target=$2"
            fi
        fi
    done
    return 0
}

pin_bus() {
    [ -n "$PM_CTX_KEY" ] || pm_load_ctx
    ddr=$PM_CTX_DDR
    llcc=$PM_CTX_LLCC
    _pk=$PM_CTX_KEY
    pm_bus_caps DDR "$ddr" raise
    pm_bus_caps LLCC "$llcc" raise
    _pb_ddr_min=547000
    _pb_llcc_min=350000
    case "$_pk" in
        overdrive)
            if pm_cooler_lock_on; then _pb_ddr_min=$ddr; _pb_llcc_min=$llcc
            else _pb_ddr_min=2092000; _pb_llcc_min=806000; fi ;;
        extreme)     _pb_ddr_min=1708000; _pb_llcc_min=600000 ;;
        performance) _pb_ddr_min=1555000; _pb_llcc_min=600000 ;;
    esac
    for _bv in prime prime-latfloor gold gold-compute; do
        pm_wr "$BUS/DDR/soc:qcom,memlat:ddr:$_bv/min_freq" "$_pb_ddr_min"
        _bd="$BUS/LLCC/soc:qcom,memlat:llcc:$_bv/min_freq"
        [ -e "$_bd" ] && pm_wr "$_bd" "$_pb_llcc_min"
    done
    for b in 240b3400.qcom,bwmon-llcc-gold 240b7400.qcom,bwmon-llcc-prime; do
        _bmax=""
        pm_get _bmax "$BUS/LLCC/$b/max_freq"
        if pm_num "$_bmax" && [ "$_bmax" -gt 0 ] && [ "$_bmax" -lt "$_pb_llcc_min" ]; then
            pm_wr_opt "$BUS/LLCC/$b/max_freq" "$_pb_llcc_min"
            pm_get _bmax "$BUS/LLCC/$b/max_freq"
        fi
        if pm_num "$_bmax" && [ "$_bmax" -gt 0 ] && [ "$_bmax" -lt "$_pb_llcc_min" ]; then
            pm_wr_opt "$BUS/LLCC/$b/min_freq" "$_bmax"
        else
            pm_wr_opt "$BUS/LLCC/$b/min_freq" "$_pb_llcc_min"
        fi
    done
    # Extended DDR/LLCC bwmon and memlat voters
    for _n in "$BUS"/DDR/*bwmon*/min_freq "$BUS"/DDR/*memlat*/min_freq; do
        [ -e "$_n" ] || continue
        _m="${_n%min_freq}max_freq"
        _cm=""
        pm_get _cm "$_m"
        if pm_num "$_cm" && [ "$_cm" -gt 0 ] && [ "$_cm" -lt "$_pb_ddr_min" ]; then
            pm_wr_opt "$_m" "$_pb_ddr_min"
            pm_get _cm "$_m"
        fi
        if pm_num "$_cm" && [ "$_cm" -gt 0 ] && [ "$_cm" -lt "$_pb_ddr_min" ]; then
            pm_wr_opt "$_n" "$_cm"
        else
            pm_wr_opt "$_n" "$_pb_ddr_min"
        fi
    done
    for _n in "$BUS"/LLCC/*bwmon*/min_freq "$BUS"/LLCC/*memlat*/min_freq; do
        [ -e "$_n" ] || continue
        _m="${_n%min_freq}max_freq"
        _cm=""
        pm_get _cm "$_m"
        if pm_num "$_cm" && [ "$_cm" -gt 0 ] && [ "$_cm" -lt "$_pb_llcc_min" ]; then
            pm_wr_opt "$_m" "$_pb_llcc_min"
            pm_get _cm "$_m"
        fi
        if pm_num "$_cm" && [ "$_cm" -gt 0 ] && [ "$_cm" -lt "$_pb_llcc_min" ]; then
            pm_wr_opt "$_n" "$_cm"
        else
            pm_wr_opt "$_n" "$_pb_llcc_min"
        fi
    done
    pm_wr_opt "$BUS/DDR/boost_freq" "$_pb_ddr_min"
    pm_wr_opt "$BUS/LLCC/boost_freq" "$_pb_llcc_min"
    # L3 cache bus (extreme/overdrive = top freq, performance = second highest)
    if [ -d "$BUS/L3" ] && [ -s "$BUS/L3/available_frequencies" ]; then
        pm_get _l3_freqs "$BUS/L3/available_frequencies"
        _l3_top=""; _l3_prev=""
        for _lf in $_l3_freqs; do
            pm_num "$_lf" || continue
            if [ -z "$_l3_top" ] || [ "$_lf" -gt "$_l3_top" ]; then
                _l3_prev=$_l3_top
                _l3_top=$_lf
            elif [ "$_lf" -lt "$_l3_top" ] && { [ -z "$_l3_prev" ] || [ "$_lf" -gt "$_l3_prev" ]; }; then
                _l3_prev=$_lf
            fi
        done
        _l3_want=""
        if [ "$_pk" = overdrive ] || [ "$_pk" = extreme ]; then _l3_want=$_l3_top
        elif [ "$_pk" = performance ]; then _l3_want=${_l3_prev:-$_l3_top}
        fi
        if pm_num "$_l3_want"; then
            for _n in "$BUS"/L3/*/min_freq; do
                [ -e "$_n" ] && pm_wr_opt "$_n" "$_l3_want"
            done
            pm_wr_opt "$BUS/L3/boost_freq" "$_l3_want"
        fi
    fi
    # DDRQOS bus (extreme/overdrive = top freq, performance = second highest)
    if [ -d "$BUS/DDRQOS" ] && [ -s "$BUS/DDRQOS/available_frequencies" ]; then
        pm_get _dq_freqs "$BUS/DDRQOS/available_frequencies"
        _dq_top=""; _dq_prev=""
        for _dfq in $_dq_freqs; do
            pm_num "$_dfq" || continue
            if [ -z "$_dq_top" ] || [ "$_dfq" -gt "$_dq_top" ]; then
                _dq_prev=$_dq_top
                _dq_top=$_dfq
            elif [ "$_dfq" -lt "$_dq_top" ] && { [ -z "$_dq_prev" ] || [ "$_dfq" -gt "$_dq_prev" ]; }; then
                _dq_prev=$_dfq
            fi
        done
        _dq_want=""
        if [ "$_pk" = overdrive ] || [ "$_pk" = extreme ]; then _dq_want=$_dq_top
        elif [ "$_pk" = performance ]; then _dq_want=${_dq_prev:-$_dq_top}
        fi
        if pm_num "$_dq_want"; then
            for _n in "$BUS"/DDRQOS/*/min_freq; do
                [ -e "$_n" ] && pm_wr_opt "$_n" "$_dq_want"
            done
            pm_wr_opt "$BUS/DDRQOS/boost_freq" "$_dq_want"
        fi
    fi
    # Dynamic hw_max_freq lock across all bus_dcvs domains (batch-pinned)
    _pb_bus_lines=""
    if [ "$PM_CTX_ZONES_KERNEL" = no ] && [ -d "$BUS" ] &&
       { [ "$_pk" = overdrive ] || [ "$_pk" = extreme ] || [ "$PM_CTX_NOLIMIT" = 1 ]; }; then
        for _bd in "$BUS"/*; do
            [ -f "$_bd/hw_max_freq" ] || continue
            pm_get _hw_top "$_bd/hw_max_freq"
            pm_num "$_hw_top" || continue
            for _sub in "$_bd"/*; do
                [ -f "$_sub/max_freq" ] && _pb_bus_lines="${_pb_bus_lines}${_sub}/max_freq|${_hw_top}
"
            done
        done
    fi
    # Devfreq bandwidth and latency floor tuning when present (batch-pinned max_freq)
    if [ "$_pk" = overdrive ] || [ "$PM_CTX_NOLIMIT" = 1 ]; then
        _df_list=""
        for _df in /sys/class/devfreq/*cpubw* /sys/class/devfreq/*gpubw* /sys/class/devfreq/*llccbw* /sys/class/devfreq/*ddr* /sys/class/devfreq/*llcc* /sys/class/devfreq/*l3* /sys/class/devfreq/*lat /sys/class/devfreq/*latfloor /sys/class/devfreq/*qoslat /sys/class/devfreq/*snoc_cnoc_keepalive; do
            [ -d "$_df" ] || continue
            [ -e "$_df/max_freq" ] && _pb_bus_lines="${_pb_bus_lines}${_df}/max_freq|9999000000
"
            _df_list="$_df_list $_df"
        done
    fi
    if [ -n "$_pb_bus_lines" ]; then
        printf '%s' "$_pb_bus_lines" | pm_pin_batch
    fi
    if [ "$_pk" = overdrive ] && pm_cooler_lock_on; then
        for _df in $_df_list; do
            pm_get _dmax "$_df/max_freq"
            pm_num "$_dmax" && pm_wr_opt "$_df/min_freq" "$_dmax"
        done
    fi
    pm_bus_caps DDR "$PM_CTX_DDR" lower
    pm_bus_caps LLCC "$PM_CTX_LLCC" lower
    pm_get _b_dc "$BUS/DDR/cur_freq"; pm_get _b_lc "$BUS/LLCC/cur_freq"
    pm_get _b_l3 "$BUS/L3/cur_freq"; pm_get _b_dq "$BUS/DDRQOS/cur_freq"
    pm_logn "apply_bus: ddr=$_b_dc/$ddr llcc=$_b_lc/$llcc l3=$_b_l3 ddrqos=$_b_dq"
}

PM_SPOOF_STATE="$PM_DIR/.spoof"

# Tiers: off | lock | normal | max ("on" accepted as alias for max).
apply_temp_spoof() {
    want=$(cat "$PM_SPOOF_STATE" 2>/dev/null)
    case "$want" in
        on|max) TIER=max ;;
        normal) TIER=normal ;;
        lock)   TIER=lock ;;
        *)      TIER=off ;;
    esac
    pm_load_ctx
    pm_build_zone_cache
    case "$TIER" in
        max|normal)
            [ -n "$PM_CTX_ZONES_KERNEL" ] || pm_zones_kernel_var
            if [ "$PM_CTX_ZONES_KERNEL" != no ]; then
                pm_logw "spoof: rejected tier=$TIER under kernel thermal policy"
                return 1
            fi
            [ "$TIER" = normal ] && _keep=$PM_SPOOF_CORE || _keep=$PM_SPOOFABLE
            if [ "$TIER" = max ] && [ "$PM_CTX_NOLIMIT" = 1 ]; then
                _keep="$_keep$PM_OD_SPOOFABLE"
            fi
            if [ "$_keep" = " " ] || { [ "$PM_CTX_NOLIMIT" != 1 ] && ! pm_sample; }; then
                pm_loge "spoof: cannot enable tier=$TIER sensors invalid or zone set empty"
                return 1
            fi ;;
        *) _keep="" ;;
    esac
    # Fast idempotent paths: avoid resetting thermalservice and rewriting 22 zones unchanged.
    _em_has=0
    for _ef in "$PM_SAVED"/emulated/*; do [ -f "$_ef" ] && { _em_has=1; break; }; done
    if [ "$TIER" = off ]; then
        if [ "$_em_has" = 0 ] && [ ! -f "$PM_SAVED/override" ]; then
            rm -f "$PM_DIR/.override"
            pm_logn "spoof: tier=off"
            return 0
        fi
    elif [ "$TIER" = lock ]; then
        if [ "$_em_has" = 0 ] && [ -f "$PM_SAVED/override" ]; then
            pm_logn "spoof: tier=lock (kept)"
            return 0
        fi
    elif [ -f "$PM_SAVED/override" ] && [ "$_em_has" = 1 ]; then
        _sp_match=1; _sp_need=0; _sp_have=0
        for _sz in $_keep; do
            _sp_need=$((_sp_need + 1))
            _ef="$PM_SAVED/emulated/$_sz"
            [ -f "$_ef" ] && pm_get _et "$_ef" && pm_get _lt "/sys/class/thermal/thermal_zone$_sz/type" &&
                [ "$_et" = "$_lt" ] || { _sp_match=0; break; }
        done
        if [ "$_sp_match" = 1 ]; then
            for _ef in "$PM_SAVED"/emulated/*; do [ -f "$_ef" ] && _sp_have=$((_sp_have + 1)); done
            if [ "$_sp_have" = "$_sp_need" ]; then
                pm_logn "spoof: tier=$TIER (kept)"
                return 0
            fi
        fi
    fi
    pm_clear_spoof || { pm_loge "spoof: failed to clear previous spoof state"; return 1; }
    for _sz in $_keep; do
        _zone=/sys/class/thermal/thermal_zone$_sz
        if ! { pm_get _type "$_zone/type" && { pm_zone_spoofable "$_sz" "$_type" || { [ "$PM_CTX_NOLIMIT" = 1 ] && pm_zone_is_od_extra "$_sz" "$_type" && [ "$_type" != ddr ] && [ "$_type" != socd ]; }; }; }; then
            pm_loge "spoof: refused zone=$_sz"
            return 1
        fi
        if ! { mkdir -p -m 700 "$PM_SAVED/emulated" && echo "$_type" > "$PM_SAVED/emulated/$_sz" &&
            echo 25000 > "$_zone/emul_temp"; }; then
            pm_loge "spoof: write emul_temp failed zone=$_sz type=$_type"
            return 1
        fi
    done
    if [ "$TIER" != off ]; then
        if ! { mkdir -p "$PM_SAVED" && touch "$PM_SAVED/override" &&
            timeout 3 cmd thermalservice override-status 0 >/dev/null 2>&1; }; then
            pm_loge "spoof: thermalservice override-status failed tier=$TIER"
            return 1
        fi
    fi
    pm_logn "spoof: tier=$TIER"
}

pm_clear_spoof() {
    _fail=0
    for _f in "$PM_SAVED"/emulated/*; do
        [ -f "$_f" ] || continue
        _sz=${_f##*/}
        _zone=/sys/class/thermal/thermal_zone$_sz
        if ! { pm_get _old "$_f" && pm_get _new "$_zone/type" && [ "$_old" = "$_new" ] &&
            echo 0 > "$_zone/emul_temp" && rm -f "$_f"; }; then
            pm_loge "spoof_clear_fail: zone=$_sz old=${_old:-none} new=${_new:-none}"
            _fail=1
        fi
    done
    if [ -f "$PM_SAVED/override" ]; then
        if ! { timeout 3 cmd thermalservice reset >/dev/null 2>&1 && rm -f "$PM_SAVED/override"; }; then
            pm_loge "spoof_clear_fail: thermalservice reset failed"
            _fail=1
        fi
    fi
    rm -f "$PM_DIR/.override"
    return "$_fail"
}

tune_mem() {
    # Keep stock min_free_kbytes (>=32768) and never touch MGLRU or
    # compaction_proactiveness on 6.6 kernels to avoid unreclaimable file-cache OOM storms.
    _mf=$(pm_cat /proc/sys/vm/min_free_kbytes 2>/dev/null)
    if pm_num "$_mf" && [ "$_mf" -lt 32768 ]; then
        pm_wr /proc/sys/vm/min_free_kbytes 32768
    fi
    pm_wr /proc/sys/vm/extfrag_threshold 500
}

tune_sched() {
    [ -n "$PM_CTX_KEY" ] || pm_load_ctx
    if [ "$PM_CTX_KEY" = overdrive ] || [ "$PM_CTX_NOLIMIT" = 1 ]; then
        pm_wr_opt /sys/kernel/debug/sched/base_slice_ns 1000000
        pm_wr_opt /sys/kernel/debug/sched/migration_cost_ns 500000
        pm_wr /dev/cpuctl/top-app/cpu.uclamp.latency_sensitive 1
        pm_wr /dev/cpuctl/top-app/cpu.uclamp.min 100
        pm_wr_opt /dev/cpuctl/foreground/cpu.uclamp.min 60
        pm_wr /dev/cpuctl/background/cpu.uclamp.max 10
        pm_wr /proc/sys/kernel/sched_util_clamp_min_rt_default 1024
        pm_wr_opt /dev/cpuset/top-app/cpus 0-7
        pm_wr_opt /dev/cpuset/background/cpus 0-1
        pm_wr_opt /dev/cpuset/system-background/cpus 0-3
    elif [ "$PM_CTX_KEY" = extreme ]; then
        pm_wr_opt /sys/kernel/debug/sched/base_slice_ns 1200000
        pm_wr_opt /sys/kernel/debug/sched/migration_cost_ns 350000
        pm_wr /dev/cpuctl/top-app/cpu.uclamp.latency_sensitive 1
        pm_wr /dev/cpuctl/top-app/cpu.uclamp.min 80
        pm_wr_opt /dev/cpuctl/foreground/cpu.uclamp.min 40
        pm_wr /dev/cpuctl/background/cpu.uclamp.max 12
        pm_wr /proc/sys/kernel/sched_util_clamp_min_rt_default 896
    else
        pm_wr_opt /sys/kernel/debug/sched/base_slice_ns 1500000
        pm_wr_opt /sys/kernel/debug/sched/migration_cost_ns 250000
        pm_wr /dev/cpuctl/top-app/cpu.uclamp.latency_sensitive 1
        pm_wr /dev/cpuctl/top-app/cpu.uclamp.min 60
        pm_wr /dev/cpuctl/background/cpu.uclamp.max 16
        pm_wr /proc/sys/kernel/sched_util_clamp_min_rt_default 768
    fi
}

# WALT sched_boost is a refcounted vote interface (1 adds a vote, -1 removes it).
# Track our single vote outside pm_remember so repeated applies never leak votes
# and restore.sh cleanly releases exactly our vote without hitting reboot_required.
pm_walt_boost_on() {
    [ -e /proc/sys/walt/sched_boost ] || return 0
    [ ! -f "$PM_SAVED/walt_sched_boost_voted" ] || return 0
    if mkdir -p "$PM_SAVED" && echo 1 > /proc/sys/walt/sched_boost 2>/dev/null; then
        touch "$PM_SAVED/walt_sched_boost_voted"
    fi
}

pm_walt_boost_off() {
    [ -f "$PM_SAVED/walt_sched_boost_voted" ] || return 0
    if [ ! -e /proc/sys/walt/sched_boost ] || echo -1 > /proc/sys/walt/sched_boost 2>/dev/null; then
        rm -f "$PM_SAVED/walt_sched_boost_voted"
        return 0
    fi
    return 1
}

# Qualcomm WALT enforces downmigrate <= upmigrate on every write.
# Lower down first when decreasing; raise up first when increasing.
pm_walt_migrate_pair() {
    _mp_un=$1; _mp_dn=$2; _mp_uv=$3; _mp_dv=$4
    _mp_u1=${_mp_uv%% *}
    _mp_cd=$(pm_cat "$_mp_dn"); _mp_cd=${_mp_cd%% *}
    if pm_num "$_mp_u1" && pm_num "$_mp_cd" && [ "$_mp_u1" -le "$_mp_cd" ]; then
        pm_wr_opt "$_mp_dn" "$_mp_dv"
        pm_wr_opt "$_mp_un" "$_mp_uv"
    else
        pm_wr_opt "$_mp_un" "$_mp_uv"
        pm_wr_opt "$_mp_dn" "$_mp_dv"
    fi
}

pm_tune_walt_policies() {
    [ -n "$PM_CTX_KEY" ] || pm_load_ctx
    _whi=50; _wdn=25000
    case "$PM_CTX_KEY" in
        overdrive)   _whi=40; _wdn=40000 ;;
        extreme)     _whi=50; _wdn=25000 ;;
        performance) _whi=60; _wdn=20000 ;;
    esac
    for _pw in "$CFG/policy0/walt" "$CFG/policy6/walt"; do
        _wt=0
        while [ ! -d "$_pw" ] && [ "$_wt" -lt 10 ]; do
            sleep 0.05 2>/dev/null || sleep 1
            _wt=$((_wt + 1))
        done
        [ -d "$_pw" ] || continue
        pm_wr_opt "$_pw/adaptive_high_freq" 0
        pm_wr_opt "$_pw/adaptive_low_freq" 0
        pm_wr_opt "$_pw/up_rate_limit_us" 0
        pm_wr_opt "$_pw/down_rate_limit_us" "$_wdn"
        pm_wr_opt "$_pw/hispeed_load" "$_whi"
        pm_wr_opt "$_pw/pl" 1
    done
}

tune_walt_core() {
    [ -n "$PM_CTX_KEY" ] || pm_load_ctx
    IB=/proc/sys/walt/input_boost
    [ -d /proc/sys/walt ] || return 0
    _upm=""
    pm_get _upm "$PM_UPMIG"
    if ! pm_num "$_upm"; then
        case "$PM_CTX_KEY" in
            overdrive) _upm=25 ;;
            extreme)   _upm=35 ;;
            *)         _upm=45 ;;
        esac
    fi
    _dnm=$((_upm - 15)); [ "$_dnm" -ge 5 ] || _dnm=5
    if [ "$PM_CTX_KEY" = overdrive ] || [ "$PM_CTX_NOLIMIT" = 1 ]; then
        pm_wr_opt "$IB/input_boost_freq" "3532800 3532800 3532800 3532800 3532800 3532800 4320000 4320000"
        pm_wr_opt "$IB/input_boost_ms" 1000
        pm_wr_opt /proc/sys/walt/sched_ed_boost 100
        pm_wr_opt /proc/sys/walt/sched_pipeline_busy_boost_pct 50
    elif [ "$PM_CTX_KEY" = extreme ]; then
        pm_wr_opt "$IB/input_boost_freq" "3072000 3072000 3072000 3072000 3072000 3072000 4320000 4320000"
        pm_wr_opt "$IB/input_boost_ms" 600
        pm_wr_opt /proc/sys/walt/sched_ed_boost 70
        pm_wr_opt /proc/sys/walt/sched_pipeline_busy_boost_pct 40
    else
        pm_wr_opt "$IB/input_boost_freq" "2841600 2841600 2841600 2841600 2841600 2841600 4320000 4320000"
        pm_wr_opt "$IB/input_boost_ms" 400
        pm_wr_opt /proc/sys/walt/sched_ed_boost 50
        pm_wr_opt /proc/sys/walt/sched_pipeline_busy_boost_pct 30
    fi
    pm_wr_opt /proc/sys/walt/sched_high_perf_cluster_freq_cap 2147483647
    pm_walt_boost_on
    pm_wr_opt /proc/sys/walt/sched_ravg_window_nr_ticks 2
    if [ "$PM_CTX_KEY" = overdrive ] || [ "$PM_CTX_NOLIMIT" = 1 ]; then
        pm_wr_opt /proc/sys/walt/walt_rtg_cfs_boost_prio 99
        pm_wr_opt /proc/sys/walt/walt_low_latency_task_threshold 1
        pm_wr_opt /proc/sys/walt/sched_pipeline_util_thres 1
        pm_wr_opt /proc/sys/walt/sched_disable_mvp_thres 1
        pm_wr_opt /proc/sys/walt/cluster0/smart_freq/ipc_freq_levels "3532800 3532800 3532800 3532800 3532800"
        pm_wr_opt /proc/sys/walt/cluster1/smart_freq/ipc_freq_levels "4320000 4320000 4320000 4320000 4320000"
    elif [ "$PM_CTX_KEY" = extreme ]; then
        pm_wr_opt /proc/sys/walt/walt_rtg_cfs_boost_prio 110
        pm_wr_opt /proc/sys/walt/walt_low_latency_task_threshold 128
        pm_wr_opt /proc/sys/walt/sched_pipeline_util_thres 100
        pm_wr_opt /proc/sys/walt/cluster0/smart_freq/ipc_freq_levels "2918400 3072000 3321600 3532800 3532800"
        pm_wr_opt /proc/sys/walt/cluster1/smart_freq/ipc_freq_levels "3801600 4089600 4320000 4320000 4320000"
    else
        pm_wr_opt /proc/sys/walt/walt_rtg_cfs_boost_prio 110
        pm_wr_opt /proc/sys/walt/cluster0/smart_freq/ipc_freq_levels "2400000 2745600 2918400 3072000 3321600"
        pm_wr_opt /proc/sys/walt/cluster1/smart_freq/ipc_freq_levels "3513600 3801600 3801600 4089600 4089600"
    fi
    pm_wr_opt /proc/sys/walt/sched_asymcap_boost 1
    _up_cur=""
    pm_get _up_cur /proc/sys/walt/sched_upmigrate
    set -- $_up_cur
    if [ "$#" -lt 2 ]; then
        pm_walt_migrate_pair /proc/sys/walt/sched_upmigrate /proc/sys/walt/sched_downmigrate "$_upm" "$_dnm"
    else
        pm_walt_migrate_pair /proc/sys/walt/sched_upmigrate /proc/sys/walt/sched_downmigrate "$_upm $((_upm + 10))" "$_dnm $((_dnm + 10))"
    fi
    pm_walt_migrate_pair /proc/sys/walt/sched_group_upmigrate /proc/sys/walt/sched_group_downmigrate "$_upm" "$_dnm"
    pm_wr_opt /proc/sys/walt/sched_conservative_pl 0
    pm_wr_opt /proc/sys/walt/sched_busy_hyst_ns 10000000
    pm_wr_opt /proc/sys/walt/sched_busy_hysteresis_enable_cpus 255
    pm_wr_opt /proc/sys/walt/sched_force_lb_enable 0
    case "$PM_CTX_KEY" in
        overdrive|extreme)
            pm_pin_opt /sys/module/lpm_levels/parameters/lpm_ipi_prediction 0
            pm_pin_opt /sys/module/lpm_levels/parameters/lpm_prediction 0
            pm_pin_opt /sys/module/lpm_levels/parameters/bias_hyst 2 ;;
    esac
}
tune_walt() {
    tune_walt_core
    pm_tune_walt_policies
}

pm_clear_cpuidle() {
    for _sf in "$PM_SAVED"/sys/devices/system/cpu/cpu*/cpuidle/state*/disable "$PM_SAVED"/sys/devices/system/cpu/qcom_lpm/parameters/sleep_disabled; do
        [ -f "$_sf" ] || continue
        _node=${_sf#"$PM_SAVED"}
        pm_get _ov "$_sf" && echo "$_ov" 2>/dev/null > "$_node" && rm -f "$_sf"
    done
}

tune_cpuidle() {
    _ci_v=""
    pm_get _ci_v "$PM_CPUIDLE"
    if [ "$_ci_v" = "1" ]; then
        for _st in /sys/devices/system/cpu/cpu*/cpuidle/state[1-9]*/disable; do
            [ -e "$_st" ] && pm_wr_opt "$_st" 1
        done
        pm_wr_opt /sys/devices/system/cpu/qcom_lpm/parameters/sleep_disabled Y
    else
        pm_clear_cpuidle
    fi
}

tune_io() {
    pm_wr /sys/class/block/sda/queue/read_ahead_kb 1024
    pm_wr /sys/class/block/sda/queue/max_sectors_kb 1024
    pm_wr /sys/block/sda/queue/add_random 0
    for _q in /sys/block/sd*/queue; do
        [ -d "$_q" ] || continue
        pm_wr_opt "$_q/iostats" 0
        pm_wr_opt "$_q/nomerges" 2
        pm_wr_opt "$_q/nr_requests" 256
    done
    for d in /sys/fs/f2fs/dm-*; do
        [ -d "$d" ] || continue
        pm_wr "$d/cp_interval" 120
        pm_wr "$d/ram_thresh" 2
    done
}

pm_restore_joyose() {
    [ -f "$PM_PERSIST/joyose_disabled" ] || return 0
    if command -v pm >/dev/null 2>&1 &&
       pm enable --user 0 com.xiaomi.joyose >/dev/null 2>&1 &&
       pm list packages -e --user 0 com.xiaomi.joyose 2>/dev/null | grep -qx 'package:com.xiaomi.joyose'; then
        rm -f "$PM_PERSIST/joyose_disabled" || return 1
        pm_logn "joyose: re-enabled"
        return 0
    fi
    pm_loge "restore_failed: joyose not re-enabled"
    return 1
}

tune_joyose() {
    _jy_v=""
    pm_get _jy_v "$PM_JOYOSE"
    if [ "$_jy_v" = "1" ]; then
        command -v pm >/dev/null 2>&1 || return 0
        pm list packages -e --user 0 com.xiaomi.joyose 2>/dev/null | grep -qx 'package:com.xiaomi.joyose' || return 0
        mkdir -p "$PM_PERSIST" && touch "$PM_PERSIST/joyose_disabled" || return 1
        command -v am >/dev/null 2>&1 && am force-stop com.xiaomi.joyose >/dev/null 2>&1
        pm disable-user --user 0 com.xiaomi.joyose >/dev/null 2>&1 &&
            pm list packages -d --user 0 com.xiaomi.joyose 2>/dev/null | grep -qx 'package:com.xiaomi.joyose' || return 1
        pm_logn "joyose: disabled"
    else
        pm_restore_joyose
    fi
}

pm_core_disable() {
    # Some ROMs expose a read-only zero. No transition or snapshot needed in that case.
    if pm_get _cc_cur "$1" && [ "$_cc_cur" = 0 ]; then return 0; fi
    pm_wr "$1" 0 || return 1
    if ! pm_get _cc_cur "$1" || [ "$_cc_cur" != 0 ]; then
        PM_FAILS=$((PM_FAILS + 1))
        pm_loge "core_verify: $1 want=0 got=${_cc_cur:-unknown}"
        return 1
    fi
}
pm_core_ctl_unlock() {
    for _cc_pair in "cpu0:6" "cpu6:2"; do
        _cc_c=${_cc_pair%%:*}
        _cc_n=${_cc_pair#*:}
        _cc_d="/sys/devices/system/cpu/$_cc_c/core_ctl"
        if [ -e "$_cc_d/max_cpus" ] && [ -e "$_cc_d/min_cpus" ]; then
            if pm_get _cc_a "$_cc_d/max_cpus" && [ "$_cc_a" = "$_cc_n" ] &&
               pm_get _cc_b "$_cc_d/min_cpus" && [ "$_cc_b" = "$_cc_n" ]; then
                continue
            fi
            pm_wr_opt "$_cc_d/enable" 1
            pm_wr_opt "$_cc_d/max_cpus" "$_cc_n"
            pm_wr_opt "$_cc_d/min_cpus" "$_cc_n"
        fi
    done
}

pm_quiet_vendor_sched() {
    pm_pin_batch <<'PM_QVS'
/sys/module/metis/parameters/cluaff_control|0
/sys/module/metis/parameters/mi_fboost_enable|0
/sys/module/metis/parameters/mi_freq_enable|0
/sys/module/metis/parameters/mi_link_enable|0
/sys/module/metis/parameters/mi_switch_enable|0
/sys/module/metis/parameters/mi_viptask|0
/sys/module/metis/parameters/mpc_fboost_enable|0
/sys/module/metis/parameters/vip_link_enable|0
/sys/module/migt/parameters/glk_disable|1
/sys/module/migt/parameters/mi_freq_enable|0
/sys/module/migt/parameters/glk_freq_limit_start|0
/sys/module/migt/parameters/glk_freq_limit_walt|0
/sys/module/migt/parameters/glk_maxfreq|0 0 0
/sys/module/migt/parameters/migt_ceiling_freq|0:0 1:0 2:0 3:0 4:0 5:0 6:0 7:0
/sys/module/migt/parameters/migt_freq|0:0 1:0 2:0 3:0 4:0 5:0 6:0 7:0
/sys/module/migt/parameters/glk_fbreak_enable|0
/sys/module/migt/parameters/thermal_break_enable|0
/sys/module/migt/parameters/is_break_enable|0
/sys/module/migt/parameters/force_cluster_sched_enable|0
/sys/module/migt/parameters/force_stask_to_big|0
/sys/module/migt/parameters/render_prefer_cluster|-1
/sys/module/migt/parameters/vip_prefer_cluster|-1
/sys/module/migt/parameters/force_reset_runtime|0
/sys/module/mi_game/parameters/mi_freq_enable|0
/sys/module/migt/parameters/flw_enable|0
/sys/module/migt/parameters/flw_freq_enable|0
/sys/module/migt/parameters/frame_boost_enable|0
/sys/module/migt/parameters/flt_cal_freq_enable|0
/sys/module/mist/parameters/mist_memlat_vote_enable|0
PM_QVS
    pm_wr_opt /sys/module/perfmgr/parameters/load_scaling_y 1
    pm_pin_opt /proc/sys/glk/glk_disable 1
    pm_pin_opt /proc/sys/glk/freq_break_enable 0
    pm_pin_opt /proc/sys/glk/game_maxfreq_limit "0 0 0"
    pm_pin_opt /proc/sys/migt/enable_pkg_monitor 0
    pm_pin_opt /proc/sys/migt/boost_pid 0
    pm_wr_opt /sys/class/thermal/power_save/powersave_mode 0
}

pm_prep_saved_dirs() {
    [ -d "$PM_SAVED/modes/sys/module/migt/parameters" ] && return 0
    _pd_list="$PM_SAVED/services \
$PM_SAVED$CFG/policy0 $PM_SAVED$CFG/policy6 $PM_SAVED$CFG/policy0/walt $PM_SAVED$CFG/policy6/walt \
$PM_SAVED$GPU $PM_SAVED$GPU/devfreq \
$PM_SAVED$BUS/DDR $PM_SAVED$BUS/LLCC $PM_SAVED$BUS/L3 $PM_SAVED$BUS/DDRQOS \
$PM_SAVED/sys/module/metis/parameters $PM_SAVED/sys/module/migt/parameters \
$PM_SAVED/sys/module/mi_game/parameters $PM_SAVED/sys/module/mist/parameters \
$PM_SAVED/sys/module/perfmgr/parameters $PM_SAVED/sys/module/lpm_levels/parameters \
$PM_SAVED/modes/sys/module/metis/parameters $PM_SAVED/modes/sys/module/migt/parameters \
$PM_SAVED/modes/sys/module/mi_game/parameters $PM_SAVED/modes/sys/module/mist/parameters \
$PM_SAVED/modes/sys/module/lpm_levels/parameters \
$PM_SAVED/proc/sys/vm $PM_SAVED/proc/sys/kernel $PM_SAVED/proc/sys/glk $PM_SAVED/proc/sys/migt \
$PM_SAVED/proc/sys/walt $PM_SAVED/proc/sys/walt/input_boost \
$PM_SAVED/proc/sys/walt/cluster0/smart_freq $PM_SAVED/proc/sys/walt/cluster1/smart_freq \
$PM_SAVED/dev/cpuctl/top-app $PM_SAVED/dev/cpuctl/foreground $PM_SAVED/dev/cpuctl/background \
$PM_SAVED/dev/cpuset/top-app $PM_SAVED/dev/cpuset/background $PM_SAVED/dev/cpuset/system-background \
$PM_SAVED/sys/class/block/sda/queue $PM_SAVED/sys/block/sda/queue \
$PM_SAVED/sys/kernel/mm/lru_gen $PM_SAVED/sys/kernel/debug/sched \
$PM_SAVED/sys/class/thermal/power_save $PM_SAVED/sys/devices/system/cpu/qcom_lpm/parameters"
    for _z in $PM_COMPUTE_ZONES; do
        _pd_list="$_pd_list $PM_SAVED/sys/class/thermal/thermal_zone$_z"
    done
    for _bd in "$BUS"/*/*; do
        [ -d "$_bd" ] && _pd_list="$_pd_list $PM_SAVED$_bd $PM_SAVED/modes$_bd"
    done
    for _qd in /sys/block/sd*/queue; do
        [ -d "$_qd" ] && _pd_list="$_pd_list $PM_SAVED$_qd"
    done
    for _fd in /sys/fs/f2fs/dm-*; do
        [ -d "$_fd" ] && _pd_list="$_pd_list $PM_SAVED$_fd"
    done
    for _cd in /sys/devices/system/cpu/cpu*/cpuidle/state[1-9]*; do
        [ -d "$_cd" ] && _pd_list="$_pd_list $PM_SAVED$_cd"
    done
    mkdir -p $_pd_list 2>/dev/null || true
}

pm_reconcile() {
    . "$PM_DIR/lib/thermal.sh"
    pm_load_ctx
    if [ "$PM_CTX_ZONES_KERNEL" = yes ]; then
        pm_od_release_extras || return 1
        pm_thermal_revert || return 1
        _sp_v=""
        pm_get _sp_v "$PM_DIR/.spoof"
        case "$_sp_v" in normal|max|on) rm -f "$PM_DIR/.spoof" ;; esac
    else
        pm_thermal_swap "$PM_CTX_KEY" || return 1
    fi
    disable_compute_zones && apply_temp_spoof
}

_pm_apply_all_body() {
    PM_FAILS=0
    PM_SKIPS=0
    PM_SKIP_ROWS=""
    PM_CL_NOTICE=""
    if ! pm_state_rebuild; then
        pm_loge "apply_abort: state_rebuild failed"
        return 1
    fi
    pm_load_ctx
    pm_thresholds
    pm_logn "apply_start: preset=$PM_CTX_KEY zones=$PM_CTX_ZONES_RAW nolimit=$NOLIMIT"
    ensure_thermald
    if [ "$(getprop init.svc.mi_thermald)" != running ]; then
        pm_loge "apply_abort: mi_thermald not running svc=$(getprop init.svc.mi_thermald)"
        return 1
    fi
    pm_build_zone_cache
    pm_thresholds
    if [ "$NOLIMIT" != "1" ] && ! pm_thermal_ready; then
        pm_loge "apply_abort: precheck temp/sensors tc=$PM_TMAX/$PM_TRIPC ts=$PM_TSKIN/$PM_TRIPS ddr=$PM_DDR_PEAK/$PM_TRIPDDR cpu=$PM_CPU_OK gpu=$PM_GPU_OK"
        return 1
    fi
    if ! pm_rom_supported; then
        pm_atomic "$PM_ZONES" kernel || return 1
        PM_CTX_ZONES_RAW=kernel
        PM_CTX_ZONES_KERNEL=yes
    fi
    # Pre-boost CPU ceilings (only after precheck thermal guard passes) so cold switches run at full speed.
    _pb_a=$PM_CTX_A; _pb_b=$PM_CTX_B
    _pb_c0=""; _pb_c6=""
    pm_get _pb_c0 "$CFG/policy0/scaling_max_freq"
    pm_get _pb_c6 "$CFG/policy6/scaling_max_freq"
    if pm_num "$_pb_a" && pm_num "$_pb_c0" && [ "$_pb_a" -gt "$_pb_c0" ]; then
        pm_write_cap "$CFG/policy0/scaling_max_freq" "$_pb_a" >/dev/null 2>&1 || true
    fi
    if pm_num "$_pb_b" && pm_num "$_pb_c6" && [ "$_pb_b" -gt "$_pb_c6" ]; then
        pm_write_cap "$CFG/policy6/scaling_max_freq" "$_pb_b" >/dev/null 2>&1 || true
    fi
    . "$PM_DIR/lib/thermal.sh"
    if [ "$PM_CTX_ZONES_KERNEL" = no ]; then
        pm_prep_saved_dirs
        # Pipeline: deploy 47 tables (fast-path skips restart on shared high-tier table) then apply tweaks.
        if ! pm_thermal_swap_start "$PM_CTX_KEY"; then
            pm_loge "apply_abort: thermal_swap_start failed"
            return 1
        fi
        touch "$PM_DIR/.module_tweaks" || return 1
        if ! { disable_compute_zones && apply_temp_spoof; }; then
            pm_thermal_swap_finish >/dev/null 2>&1 || true
            pm_loge "apply_abort: zones/spoof failed"
            return 1
        fi
        pm_wr /sys/module/perfmgr/parameters/perfmgr_enable 0
        pm_core_ctl_unlock
        pm_core_disable /sys/devices/system/cpu/cpu0/core_ctl/enable
        pm_core_disable /sys/devices/system/cpu/cpu6/core_ctl/enable
        pm_quiet_vendor_sched
        pin_boost_daemons
        tune_mem
        tune_sched
        tune_walt_core
        tune_cpuidle
        tune_io
        tune_joyose || PM_FAILS=$((PM_FAILS+1))
        pm_setting secure user_refresh_rate 144 || { PM_FAILS=$((PM_FAILS+1)); pm_loge "setting_fail: secure user_refresh_rate"; }
        pm_setting secure miui_refresh_rate 144 || { PM_FAILS=$((PM_FAILS+1)); pm_loge "setting_fail: secure miui_refresh_rate"; }
        pm_setting secure speed_mode_enable 1 >/dev/null 2>&1 || pm_logd "setting_skip: secure speed_mode_enable"
        pm_setting system peak_refresh_rate 144.0 >/dev/null 2>&1 || true
        pm_setting system min_refresh_rate 60.0 >/dev/null 2>&1 || true
        if ! pm_thermal_swap_finish; then
            pm_loge "apply_abort: thermal_swap_finish failed"
            return 1
        fi
        pm_thresholds
        if [ "$NOLIMIT" != "1" ] && ! pm_thermal_ready; then
            pm_loge "apply_abort: postcheck temp/sensors tc=$PM_TMAX/$PM_TRIPC ts=$PM_TSKIN/$PM_TRIPS ddr=$PM_DDR_PEAK/$PM_TRIPDDR cpu=$PM_CPU_OK gpu=$PM_GPU_OK"
            return 1
        fi
        if ! pin_cpu; then
            pm_loge "apply_abort: pin_cpu failed"
            return 1
        fi
        if [ "$PM_GOV" = walt ]; then pm_tune_walt_policies; fi
        pin_bus
        pin_gpu
        if [ "$PM_CTX_NOLIMIT" = 1 ]; then
            pm_od_seal_thermal
        fi
    else
        if ! pm_reconcile; then
            pm_loge "apply_abort: reconcile failed zones=$PM_CTX_ZONES_RAW"
            return 1
        fi
        pm_thresholds
        if [ "$NOLIMIT" != "1" ] && ! pm_thermal_ready; then
            pm_loge "apply_abort: postcheck temp/sensors tc=$PM_TMAX/$PM_TRIPC ts=$PM_TSKIN/$PM_TRIPS ddr=$PM_DDR_PEAK/$PM_TRIPDDR cpu=$PM_CPU_OK gpu=$PM_GPU_OK"
            return 1
        fi
        if ! pin_cpu; then
            pm_loge "apply_abort: pin_cpu failed"
            return 1
        fi
        pin_bus
        pin_gpu
    fi
    rm -f "$PM_DIR/.refresh_cache"
    pm_logn "apply_done: failures=$PM_FAILS skipped=$PM_SKIPS nolimit=$NOLIMIT"
    if [ "$PM_SKIPS" = 0 ] || ! pm_atomic "$PM_DIR/.skip_details" "$PM_SKIP_ROWS"; then
        rm -f "$PM_DIR/.skip_details"
    fi
    pm_atomic "$PM_DIR/.skips" "$PM_SKIPS" || return 1
    pm_atomic "$PM_DIR/.failures" "$PM_FAILS"
}
pm_apply_all() {
    _pa_own_batch=0
    if pm_policy_batch_begin; then _pa_own_batch=1; fi
    _pm_apply_all_body
    _pa_rc=$?
    [ "$_pa_own_batch" = 1 ] && pm_policy_batch_end || true
    return "$_pa_rc"
}
