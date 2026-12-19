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
            echo enabled > "$_node" && [ "$(pm_cat "$_node")" = enabled ] && rm -f "$_f" || return 1
        done
        return 0
    fi
    [ "$PM_COMPUTE_ZONES" != " " ] || return 1
    for z in $PM_COMPUTE_ZONES; do
        node="/sys/class/thermal/thermal_zone$z"
        pm_get _type "$node/type" && pm_zone_spoofable "$z" "$_type" || return 1
        pm_get _m "$node/mode" && [ "$_m" = enabled ] || continue
        pm_wr "$node/mode" disabled && [ "$(pm_cat "$node/mode")" = disabled ] || return 1
    done
    return 0
}

pin_boost_daemons() {
    for svc in perfd perfd.dyn qti-perfd perf-l2; do
        [ "$(getprop "init.svc.$svc" 2>/dev/null)" = "running" ] || continue
        mkdir -p "$PM_SAVED/services" && touch "$PM_SAVED/services/$svc" || continue
        stop "$svc" >/dev/null 2>&1 || continue
        pm_logn "boost: daemon $svc stopped"
    done
}

pin_cpu() {
    a=$(pm_target0); b=$(pm_target6)
    pm_remember "$CFG/policy0/scaling_max_freq" && pm_remember "$CFG/policy6/scaling_max_freq" || return 1
    PM_GOV=performance
    if [ "$(pm_zones_kernel)" = yes ]; then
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
    pm_write_cap "$CFG/policy0/scaling_max_freq" "$a" || return 1
    pm_write_cap "$CFG/policy6/scaling_max_freq" "$b" || return 1
    pm_get _p0 "$CFG/policy0/scaling_max_freq" && pm_get _p6 "$CFG/policy6/scaling_max_freq" &&
        pm_range "$_p0" 1 "$a" && pm_range "$_p6" 1 "$b" || return 1
    if [ "$_p0" != "$a" ] || [ "$_p6" != "$b" ]; then PM_FAILS=$((PM_FAILS+1)); fi
    pm_logn "apply_cpu: c0=$(pm_cat $CFG/policy0/scaling_max_freq) c6=$(pm_cat $CFG/policy6/scaling_max_freq)"
}

pin_gpu() {
    [ -d "$GPU" ] || return 0

    # The kernel owns thermal throttling. Only request the preset ceiling.
    lvl=$(pm_gpu_level)
    pm_wr "$GPU/min_pwrlevel" 12
    pm_wr "$GPU/max_pwrlevel" "$lvl"
    [ "$(pm_cat "$GPU/max_pwrlevel")" = "$lvl" ] || PM_FAILS=$((PM_FAILS+1))
    [ "$(pm_zones_kernel)" = no ] || return 0
    pm_wr "$GPU/idle_timer" 10000000
    pm_wr "$GPU/ifpc" 0
    pm_wr "$GPU/wake_nice" -20
    pm_wr "$GPU/wake_timeout" 300
    pm_logn "apply_gpu: cur_mhz=$(pm_cat $GPU/clock_mhz) tp=$(pm_cat $GPU/thermal_pwrlevel) max_hz=$(pm_cat $GPU/max_gpuclk)"
}

pin_bus() {
    ddr=$(pm_bus_ddr)
    llcc=$(pm_bus_llcc)
    for v in prime prime-latfloor gold gold-compute; do
        pm_wr "$BUS/DDR/soc:qcom,memlat:ddr:$v/min_freq" "$ddr"
        d="$BUS/LLCC/soc:qcom,memlat:llcc:$v/min_freq"
        [ -e "$d" ] && pm_wr "$d" "$llcc"
    done
    for b in 240b3400.qcom,bwmon-llcc-gold 240b7400.qcom,bwmon-llcc-prime; do
        pm_wr "$BUS/LLCC/$b/max_freq" "$llcc"
        pm_wr "$BUS/LLCC/$b/min_freq" "$llcc"
    done
    pm_logn "apply_bus: ddr_cur=$(pm_cat $BUS/DDR/cur_freq) ddr_target=$ddr llcc_cur=$(pm_cat $BUS/LLCC/cur_freq) llcc_target=$llcc"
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
            [ "$(pm_zones_kernel)" = no ] || return 1
            [ "$TIER" = normal ] && _keep=$PM_SPOOF_CORE || _keep=$PM_SPOOFABLE
            [ "$_keep" != " " ] && pm_sample || return 1 ;;
        *) _keep="" ;;
    esac
    pm_clear_spoof || return 1
    for _sz in $_keep; do
        _zone=/sys/class/thermal/thermal_zone$_sz
        pm_get _type "$_zone/type" && pm_zone_spoofable "$_sz" "$_type" || return 1
        mkdir -p "$PM_SAVED/emulated" && echo "$_type" > "$PM_SAVED/emulated/$_sz" &&
            echo 25000 > "$_zone/emul_temp" || return 1
    done
    if [ "$TIER" != off ]; then
        mkdir -p "$PM_SAVED" && touch "$PM_SAVED/override" &&
            timeout 3 cmd thermalservice override-status 0 >/dev/null 2>&1 || return 1
    fi
    pm_logn "spoof: tier=$TIER"
}

