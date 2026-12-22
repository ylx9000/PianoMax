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

# Always leave thermal cooling devices, GPU power management and vendor services in charge.
pm_fast_profile() {
    case "$(pm_preset_key)" in performance|extreme|overdrive) return 0 ;; *) return 1 ;; esac
}

pin_cpu() {
    a=$(pm_target0); b=$(pm_target6)
    pm_remember "$CFG/policy0/scaling_min_freq" && pm_remember "$CFG/policy6/scaling_min_freq" || return 1
    pm_remember "$CFG/policy0/scaling_max_freq" && pm_remember "$CFG/policy6/scaling_max_freq" || return 1
    PM_GOV=performance
    if ! pm_fast_profile; then
        PM_GOV=$(pm_cat "$CFG/policy0/scaling_governor")
        case "$PM_GOV" in performance|"")
            case "$(pm_cat "$CFG/policy0/scaling_available_governors")" in
                *walt*) PM_GOV=walt ;; *schedutil*) PM_GOV=schedutil ;;
            esac ;;
        esac
    fi
    [ -f "$PM_DIR/.gov" ] && { g=$(pm_cat "$PM_DIR/.gov"); case "$g" in
        performance|walt|schedutil|powersave) PM_GOV="$g" ;;
    esac; }
    pm_wr "$CFG/policy0/scaling_governor" "$PM_GOV"
    pm_wr "$CFG/policy6/scaling_governor" "$PM_GOV"
    # Lower scaling_min_freq before scaling_max_freq so max >= min always holds (e.g. Perf HAL boost).
    _cm0=$(pm_cat "$CFG/policy0/scaling_min_freq")
    _cm6=$(pm_cat "$CFG/policy6/scaling_min_freq")
    if pm_num "$_cm0" && [ "$_cm0" -gt "$a" ]; then pm_wr_opt "$CFG/policy0/scaling_min_freq" "$a"; fi
    if pm_num "$_cm6" && [ "$_cm6" -gt "$b" ]; then pm_wr_opt "$CFG/policy6/scaling_min_freq" "$b"; fi
    pm_write_cap "$CFG/policy0/scaling_max_freq" "$a" || return 1
    pm_write_cap "$CFG/policy6/scaling_max_freq" "$b" || return 1
    pm_get _p0 "$CFG/policy0/scaling_max_freq" && pm_get _p6 "$CFG/policy6/scaling_max_freq" &&
        pm_range "$_p0" 1 10000000 && pm_range "$_p6" 1 10000000 || return 1
    # Retry once if perf HAL launch boost momentarily clamps or raises the ceiling (~600 ms on SM8750P).
    if [ "$_p0" != "$a" ] || [ "$_p6" != "$b" ]; then
        sleep 0.7 2>/dev/null || sleep 1
        _cm0=$(pm_cat "$CFG/policy0/scaling_min_freq")
        _cm6=$(pm_cat "$CFG/policy6/scaling_min_freq")
        if pm_num "$_cm0" && [ "$_cm0" -gt "$a" ]; then pm_wr_opt "$CFG/policy0/scaling_min_freq" "$a"; fi
        if pm_num "$_cm6" && [ "$_cm6" -gt "$b" ]; then pm_wr_opt "$CFG/policy6/scaling_min_freq" "$b"; fi
        pm_write_cap "$CFG/policy0/scaling_max_freq" "$a" || return 1
        pm_write_cap "$CFG/policy6/scaling_max_freq" "$b" || return 1
        pm_get _p0 "$CFG/policy0/scaling_max_freq" && pm_get _p6 "$CFG/policy6/scaling_max_freq" || return 1
    fi
    if [ "$_p0" != "$a" ] || [ "$_p6" != "$b" ]; then
        pm_logw "apply_cpu: transient_clamp want=$a/$b got=$_p0/$_p6 min=$(pm_cat "$CFG/policy0/scaling_min_freq")/$(pm_cat "$CFG/policy6/scaling_min_freq")"
    fi

    # Lock scaling_min_freq on extreme/performance or restore original only when within ceiling.
    m0=$(pm_min0); m6=$(pm_min6)
    if pm_num "$m0" && [ -e "$CFG/policy0/scaling_min_freq" ]; then
        [ "$m0" -le "$a" ] || m0=$a
        [ "$m0" -le "$_p0" ] || m0=$_p0
        pm_wr_opt "$CFG/policy0/scaling_min_freq" "$m0"
    elif [ -s "$PM_SAVED/${CFG#/}/policy0/scaling_min_freq" ]; then
        _ov=$(pm_cat "$PM_SAVED/${CFG#/}/policy0/scaling_min_freq")
        # Keep the boot snapshot until exit so a transient boost cannot exceed the ceiling.
        if pm_range "$_ov" 1 "$_p0"; then
            pm_wr_opt "$CFG/policy0/scaling_min_freq" "$_ov"
        fi
    fi
    if pm_num "$m6" && [ -e "$CFG/policy6/scaling_min_freq" ]; then
        [ "$m6" -le "$b" ] || m6=$b
        [ "$m6" -le "$_p6" ] || m6=$_p6
        pm_wr_opt "$CFG/policy6/scaling_min_freq" "$m6"
    elif [ -s "$PM_SAVED/${CFG#/}/policy6/scaling_min_freq" ]; then
        _ov=$(pm_cat "$PM_SAVED/${CFG#/}/policy6/scaling_min_freq")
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
            pm_loge "cpu_bounds: policy=$_pol want=$_want min=$(pm_cat "$_cp/scaling_min_freq") max=$(pm_cat "$_cp/scaling_max_freq")"
            return 1
        fi
    done
    if [ "$(pm_preset_key)" = overdrive ] &&
       { [ "$(pm_cat "$CFG/policy0/scaling_min_freq")" != "$(pm_min0)" ] ||
         [ "$(pm_cat "$CFG/policy6/scaling_min_freq")" != "$(pm_min6)" ]; }; then
        pm_logw "cpu_floor: targets limited by system"
        PM_FAILS=$((PM_FAILS+1))
    fi
    pm_logn "apply_cpu: c0=$(pm_cat $CFG/policy0/scaling_max_freq) c6=$(pm_cat $CFG/policy6/scaling_max_freq) min=${m0:-auto}/${m6:-auto}"
}

