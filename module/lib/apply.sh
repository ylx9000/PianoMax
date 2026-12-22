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
    if [ "$(pm_zones_kernel)" = yes ]; then
        for _f in "$PM_SAVED"/sys/class/thermal/thermal_zone*/mode; do
            [ -f "$_f" ] || continue
            _node=${_f#"$PM_SAVED"}
            if ! { echo enabled > "$_node" && [ "$(pm_cat "$_node")" = enabled ] && rm -f "$_f"; }; then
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
        if ! { pm_wr "$node/mode" disabled && [ "$(pm_cat "$node/mode")" = disabled ]; }; then
            pm_loge "zones: failed to disable zone $z type=$_type"
            return 1
        fi
    done
    return 0
}

pin_boost_daemons() {
    for svc in perfd perfd.dyn qti-perfd perf-l2 vendor.perfservice miuibooster vendor_tcpdump; do
        [ "$(getprop "init.svc.$svc" 2>/dev/null)" = "running" ] || continue
        mkdir -p "$PM_SAVED/services" && touch "$PM_SAVED/services/$svc" || continue
        stop "$svc" >/dev/null 2>&1 || continue
        pm_logn "boost: daemon $svc stopped"
    done
}

pm_cpu_limits_wr() {
    [ -e "$TM/cpu_limits" ] || return 0
    _cl0=$1; _cl6=$2
    for _ci in 0 1 2 3 4 5; do
        echo "cpu$_ci $_cl0" > "$TM/cpu_limits" 2>/dev/null
    done
    for _ci in 6 7; do
        echo "cpu$_ci $_cl6" > "$TM/cpu_limits" 2>/dev/null
    done
}

pm_gpu_clear_latch() {
    [ -d "$GPU" ] || return 0
    _cdev=$(pm_cat "$PM_DIR/.gpu_cdev")
    _ct=""
    [ -n "$_cdev" ] && pm_get _ct "$_cdev/type"
    if [ -n "$_cdev" ] && [ "$_ct" = "gpu" ]; then
        echo 0 > "$_cdev/cur_state" 2>/dev/null
    else
        for _c in /sys/class/thermal/cooling_device*; do
            [ -d "$_c" ] || continue
            pm_get _t "$_c/type" || continue
            [ "$_t" = "gpu" ] || continue
            echo "$_c" > "$PM_DIR/.gpu_cdev" 2>/dev/null
            echo 0 > "$_c/cur_state" 2>/dev/null
            break
        done
    fi
    [ -e "$GPU/thermal_pwrlevel" ] && echo 0 > "$GPU/thermal_pwrlevel" 2>/dev/null
    return 0
}

pin_cpu() {
    a=$(pm_target0); b=$(pm_target6)
    pm_remember "$CFG/policy0/scaling_max_freq" && pm_remember "$CFG/policy6/scaling_max_freq" || return 1
    PM_GOV=performance
    if [ "$(pm_zones_kernel)" = yes ] || [ "$(pm_preset_key)" = performance ]; then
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
    if [ "$(pm_zones_kernel)" = no ]; then
        for _ci in 0 1 2 3 4 5 6 7; do
            pm_wr_opt "/sys/devices/system/cpu/cpu$_ci/online" 1
        done
        pm_wr_opt /sys/module/msm_performance/parameters/cpu_max_freq "0:4294967295 1:4294967295 2:4294967295 3:4294967295 4:4294967295 5:4294967295 6:4294967295 7:4294967295"
        pm_wr_opt /sys/module/msm_performance/parameters/cpu_min_freq "0:0 1:0 2:0 3:0 4:0 5:0 6:0 7:0"
        pm_cpu_limits_wr "$a" "$b"
        [ -e "$TM/sconfig" ] && pm_wr_opt "$TM/sconfig" -1
        [ -e "$TM/temp_state" ] && pm_wr_opt "$TM/temp_state" 0
        [ -e "$TM/market_download_limit" ] && pm_wr_opt "$TM/market_download_limit" 0
        if [ "$(pm_preset_key)" = overdrive ] || pm_nolimit_on; then
            [ -e "$TM/dynamic_tj" ] && pm_wr_opt "$TM/dynamic_tj" 1105105
            [ -e "$TM/cpu_nolimit_temp" ] && pm_wr_opt "$TM/cpu_nolimit_temp" 55000
        fi
    fi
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
        [ "$(pm_zones_kernel)" = no ] && pm_cpu_limits_wr "$a" "$b"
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
    pm_logn "apply_cpu: c0=$(pm_cat $CFG/policy0/scaling_max_freq) c6=$(pm_cat $CFG/policy6/scaling_max_freq) min=${m0:-auto}/${m6:-auto}"
}

