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

# Retained as a stage hook in pm_apply_all; apply_temp_spoof handles cleanup.
clear_emul() { :; }

disable_compute_zones() {
    if [ "$(pm_zones_kernel)" = "yes" ]; then
        n=0
        for z in /sys/class/thermal/thermal_zone*; do
            m=""
            IFS= read -r m < "$z/mode" 2>/dev/null
            [ "$m" = "disabled" ] || continue
            echo enabled > "$z/mode" 2>/dev/null && n=$((n + 1))
        done
        e=0
        for z in /sys/class/thermal/thermal_zone*; do
            v=""
            IFS= read -r v < "$z/temp" 2>/dev/null
            [ "$v" = "25000" ] || continue
            echo 0 > "$z/emul_temp" 2>/dev/null && e=$((e + 1))
        done
        pm_logn "zones: re-enabled n=$n emul_cleared=$e (kernel in charge)"
        return 0
    fi
    n=0; kept=0
    pm_zone_cache_ok || pm_build_zone_cache
    for z in $PM_COMPUTE_ZONES; do
        node="/sys/class/thermal/thermal_zone$z/mode"
        [ -e "$node" ] || continue
        m=""
        IFS= read -r m < "$node" 2>/dev/null
        [ "$m" = "disabled" ] && { n=$((n + 1)); kept=$((kept + 1)); continue; }
        echo disabled > "$node" 2>/dev/null && n=$((n + 1))
    done
    # Ensure hardware protection zones remain enabled.
    for z in /sys/class/thermal/thermal_zone*; do
        t=""
        IFS= read -r t < "$z/type" 2>/dev/null
        case "$t" in
            *bcl*|*batt*|*battery*|*charger*|*usb*|*ibat*|*vbat*|*wireless*|pm8550*|pmih010x*)
                m=""
                zn=${z##*/zone}
                IFS= read -r m < "$z/mode" 2>/dev/null
                if [ "$m" = "disabled" ]; then
                    echo enabled > "$z/mode" 2>/dev/null && \
                        pm_logw "zone_protect: $zn ($t) was disabled, re-enabled"
                fi
                ;;
        esac
    done
    pm_logn "zones: off=$n kept=$kept"
}

pin_boost_daemons() {
    for svc in perfd perfd.dyn qti-perfd perf-l2; do
        [ "$(getprop "init.svc.$svc" 2>/dev/null)" = "running" ] || continue
        stop "$svc" >/dev/null 2>&1 || continue
        pm_logn "boost: daemon $svc stopped"
    done
}

pin_cpu() {
    a=$(pm_target0); b=$(pm_target6)
    for i in 0 1 2 3 4 5; do echo "cpu$i $a" > "$TM/cpu_limits" 2>/dev/null; done
    for i in 6 7; do echo "cpu$i $b" > "$TM/cpu_limits" 2>/dev/null; done
    pm_wr /sys/module/perfmgr/parameters/perfmgr_enable 0
    echo 0 > /sys/devices/system/cpu/cpu0/core_ctl/enable 2>/dev/null
    echo 0 > /sys/devices/system/cpu/cpu6/core_ctl/enable 2>/dev/null
    PM_GOV=performance
    [ -f "$PM_DIR/.gov" ] && { g=$(pm_cat "$PM_DIR/.gov"); case "$g" in
        performance|walt|schedutil|powersave) PM_GOV="$g" ;;
    esac; }
    pm_wr "$CFG/policy0/scaling_governor" "$PM_GOV"
    pm_wr "$CFG/policy6/scaling_governor" "$PM_GOV"
    pm_wr "$CFG/policy0/scaling_max_freq" "$a"
    pm_wr "$CFG/policy6/scaling_max_freq" "$b"
    pm_logn "apply_cpu: c0=$(pm_cat $CFG/policy0/scaling_max_freq) c6=$(pm_cat $CFG/policy6/scaling_max_freq)"
}