pin_gpu() {
    [ -d "$GPU" ] || return 1
    _pk=$(pm_preset_key)
    lvl=$(pm_gpu_level)
    minp=$(pm_gpu_minp)
    [ "$minp" -ge "$lvl" ] || minp=$lvl
    # GPU level 0 is highest clock; keep max_pwrlevel <= min_pwrlevel during transitions.
    # Snapshot both ends before a driver clamps the other end of the range.
    pm_remember "$GPU/min_pwrlevel" && pm_remember "$GPU/max_pwrlevel" || return 1
    _tp=$(pm_cat "$GPU/thermal_pwrlevel")
    if pm_range "$_tp" 1 13 && [ "$lvl" -lt "$_tp" ]; then
        pm_logw "gpu_clamp: level=$lvl thermal=$_tp"
        # Wait for the driver to release its own cap, then re-read the profile.
        touch "$PM_SAVED/gpu_deferred" || return 1
        pm_logw "gpu_defer: waiting for system thermal release"
        return 0
    fi
    rm -f "$PM_SAVED/gpu_deferred"
    _cur_minp=$(pm_cat "$GPU/min_pwrlevel")
    if pm_num "$_cur_minp" && [ "$_cur_minp" -lt "$lvl" ]; then
        pm_wr "$GPU/min_pwrlevel" "$minp"
        pm_wr "$GPU/max_pwrlevel" "$lvl"
    else
        pm_wr "$GPU/max_pwrlevel" "$lvl"
        pm_wr "$GPU/min_pwrlevel" "$minp"
    fi
    [ "$(pm_cat "$GPU/max_pwrlevel")" = "$lvl" ] || PM_FAILS=$((PM_FAILS+1))
    [ "$(pm_cat "$GPU/min_pwrlevel")" = "$minp" ] || PM_FAILS=$((PM_FAILS+1))
    pm_logn "apply_gpu: cur_mhz=$(pm_cat $GPU/clock_mhz) tp=$(pm_cat $GPU/thermal_pwrlevel) max_lvl=$(pm_cat "$GPU/max_pwrlevel") min_lvl=$(pm_cat "$GPU/min_pwrlevel") max_hz=$(pm_cat $GPU/max_gpuclk)"
}