# KGSL uses smaller numbers for faster levels. Unknown caps are not permission in kernel mode.
pm_gpu_allowed() {
    pm_get _gpu_tp "$GPU/thermal_pwrlevel" && pm_range "$_gpu_tp" 0 13 &&
        pm_range "$1" "$_gpu_tp" 13
}

pm_gpu_pair() {
    pm_range "$1" 0 12 && pm_range "$2" "$1" 13 || return 1
    if [ "$(pm_zones_kernel)" = yes ]; then
        pm_gpu_allowed "$1" || return 2
    fi
    pm_remember "$GPU/min_pwrlevel" && pm_remember "$GPU/max_pwrlevel" || return 1
    pm_get _cur_minp "$GPU/min_pwrlevel" && pm_range "$_cur_minp" 0 13 || return 1
    if [ "$(pm_zones_kernel)" = yes ]; then
        pm_gpu_allowed "$1" || return 2
    fi
    if [ "$_cur_minp" -lt "$1" ]; then
        pm_wr "$GPU/min_pwrlevel" "$2" || return 1
        [ "$(pm_zones_kernel)" != yes ] || pm_gpu_allowed "$1" || return 2
        pm_wr "$GPU/max_pwrlevel" "$1" || return 1
    else
        pm_wr "$GPU/max_pwrlevel" "$1" || return 1
        [ "$(pm_zones_kernel)" != yes ] || pm_gpu_allowed "$1" || return 2
        pm_wr "$GPU/min_pwrlevel" "$2" || return 1
    fi
    [ "$(pm_zones_kernel)" != yes ] || pm_gpu_allowed "$1" || return 2
    pm_get _gpu_max "$GPU/max_pwrlevel" && pm_get _gpu_min "$GPU/min_pwrlevel" &&
        [ "$_gpu_max" = "$1" ] && [ "$_gpu_min" = "$2" ] || return 1
    rm -f "$PM_SAVED/gpu_deferred"
}

pin_gpu() {
    [ -d "$GPU" ] || return 0
    _pk=$(pm_preset_key)
    lvl=$(pm_gpu_level)
    minp=$(pm_gpu_minp)
    [ "$minp" -ge "$lvl" ] || minp=$lvl
    if [ "$(pm_zones_kernel)" = no ]; then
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
    if [ "$(pm_zones_kernel)" = no ]; then
        pm_wr "$GPU/idle_timer" 10000000
        pm_wr "$GPU/ifpc" 0
        pm_wr "$GPU/wake_nice" -20
        pm_wr "$GPU/wake_timeout" 300
        if [ "$_pk" = overdrive ] || [ "$_pk" = extreme ] || pm_nolimit_on; then
            pm_wr_opt "$GPU/devfreq/mod_percent" 100
        fi
        if [ "$_pk" = overdrive ] || pm_nolimit_on; then
            pm_wr_opt "$GPU/default_pwrlevel" 0
            pm_pin_opt "$GPU/throttling" 0
            pm_pin_opt "$GPU/bus_split" 0
            if [ -e "$GPU/devfreq/min_freq" ] && [ -e "$GPU/max_gpuclk" ]; then
                _gtop=$(pm_cat "$GPU/max_gpuclk")
                pm_num "$_gtop" && pm_wr_opt "$GPU/devfreq/min_freq" "$_gtop"
            fi
        fi
    fi
    pm_logn "apply_gpu: cur_mhz=$(pm_cat $GPU/clock_mhz) tp=$(pm_cat $GPU/thermal_pwrlevel) max_lvl=$lvl min_lvl=$minp max_hz=$(pm_cat $GPU/max_gpuclk)"
}