pin_gpu() {
    [ -d "$GPU" ] || return 0

    # Release thermal cooling device latch first; otherwise pwrlevel writes are clamped.
    CDEV=$(cat "$PM_DIR/.gpu_cdev" 2>/dev/null)
    if [ -n "$CDEV" ] && [ "$(pm_cat "$CDEV/type")" = "gpu" ]; then
        cur=$(pm_cat "$CDEV/cur_state")
        if [ -n "$cur" ] && [ "$cur" != "0" ]; then
            echo 0 > "$CDEV/cur_state" 2>/dev/null
        fi
    else
        for c in /sys/class/thermal/cooling_device*; do
            [ "$(pm_cat "$c/type")" = "gpu" ] || continue
            echo "$c" > "$PM_DIR/.gpu_cdev" 2>/dev/null
            cur=$(pm_cat "$c/cur_state")
            if [ -n "$cur" ] && [ "$cur" != "0" ]; then
                echo 0 > "$c/cur_state" 2>/dev/null
            fi
            break
        done
    fi

    pm_wr "$GPU/devfreq/max_freq" 1100000000
    lvl=$(pm_gpu_level)

    tp=$(pm_cat "$GPU/thermal_pwrlevel")
    if [ "$tp" != "0" ]; then
        echo 0 > "$GPU/thermal_pwrlevel" 2>/dev/null
        sleep 1
        tp=$(pm_cat "$GPU/thermal_pwrlevel")
    fi
    if [ "$tp" = "0" ]; then
        # Set min_pwrlevel before max_pwrlevel so kgsl does not clamp max_pwrlevel.
        pm_wr "$GPU/min_pwrlevel" 12
        pm_wr "$GPU/max_pwrlevel" "$lvl"
    else
        pm_wr "$GPU/max_pwrlevel" "$tp"
    fi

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
    n=0; c=0
    # Degrade kernel emulation to framework lock on kernel-governed presets (powersave).
    if [ "$TIER" != "off" ] && [ "$TIER" != "lock" ] && [ "$(pm_zones_kernel)" = "yes" ]; then
        cmd thermalservice override-status 0 >/dev/null 2>&1
        pm_logn "spoof: tier=$TIER kernel-governed preset, degraded to framework lock only"
        TIER=lock
    fi
    if [ "$TIER" = "lock" ] || [ "$TIER" = "off" ]; then
        _keep=""
    elif [ "$TIER" = "normal" ]; then
        _keep=$(cat "$PM_DIR/.tz_spoofable_core" 2>/dev/null)
    else
        _keep=$(cat "$PM_DIR/.tz_spoofable" 2>/dev/null)
    fi
    _all=$(cat "$PM_DIR/.tz_spoofable" 2>/dev/null)
    [ -n "$_all" ] || _all="0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21
22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 56 62"
    _stale=0
    for _sz in $_all; do
        case " $_keep " in
            *" $_sz "*) continue ;;
        esac
        _sv=""
        IFS= read -r _sv < "/sys/class/thermal/thermal_zone$_sz/temp" 2>/dev/null
        [ "$_sv" = "25000" ] || continue
        echo 0 > "/sys/class/thermal/thermal_zone$_sz/emul_temp" 2>/dev/null && \
            _stale=$((_stale + 1))
    done
    [ "$_stale" -gt 0 ] && pm_logn "spoof: tier=$TIER cleared stale=$_stale zones from a wider tier"
    if [ "$TIER" = "lock" ]; then
        cmd thermalservice override-status 0 >/dev/null 2>&1
        pm_logn "spoof: tier=lock framework status override, 0 zones emulated"
        return 0
    fi
    pm_zone_cache_ok || pm_build_zone_cache
    if [ "$TIER" = "normal" ]; then
        LIST=$(cat "$PM_DIR/.tz_spoofable_core" 2>/dev/null)
        LISTFILE="$PM_DIR/.tz_spoofable_core"
    else
        LIST=$(cat "$PM_DIR/.tz_spoofable" 2>/dev/null)
        LISTFILE="$PM_DIR/.tz_spoofable"
    fi
    if [ -z "$LIST" ]; then
        rm -f "$PM_DIR/.tz_types" "$PM_DIR/.tz_spoofable" "$PM_DIR/.tz_spoofable_core"
        pm_build_zone_cache
        LIST=$(cat "$LISTFILE" 2>/dev/null)
    fi
    if [ -z "$LIST" ]; then
        pm_loge "spoof: ABORTED tier=$TIER zone classification produced an empty set"
        return 1
    fi
    for zn in $LIST; do
        z="/sys/class/thermal/thermal_zone$zn"
        # emul_temp is write-only (0200), so check zone temp == 25000.
        if [ "$TIER" = "max" ] || [ "$TIER" = "normal" ]; then
            cur=$(cat "$z/temp" 2>/dev/null)
            [ "$cur" = "25000" ] && { n=$((n + 1)); continue; }
            echo 25000 > "$z/emul_temp" 2>/dev/null && n=$((n + 1))
        else
            cur=$(cat "$z/temp" 2>/dev/null)
            [ "$cur" = "25000" ] || continue
            echo 0 > "$z/emul_temp" 2>/dev/null && c=$((c + 1))
        fi
    done
    if [ "$TIER" = "max" ] || [ "$TIER" = "normal" ]; then
        cmd thermalservice override-status 0 >/dev/null 2>&1
        pm_logn "spoof: tier=$TIER zones=$n at 25C + framework status override"
    else
        cmd thermalservice reset >/dev/null 2>&1
        if [ "$c" -gt 0 ]; then
            pm_logn "spoof: off, cleared zones=$c"
        fi
        return 0
    fi
}

tune_mem() {
    pm_wr /proc/sys/vm/min_free_kbytes 20480
    pm_wr /proc/sys/vm/extfrag_threshold 500
    pm_wr /proc/sys/vm/compaction_proactiveness 8
    pm_wr /sys/kernel/mm/lru_gen/enabled Y
    pm_wr /sys/kernel/mm/lru_gen/min_ttl_ms 500
    # Drop caches and compact once per boot only (tmpfs resets across reboots).
    if [ ! -f /dev/.pianomax_mem_boot ]; then
        sync >/dev/null 2>&1
        echo 3 > /proc/sys/vm/drop_caches 2>/dev/null
        echo 1 > /proc/sys/vm/compact_memory 2>/dev/null
        echo boot > /dev/.pianomax_mem_boot 2>/dev/null
    fi
}

tune_sched() {
    [ -d /sys/kernel/debug/sched ] || mount -t debugfs none /sys/kernel/debug 2>/dev/null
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

tune_display() {
    settings put secure user_refresh_rate 144 >/dev/null 2>&1
    settings put secure miui_refresh_rate 144 >/dev/null 2>&1
    settings put secure speed_mode_enable 1 >/dev/null 2>&1
    echo 144 > "$PM_DIR/.refresh_cache" 2>/dev/null
}

pm_apply_all() {
    PM_FAILS=0
    pm_state_rebuild
    ensure_thermald
    clear_emul
    disable_compute_zones
    apply_temp_spoof
    pin_cpu
    pin_boost_daemons
    pin_bus
    pin_gpu
    tune_mem
    tune_sched
    tune_walt
    tune_io
    tune_display
    settings put global watchdog_timeout_millis 180000 >/dev/null 2>&1
    pm_logn "apply_done: failures=$PM_FAILS (wr_miss + wr_fail above are the itemized list)"
    echo $PM_FAILS
}