pin_bus() {
    ddr=$(pm_bus_ddr)
    llcc=$(pm_bus_llcc)
    _pk=$(pm_preset_key)
    # One pass over frequency floors. Never chmod or raise a thermal ceiling.
    for _domain in DDR LLCC; do
        _floor=$ddr
        [ "$_domain" = DDR ] || _floor=$llcc
        for _n in "$BUS/$_domain"/*bwmon*/min_freq "$BUS/$_domain"/*memlat*/min_freq "$BUS/$_domain"/boost_freq; do
            [ -e "$_n" ] || continue
            _requested=$_floor
            if pm_get _limit "${_n%/*}/max_freq" && pm_num "$_limit" &&
               [ "$_limit" -gt 0 ] && [ "$_limit" -lt "$_requested" ]; then
                _requested=$_limit
                pm_logw "bus_clamp: $_n floor=$_floor limit=$_limit"
            fi
            if ! pm_get _actual "$_n" || [ "$_actual" != "$_requested" ]; then
                pm_wr_opt "$_n" "$_requested"
            fi
        done
        _name=$(printf %s "$_domain" | tr A-Z a-z)
        _node="$BUS/$_domain/soc:qcom,memlat:$_name:prime/min_freq"
        if ! pm_get _actual "$_node" || [ "$_actual" != "$_floor" ]; then
            PM_FAILS=$((PM_FAILS+1))
            pm_logw "bus_floor: $_domain requested=$_floor actual=${_actual:-unknown}"
        fi
    done
    # L3 cache bus (extreme/overdrive = top freq, performance = second highest)
    if [ -d "$BUS/L3" ] && [ -s "$BUS/L3/available_frequencies" ]; then
        _l3_freqs=$(pm_cat "$BUS/L3/available_frequencies")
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
        _dq_freqs=$(pm_cat "$BUS/DDRQOS/available_frequencies")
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
    pm_logn "apply_bus: ddr=$(pm_cat $BUS/DDR/cur_freq)/$ddr llcc=$(pm_cat $BUS/LLCC/cur_freq)/$llcc l3=$(pm_cat $BUS/L3/cur_freq) ddrqos=$(pm_cat $BUS/DDRQOS/cur_freq)"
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
    pm_wr /proc/sys/vm/min_free_kbytes 20480
    pm_wr /proc/sys/vm/extfrag_threshold 500
    pm_wr /proc/sys/vm/compaction_proactiveness 8
    pm_wr /sys/kernel/mm/lru_gen/enabled Y
    pm_wr /sys/kernel/mm/lru_gen/min_ttl_ms 500
}