pin_bus() {
    ddr=$(pm_bus_ddr)
    llcc=$(pm_bus_llcc)
    _pk=$(pm_preset_key)
    for v in prime prime-latfloor gold gold-compute; do
        pm_wr "$BUS/DDR/soc:qcom,memlat:ddr:$v/min_freq" "$ddr"
        d="$BUS/LLCC/soc:qcom,memlat:llcc:$v/min_freq"
        [ -e "$d" ] && pm_wr "$d" "$llcc"
    done
    for b in 240b3400.qcom,bwmon-llcc-gold 240b7400.qcom,bwmon-llcc-prime; do
        _bmax=$(pm_cat "$BUS/LLCC/$b/max_freq")
        if pm_num "$_bmax" && [ "$_bmax" -gt 0 ] && [ "$_bmax" -lt "$llcc" ]; then
            pm_wr_opt "$BUS/LLCC/$b/max_freq" "$llcc"
            _bmax=$(pm_cat "$BUS/LLCC/$b/max_freq")
        fi
        if pm_num "$_bmax" && [ "$_bmax" -gt 0 ] && [ "$_bmax" -lt "$llcc" ]; then
            pm_wr_opt "$BUS/LLCC/$b/min_freq" "$_bmax"
        else
            pm_wr_opt "$BUS/LLCC/$b/min_freq" "$llcc"
        fi
    done
    # Extended DDR/LLCC bwmon and memlat voters
    for _n in "$BUS"/DDR/*bwmon*/min_freq "$BUS"/DDR/*memlat*/min_freq; do
        [ -e "$_n" ] || continue
        _m="${_n%min_freq}max_freq"
        _cm=$(pm_cat "$_m")
        if pm_num "$_cm" && [ "$_cm" -gt 0 ] && [ "$_cm" -lt "$ddr" ]; then
            pm_wr_opt "$_m" "$ddr"
            _cm=$(pm_cat "$_m")
        fi
        if pm_num "$_cm" && [ "$_cm" -gt 0 ] && [ "$_cm" -lt "$ddr" ]; then
            pm_wr_opt "$_n" "$_cm"
        else
            pm_wr_opt "$_n" "$ddr"
        fi
    done
    for _n in "$BUS"/LLCC/*bwmon*/min_freq "$BUS"/LLCC/*memlat*/min_freq; do
        [ -e "$_n" ] || continue
        _m="${_n%min_freq}max_freq"
        _cm=$(pm_cat "$_m")
        if pm_num "$_cm" && [ "$_cm" -gt 0 ] && [ "$_cm" -lt "$llcc" ]; then
            pm_wr_opt "$_m" "$llcc"
            _cm=$(pm_cat "$_m")
        fi
        if pm_num "$_cm" && [ "$_cm" -gt 0 ] && [ "$_cm" -lt "$llcc" ]; then
            pm_wr_opt "$_n" "$_cm"
        else
            pm_wr_opt "$_n" "$llcc"
        fi
    done
    pm_wr_opt "$BUS/DDR/boost_freq" "$ddr"
    pm_wr_opt "$BUS/LLCC/boost_freq" "$llcc"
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
    # Dynamic hw_max_freq lock across all bus_dcvs domains (extreme/overdrive/nolimit only)
    if [ "$(pm_zones_kernel)" = no ] && [ -d "$BUS" ] &&
       { [ "$_pk" = overdrive ] || [ "$_pk" = extreme ] || pm_nolimit_on; }; then
        for _bd in "$BUS"/*; do
            [ -f "$_bd/hw_max_freq" ] || continue
            _hw_top=$(pm_cat "$_bd/hw_max_freq")
            pm_num "$_hw_top" || continue
            for _sub in "$_bd"/*; do
                [ -f "$_sub/max_freq" ] && pm_pin_opt "$_sub/max_freq" "$_hw_top"
            done
        done
    fi
    # Devfreq bandwidth and latency floor tuning when present
    if [ "$_pk" = overdrive ] || pm_nolimit_on; then
        for _df in /sys/class/devfreq/*cpubw* /sys/class/devfreq/*gpubw* /sys/class/devfreq/*llccbw* /sys/class/devfreq/*ddr* /sys/class/devfreq/*llcc* /sys/class/devfreq/*l3* /sys/class/devfreq/*lat /sys/class/devfreq/*latfloor /sys/class/devfreq/*qoslat /sys/class/devfreq/*snoc_cnoc_keepalive; do
            [ -d "$_df" ] || continue
            [ -e "$_df/max_freq" ] && pm_pin_opt "$_df/max_freq" 9999000000
            _dmax=$(pm_cat "$_df/max_freq")
            pm_num "$_dmax" && pm_wr_opt "$_df/min_freq" "$_dmax"
        done
    fi
    pm_logn "apply_bus: ddr=$(pm_cat $BUS/DDR/cur_freq)/$ddr llcc=$(pm_cat $BUS/LLCC/cur_freq)/$llcc l3=$(pm_cat $BUS/L3/cur_freq) ddrqos=$(pm_cat $BUS/DDRQOS/cur_freq)"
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
    pm_build_zone_cache
    case "$TIER" in
        max|normal)
            if [ "$(pm_zones_kernel)" != no ]; then
                pm_loge "spoof: rejected tier=$TIER under kernel thermal policy"
                return 1
            fi
            [ "$TIER" = normal ] && _keep=$PM_SPOOF_CORE || _keep=$PM_SPOOFABLE
            if [ "$_keep" = " " ] || ! pm_sample; then
                pm_loge "spoof: cannot enable tier=$TIER sensors invalid or zone set empty"
                return 1
            fi ;;
        *) _keep="" ;;
    esac
    pm_clear_spoof || { pm_loge "spoof: failed to clear previous spoof state"; return 1; }
    for _sz in $_keep; do
        _zone=/sys/class/thermal/thermal_zone$_sz
        if ! { pm_get _type "$_zone/type" && pm_zone_spoofable "$_sz" "$_type"; }; then
            pm_loge "spoof: refused zone=$_sz"
            return 1
        fi
        if ! { mkdir -p "$PM_SAVED/emulated" && echo "$_type" > "$PM_SAVED/emulated/$_sz" &&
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
    pm_wr /proc/sys/vm/min_free_kbytes 20480
    pm_wr /proc/sys/vm/extfrag_threshold 500
    pm_wr /proc/sys/vm/compaction_proactiveness 8
    pm_wr /sys/kernel/mm/lru_gen/enabled Y
    pm_wr /sys/kernel/mm/lru_gen/min_ttl_ms 500
}

tune_sched() {
    if [ "$(pm_preset_key)" = overdrive ] || pm_nolimit_on; then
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

tune_walt() {
    IB=/proc/sys/walt/input_boost
    [ -d /proc/sys/walt ] || return 0
    _upm=$(pm_cat "$PM_UPMIG")
    if ! pm_num "$_upm"; then
        case "$(pm_preset_key)" in
            overdrive) _upm=40 ;;
            extreme)   _upm=45 ;;
            *)         _upm=55 ;;
        esac
    fi
    _dnm=$((_upm - 15)); [ "$_dnm" -ge 5 ] || _dnm=5
    if [ "$(pm_preset_key)" = overdrive ] || pm_nolimit_on; then
        pm_wr_opt "$IB/input_boost_freq" "3532800 3532800 3532800 3532800 3532800 3532800 4320000 4320000"
        pm_wr_opt "$IB/input_boost_ms" 1000
        pm_wr_opt /proc/sys/walt/sched_ed_boost 100
        pm_wr_opt /proc/sys/walt/sched_pipeline_busy_boost_pct 50
    elif [ "$(pm_preset_key)" = extreme ]; then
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
    if [ "$(pm_preset_key)" = overdrive ] || pm_nolimit_on; then
        pm_wr_opt /proc/sys/walt/walt_rtg_cfs_boost_prio 99
        pm_wr_opt /proc/sys/walt/walt_low_latency_task_threshold 1
        pm_wr_opt /proc/sys/walt/sched_pipeline_util_thres 1
        pm_wr_opt /proc/sys/walt/sched_disable_mvp_thres 1
        pm_wr_opt /proc/sys/walt/cluster0/smart_freq/ipc_freq_levels "3532800 3532800 3532800 3532800 3532800"
        pm_wr_opt /proc/sys/walt/cluster1/smart_freq/ipc_freq_levels "4320000 4320000 4320000 4320000 4320000"
    elif [ "$(pm_preset_key)" = extreme ]; then
        pm_wr_opt /proc/sys/walt/walt_rtg_cfs_boost_prio 110
        pm_wr_opt /proc/sys/walt/walt_low_latency_task_threshold 128
        pm_wr_opt /proc/sys/walt/sched_pipeline_util_thres 100
        pm_wr_opt /proc/sys/walt/cluster0/smart_freq/ipc_freq_levels "2918400 3072000 3321600 3532800 3532800"
        pm_wr_opt /proc/sys/walt/cluster1/smart_freq/ipc_freq_levels "3801600 4089600 4320000 4320000 4320000"
    else
        pm_wr_opt /proc/sys/walt/walt_rtg_cfs_boost_prio 110
        pm_wr_opt /proc/sys/walt/cluster0/smart_freq/ipc_freq_levels "2400000 2745600 2918400 3072000 3321600"
        pm_wr_opt /proc/sys/walt/cluster1/smart_freq/ipc_freq_levels "3513600 3801600 3801600 3993600 3993600"
    fi
    pm_wr_opt /proc/sys/walt/sched_asymcap_boost 1
    _up_cur=$(pm_cat /proc/sys/walt/sched_upmigrate)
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
    case "$(pm_preset_key)" in
        overdrive|extreme)
            pm_pin_opt /sys/module/lpm_levels/parameters/lpm_ipi_prediction 0
            pm_pin_opt /sys/module/lpm_levels/parameters/lpm_prediction 0
            pm_pin_opt /sys/module/lpm_levels/parameters/bias_hyst 2 ;;
    esac
    pm_tune_walt_policies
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

pm_core_ctl_unlock() {
    for _cc_pair in "cpu0:6" "cpu6:2"; do
        _cc_c=${_cc_pair%%:*}
        _cc_n=${_cc_pair#*:}
        _cc_d="/sys/devices/system/cpu/$_cc_c/core_ctl"
        if [ -e "$_cc_d/max_cpus" ] && [ -e "$_cc_d/min_cpus" ]; then
            pm_wr_opt "$_cc_d/enable" 1
            pm_wr_opt "$_cc_d/max_cpus" "$_cc_n"
            pm_wr_opt "$_cc_d/min_cpus" "$_cc_n"
        fi
    done
}

pm_quiet_vendor_sched() {
    for _mp in cluaff_control mi_fboost_enable mi_freq_enable mi_link_enable mi_switch_enable mi_viptask mpc_fboost_enable vip_link_enable; do
        pm_pin_opt "/sys/module/metis/parameters/$_mp" 0
    done
    pm_pin_opt /sys/module/migt/parameters/glk_disable 1
    pm_pin_opt /sys/module/migt/parameters/mi_freq_enable 0
    pm_pin_opt /sys/module/migt/parameters/glk_freq_limit_start 0
    pm_pin_opt /sys/module/migt/parameters/glk_freq_limit_walt 0
    pm_pin_opt /sys/module/migt/parameters/glk_maxfreq "0 0 0"
    pm_pin_opt /sys/module/migt/parameters/migt_ceiling_freq "0:0 1:0 2:0 3:0 4:0 5:0 6:0 7:0"
    pm_pin_opt /sys/module/migt/parameters/migt_freq "0:0 1:0 2:0 3:0 4:0 5:0 6:0 7:0"
    pm_pin_opt /sys/module/migt/parameters/glk_fbreak_enable 0
    pm_pin_opt /sys/module/migt/parameters/thermal_break_enable 0
    pm_pin_opt /sys/module/migt/parameters/is_break_enable 0
    pm_pin_opt /sys/module/migt/parameters/force_cluster_sched_enable 0
    pm_pin_opt /sys/module/migt/parameters/force_stask_to_big 0
    pm_pin_opt /sys/module/migt/parameters/render_prefer_cluster -1
    pm_pin_opt /sys/module/migt/parameters/vip_prefer_cluster -1
    pm_pin_opt /sys/module/migt/parameters/force_reset_runtime 0
    pm_pin_opt /sys/module/mi_game/parameters/mi_freq_enable 0
    pm_wr_opt /sys/module/perfmgr/parameters/load_scaling_y 1
    pm_pin_opt /proc/sys/glk/glk_disable 1
    pm_pin_opt /proc/sys/glk/freq_break_enable 0
    pm_pin_opt /proc/sys/glk/game_maxfreq_limit "0 0 0"
    pm_pin_opt /proc/sys/migt/enable_pkg_monitor 0
    pm_pin_opt /proc/sys/migt/boost_pid 0
}

pm_reconcile() {
    . "$PM_DIR/lib/thermal.sh"
    if [ "$(pm_zones_kernel)" = yes ]; then
        pm_thermal_revert || return 1
        case "$(pm_cat "$PM_DIR/.spoof")" in normal|max|on) rm -f "$PM_DIR/.spoof" ;; esac
    else
        pm_thermal_swap "$(pm_preset_key)" || return 1
    fi
    disable_compute_zones && apply_temp_spoof
}

pm_apply_all() {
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
    pm_build_zone_cache
    pm_thresholds
    if [ "$NOLIMIT" != "1" ]; then
        if ! { pm_sample && [ "$PM_TMAX" -lt "$PM_TRIPC" ] && [ "$PM_TSKIN" -lt "$PM_TRIPS" ]; }; then
            pm_loge "apply_abort: precheck temp/sensors tc=$PM_TMAX/$PM_TRIPC ts=$PM_TSKIN/$PM_TRIPS cpu=$PM_CPU_OK gpu=$PM_GPU_OK"
            return 1
        fi
    fi
    if ! pm_rom_supported; then
        pm_atomic "$PM_ZONES" kernel || return 1
    fi
    if ! pm_reconcile; then
        pm_loge "apply_abort: reconcile failed zones=$(pm_cat "$PM_ZONES")"
        return 1
    fi
    pm_thresholds
    if [ "$NOLIMIT" != "1" ]; then
        if ! { pm_sample && [ "$PM_TMAX" -lt "$PM_TRIPC" ] && [ "$PM_TSKIN" -lt "$PM_TRIPS" ]; }; then
            pm_loge "apply_abort: postcheck temp/sensors tc=$PM_TMAX/$PM_TRIPC ts=$PM_TSKIN/$PM_TRIPS cpu=$PM_CPU_OK gpu=$PM_GPU_OK"
            return 1
        fi
    fi
    if ! pin_cpu; then
        pm_loge "apply_abort: pin_cpu failed"
        return 1
    fi
    pin_bus
    if [ "$(pm_zones_kernel)" = no ]; then touch "$PM_DIR/.module_tweaks" || return 1; fi
    pin_gpu
    if [ "$(pm_zones_kernel)" = no ]; then
        pm_wr /sys/module/perfmgr/parameters/perfmgr_enable 0
        pm_core_ctl_unlock
        pm_wr /sys/devices/system/cpu/cpu0/core_ctl/enable 0
        pm_wr /sys/devices/system/cpu/cpu6/core_ctl/enable 0
        pm_quiet_vendor_sched
        pin_boost_daemons
        tune_mem
        tune_sched
        tune_walt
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
    pm_logn "apply_done: failures=$PM_FAILS skipped=$PM_SKIPS nolimit=$NOLIMIT"
    pm_atomic "$PM_DIR/.failures" "$PM_FAILS"
}