pm_clear_spoof() {
    _fail=0
    for _f in "$PM_SAVED"/emulated/*; do
        [ -f "$_f" ] || continue
        _zone=/sys/class/thermal/thermal_zone${_f##*/}
        pm_get _old "$_f" && pm_get _new "$_zone/type" && [ "$_old" = "$_new" ] &&
            echo 0 > "$_zone/emul_temp" && rm -f "$_f" || _fail=1
    done
    if [ -f "$PM_SAVED/override" ]; then
        timeout 3 cmd thermalservice reset >/dev/null 2>&1 && rm -f "$PM_SAVED/override" || _fail=1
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

    pm_wr /sys/kernel/debug/sched/base_slice_ns 1500000
    pm_wr /sys/kernel/debug/sched/migration_cost_ns 250000
    pm_wr /dev/cpuctl/top-app/cpu.uclamp.latency_sensitive 1
    pm_wr /dev/cpuctl/top-app/cpu.uclamp.min 40
    pm_wr /dev/cpuctl/background/cpu.uclamp.max 16
    pm_wr /proc/sys/kernel/sched_util_clamp_min_rt_default 512
}

tune_walt() {
    IB=/proc/sys/walt/input_boost
    [ -d "$IB" ] || return 0
    pm_wr "$IB/input_boost_freq" "2400000 2400000 2400000 2400000 2400000 2400000 4320000 4320000"
    pm_wr "$IB/input_boost_ms" 200
    pm_wr /proc/sys/walt/sched_high_perf_cluster_freq_cap 2147483647
    pm_wr /proc/sys/walt/sched_boost 1
    pm_wr /proc/sys/walt/sched_ravg_window_nr_ticks 2
    pm_wr /proc/sys/walt/walt_rtg_cfs_boost_prio 110
    pm_wr /proc/sys/walt/sched_ed_boost 20
    pm_wr /proc/sys/walt/sched_asymcap_boost 1
    pm_wr /proc/sys/walt/sched_pipeline_busy_boost_pct 15
}

tune_io() {
    pm_wr /sys/class/block/sda/queue/read_ahead_kb 1024
    pm_wr /sys/class/block/sda/queue/max_sectors_kb 1024
    pm_wr /sys/block/sda/queue/add_random 0
    for d in /sys/fs/f2fs/dm-*; do
        [ -d "$d" ] || continue
        pm_wr "$d/cp_interval" 120
        pm_wr "$d/ram_thresh" 2
    done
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
    pm_state_rebuild || return 1
    ensure_thermald
    [ "$(getprop init.svc.mi_thermald)" = running ] || return 1
    pm_build_zone_cache
    pm_thresholds
    pm_sample && [ "$PM_TMAX" -lt "$PM_TRIPC" ] && [ "$PM_TSKIN" -lt "$PM_TRIPS" ] || return 1
    if ! pm_rom_supported; then
        pm_atomic "$PM_ZONES" kernel || return 1
    fi
    pm_reconcile || return 1
    pm_sample && [ "$PM_TMAX" -lt "$PM_TRIPC" ] && [ "$PM_TSKIN" -lt "$PM_TRIPS" ] || return 1
    pin_cpu || return 1
    pin_bus
    if [ "$(pm_zones_kernel)" = no ]; then touch "$PM_DIR/.module_tweaks" || return 1; fi
    pin_gpu
    if [ "$(pm_zones_kernel)" = no ]; then
        pm_wr /sys/module/perfmgr/parameters/perfmgr_enable 0
        pm_wr /sys/devices/system/cpu/cpu0/core_ctl/enable 0
        pm_wr /sys/devices/system/cpu/cpu6/core_ctl/enable 0
        pin_boost_daemons
        tune_mem
        tune_sched
        tune_walt
        tune_io
        pm_setting secure user_refresh_rate 144 && pm_setting secure miui_refresh_rate 144 &&
            pm_setting secure speed_mode_enable 1 || PM_FAILS=$((PM_FAILS+1))
    fi
    rm -f "$PM_DIR/.refresh_cache"
    pm_logn "apply_done: failures=$PM_FAILS"
    pm_atomic "$PM_DIR/.failures" "$PM_FAILS"
}