tune_sched() {
    if [ "$(pm_preset_key)" = overdrive ]; then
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
    elif [ "$(pm_preset_key)" = extreme ]; then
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

tune_walt() {
    IB=/proc/sys/walt/input_boost
    [ -d "$IB" ] || return 0
    _upm=$(pm_cat "$PM_UPMIG")
    if ! pm_num "$_upm"; then
        case "$(pm_preset_key)" in
            overdrive) _upm=40 ;;
            extreme)   _upm=45 ;;
            *)         _upm=55 ;;
        esac
    fi
    _dnm=$((_upm - 15)); [ "$_dnm" -ge 5 ] || _dnm=5
    if [ "$(pm_preset_key)" = overdrive ]; then
        pm_wr "$IB/input_boost_freq" "3532800 3532800 3532800 3532800 3532800 3532800 4320000 4320000"
        pm_wr "$IB/input_boost_ms" 1000
        pm_wr /proc/sys/walt/sched_ed_boost 100
        pm_wr /proc/sys/walt/sched_pipeline_busy_boost_pct 50
    elif [ "$(pm_preset_key)" = extreme ]; then
        pm_wr "$IB/input_boost_freq" "3072000 3072000 3072000 3072000 3072000 3072000 4320000 4320000"
        pm_wr "$IB/input_boost_ms" 600
        pm_wr /proc/sys/walt/sched_ed_boost 70
        pm_wr /proc/sys/walt/sched_pipeline_busy_boost_pct 40
    else
        pm_wr "$IB/input_boost_freq" "2841600 2841600 2841600 2841600 2841600 2841600 4320000 4320000"
        pm_wr "$IB/input_boost_ms" 400
        pm_wr /proc/sys/walt/sched_ed_boost 50
        pm_wr /proc/sys/walt/sched_pipeline_busy_boost_pct 30
    fi
    pm_wr /proc/sys/walt/sched_high_perf_cluster_freq_cap 2147483647
    # Leave sched_boost to WALT. On vote-based kernels the effective
    # level is not a value we can write back to undo our own request.
    pm_wr /proc/sys/walt/sched_ravg_window_nr_ticks 2
    if [ "$(pm_preset_key)" = overdrive ]; then
        pm_wr /proc/sys/walt/walt_rtg_cfs_boost_prio 99
        pm_wr_opt /proc/sys/walt/walt_low_latency_task_threshold 1
        pm_wr_opt /proc/sys/walt/sched_pipeline_util_thres 1
        pm_wr_opt /proc/sys/walt/sched_disable_mvp_thres 1
        pm_wr_opt /proc/sys/walt/cluster0/smart_freq/ipc_freq_levels "3532800 3532800 3532800 3532800 3532800"
        pm_wr_opt /proc/sys/walt/cluster1/smart_freq/ipc_freq_levels "4320000 4320000 4320000 4320000 4320000"
    elif [ "$(pm_preset_key)" = extreme ]; then
        pm_wr /proc/sys/walt/walt_rtg_cfs_boost_prio 110
        pm_wr_opt /proc/sys/walt/walt_low_latency_task_threshold 128
        pm_wr_opt /proc/sys/walt/sched_pipeline_util_thres 100
        pm_wr_opt /proc/sys/walt/cluster0/smart_freq/ipc_freq_levels "2918400 3072000 3321600 3532800 3532800"
        pm_wr_opt /proc/sys/walt/cluster1/smart_freq/ipc_freq_levels "3801600 4089600 4320000 4320000 4320000"
    else
        pm_wr /proc/sys/walt/walt_rtg_cfs_boost_prio 110
        pm_wr_opt /proc/sys/walt/cluster0/smart_freq/ipc_freq_levels "2400000 2745600 2918400 3072000 3321600"
        pm_wr_opt /proc/sys/walt/cluster1/smart_freq/ipc_freq_levels "3513600 3801600 3801600 3993600 3993600"
    fi
    pm_wr /proc/sys/walt/sched_asymcap_boost 1
    _up_cur=$(pm_cat /proc/sys/walt/sched_upmigrate)
    set -- $_up_cur
    if [ "$#" -lt 2 ]; then
        pm_wr_opt /proc/sys/walt/sched_upmigrate "$_upm"
        pm_wr_opt /proc/sys/walt/sched_downmigrate "$_dnm"
    else
        pm_wr_opt /proc/sys/walt/sched_upmigrate "$_upm $((_upm + 10))"
        pm_wr_opt /proc/sys/walt/sched_downmigrate "$_dnm $((_dnm + 10))"
    fi
    pm_wr_opt /proc/sys/walt/sched_group_upmigrate "$_upm"
    pm_wr_opt /proc/sys/walt/sched_group_downmigrate "$_dnm"
    pm_wr_opt /proc/sys/walt/sched_conservative_pl 0
    pm_wr_opt /proc/sys/walt/sched_busy_hyst_ns 10000000
    pm_wr_opt /proc/sys/walt/sched_busy_hysteresis_enable_cpus 255
    pm_wr_opt /proc/sys/walt/sched_force_lb_enable 0
    case "$(pm_preset_key)" in
        overdrive|extreme)
            pm_pin_opt /sys/module/lpm_levels/parameters/lpm_ipi_prediction 0
            pm_pin_opt /sys/module/lpm_levels/parameters/lpm_prediction 0
            pm_pin_opt /sys/module/lpm_levels/parameters/bias_hyst 2 ;;
    esac
    for _pw in "$CFG/policy0/walt" "$CFG/policy6/walt"; do
        [ -d "$_pw" ] || continue
        pm_wr_opt "$_pw/adaptive_high_freq" 0
        pm_wr_opt "$_pw/adaptive_low_freq" 0
        pm_wr_opt "$_pw/up_rate_limit_us" 0
        pm_wr_opt "$_pw/down_rate_limit_us" 20000
        pm_wr_opt "$_pw/hispeed_load" 50
        pm_wr_opt "$_pw/pl" 1
    done
}

pm_clear_cpuidle() {
    for _sf in "$PM_SAVED"/sys/devices/system/cpu/cpu*/cpuidle/state*/disable; do
        [ -f "$_sf" ] || continue
        _node=${_sf#"$PM_SAVED"}
        pm_get _ov "$_sf" && echo "$_ov" > "$_node" 2>/dev/null && rm -f "$_sf"
    done
}

tune_cpuidle() {
    if [ "$(pm_cat "$PM_CPUIDLE")" = "1" ]; then
        for _st in /sys/devices/system/cpu/cpu*/cpuidle/state[1-9]*/disable; do
            [ -e "$_st" ] && pm_wr_opt "$_st" 1
        done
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
    if [ "$(pm_cat "$PM_JOYOSE")" = "1" ]; then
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

# Only read old table assets to recognize and restore a previous installation.
pm_reconcile() {
    . "$PM_DIR/lib/thermal.sh"
    pm_clear_spoof && pm_thermal_revert
}
pm_check_live() {
    pm_thresholds
    PM_REJECT=""
    if ! pm_guard_up || ! pm_config_valid || [ -f "$PM_DIR/.config_pending" ]; then
        PM_REJECT=config
    elif [ "$(getprop init.svc.mi_thermald)" != running ] || ! pm_sample; then
        PM_REJECT=sensors
    elif ! pm_below_limits; then
        PM_REJECT=$(pm_heat_reason)
    fi
    if [ -n "$PM_REJECT" ]; then
        pm_loge "apply_abort: $1 cpu=$PM_CPU_PEAK gpu=$PM_GPU_PEAK ddr=$PM_DDR_PEAK aux=$PM_TSKIN"
        return 1
    fi
    return 0
}

pm_apply_all() {
    PM_REJECT=""
    PM_FAILS=0
    PM_SKIPS=0
    if ! pm_state_rebuild; then
        pm_loge "apply_abort: state_rebuild failed"
        return 1
    fi
    pm_thresholds
    pm_logn "apply_start: preset=$(pm_preset_key) zones=$(pm_cat "$PM_ZONES") nolimit=$NOLIMIT"
    ensure_thermald
    if [ "$(getprop init.svc.mi_thermald)" != running ]; then
        pm_loge "apply_abort: mi_thermald not running svc=$(getprop init.svc.mi_thermald)"
        return 1
    fi
    pm_reconcile || { pm_loge "apply_abort: legacy restore failed"; return 1; }
    pm_build_zone_cache
    pm_check_live precheck || return 1
    if pm_fast_profile; then touch "$PM_DIR/.module_tweaks" || return 1; fi
    if ! pin_cpu; then
        pm_loge "apply_abort: pin_cpu failed"
        return 1
    fi
    pin_bus
    pin_gpu || return 1
    pm_check_live clocks || return 1
    if pm_fast_profile; then
        tune_mem
        tune_sched
        tune_walt
        pm_check_live scheduler || return 1
        tune_cpuidle
        tune_io
        tune_joyose || PM_FAILS=$((PM_FAILS+1))
        pm_setting secure user_refresh_rate 144 || { PM_FAILS=$((PM_FAILS+1)); pm_loge "setting_fail: secure user_refresh_rate"; }
        pm_setting secure miui_refresh_rate 144 || { PM_FAILS=$((PM_FAILS+1)); pm_loge "setting_fail: secure miui_refresh_rate"; }
        pm_setting secure speed_mode_enable 1 >/dev/null 2>&1 || pm_logd "setting_skip: secure speed_mode_enable"
        pm_setting system peak_refresh_rate 144.0 >/dev/null 2>&1 || true
        pm_setting system min_refresh_rate 144.0 >/dev/null 2>&1 || true
    fi
    rm -f "$PM_DIR/.refresh_cache"
    pm_check_live final || return 1
    pm_logn "apply_done: failures=$PM_FAILS skipped=$PM_SKIPS nolimit=$NOLIMIT"
    pm_atomic "$PM_DIR/.failures" "$PM_FAILS"
}
