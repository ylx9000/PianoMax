#!/system/bin/sh
# PianoMax - restore factory defaults (OS3.0.309.0.WPYCNXM baseline)
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.

. "$(dirname "$0")/lib/common.sh"
PM_COMP=restore

[ "$(getprop ro.product.device)" = "piano" ] || { echo "unsupported device: $(getprop ro.product.device)"; exit 1; }

rm -f "$PM_STAGE" "$PM_TARGET" "$PM_STATE" "$PM_STATE.tmp" "$PM_DIR/.gov" "$PM_DIR/.tripped"
rm -f "$PM_DIR/.mem_boot_done" /dev/.pianomax_mem_boot
rm -f "$PM_DIR/.spoof"

# Clear framework thermal override before re-enabling thermal zones.
cmd thermalservice reset >/dev/null 2>&1

_rz=0
for z in /sys/class/thermal/thermal_zone*; do
    IFS= read -r _zv < "$z/temp" 2>/dev/null
    [ "$_zv" = "25000" ] && _rz=$((_rz + 1))
    echo 0 > "$z/emul_temp" 2>/dev/null
    echo enabled > "$z/mode" 2>/dev/null
done
[ "$_rz" -gt 0 ] && echo "restore: cleared emulation on $_rz zone(s)"

echo -n "" > "$TM/cpu_limits" 2>/dev/null

echo 1 > /sys/devices/system/cpu/cpu0/core_ctl/enable 2>/dev/null
echo 1 > /sys/devices/system/cpu/cpu6/core_ctl/enable 2>/dev/null

for p in policy0 policy6; do
    av=$(cat "$CFG/$p/scaling_available_governors" 2>/dev/null)
    case "$av" in
        *walt*) echo walt > "$CFG/$p/scaling_governor" 2>/dev/null ;;
        *)      echo schedutil > "$CFG/$p/scaling_governor" 2>/dev/null ;;
    esac
done

for p in policy0 policy6; do
    hw=$(cat "$CFG/$p/cpuinfo_max_freq" 2>/dev/null)
    [ -n "$hw" ] && echo "$hw" > "$CFG/$p/scaling_max_freq" 2>/dev/null
done

echo 556800  > "$CFG/policy0/scaling_min_freq" 2>/dev/null
echo 1017600 > "$CFG/policy6/scaling_min_freq" 2>/dev/null

echo 1 > /sys/module/perfmgr/parameters/perfmgr_enable 2>/dev/null

echo 1100000000 > "$GPU/devfreq/max_freq" 2>/dev/null

# Release thermal_pwrlevel to 0; the stock governor re-arms it as needed.
echo 12   > "$GPU/min_pwrlevel"     2>/dev/null
echo 0    > "$GPU/max_pwrlevel"     2>/dev/null
echo 0    > "$GPU/thermal_pwrlevel" 2>/dev/null
echo 80   > "$GPU/idle_timer"       2>/dev/null
echo 1    > "$GPU/ifpc"             2>/dev/null
echo -7   > "$GPU/wake_nice"        2>/dev/null
echo 100  > "$GPU/wake_timeout"     2>/dev/null

# sched
echo 3000000 > /sys/kernel/debug/sched/base_slice_ns 2>/dev/null
echo 500000  > /sys/kernel/debug/sched/migration_cost_ns 2>/dev/null
echo 0       > /dev/cpuctl/top-app/cpu.uclamp.latency_sensitive 2>/dev/null
echo 0       > /dev/cpuctl/top-app/cpu.uclamp.min 2>/dev/null
echo max     > /dev/cpuctl/background/cpu.uclamp.max 2>/dev/null
echo 0       > /proc/sys/kernel/sched_util_clamp_min_rt_default 2>/dev/null

# vm
echo 65    > /proc/sys/vm/watermark_scale_factor 2>/dev/null
echo 11584 > /proc/sys/vm/min_free_kbytes 2>/dev/null
echo 0     > /proc/sys/vm/compaction_proactiveness 2>/dev/null
echo 500   > /proc/sys/vm/extfrag_threshold 2>/dev/null
echo 0     > /sys/kernel/mm/lru_gen/min_ttl_ms 2>/dev/null
echo 1     > /proc/sys/vm/compact_unevictable_allowed 2>/dev/null
echo Y     > /sys/kernel/mm/lru_gen/enabled 2>/dev/null

# walt
echo "864000 0 0 0 0 0 0 0"              > /proc/sys/walt/input_boost/input_boost_freq 2>/dev/null
echo 0                                  > /proc/sys/walt/input_boost/input_boost_ms 2>/dev/null
echo "2400000 0 0 0 0 0 2841600 0"      > /proc/sys/walt/input_boost/powerkey_input_boost_freq 2>/dev/null
echo 400                                > /proc/sys/walt/input_boost/powerkey_input_boost_ms 2>/dev/null
echo 4                                  > /proc/sys/walt/sched_ravg_window_nr_ticks 2>/dev/null
echo 99                                 > /proc/sys/walt/walt_rtg_cfs_boost_prio 2>/dev/null
echo 10                                 > /proc/sys/walt/sched_ed_boost 2>/dev/null
echo 0                                  > /proc/sys/walt/sched_asymcap_boost 2>/dev/null
echo 0                                  > /proc/sys/walt/sched_pipeline_busy_boost_pct 2>/dev/null
echo 1                                  > /proc/sys/walt/sched_boost 2>/dev/null
echo 2147483647                         > /proc/sys/walt/sched_high_perf_cluster_freq_cap 2>/dev/null

# io
echo 512 > /sys/class/block/sda/queue/read_ahead_kb 2>/dev/null
echo 512 > /sys/class/block/sda/queue/max_sectors_kb 2>/dev/null
echo 1   > /sys/block/sda/queue/add_random 2>/dev/null
for d in /sys/fs/f2fs/dm-*; do
    [ -d "$d" ] || continue
    echo 200 > "$d/cp_interval" 2>/dev/null
    echo 1   > "$d/ram_thresh" 2>/dev/null
done

# DDR / LLCC factory votes
for v in prime prime-latfloor gold gold-compute; do
    d="$BUS/DDR/soc:qcom,memlat:ddr:$v/min_freq"
    [ -e "$d" ] && echo 547000 > "$d" 2>/dev/null
    l="$BUS/LLCC/soc:qcom,memlat:llcc:$v/min_freq"
    [ -e "$l" ] && echo 350000 > "$l" 2>/dev/null
done
for d in "$BUS/LLCC/240b3400.qcom,bwmon-llcc-gold" "$BUS/LLCC/240b7400.qcom,bwmon-llcc-prime"; do
    [ -d "$d" ] || continue
    echo 350000 > "$d/min_freq" 2>/dev/null
    echo 806000 > "$d/max_freq" 2>/dev/null
done

settings put secure user_refresh_rate 120 2>/dev/null
settings put secure miui_refresh_rate 120 2>/dev/null
settings delete secure speed_mode_enable 2>/dev/null
settings delete global watchdog_timeout_millis 2>/dev/null

sync
echo 3 > /proc/sys/vm/drop_caches 2>/dev/null
echo 1 > /proc/sys/vm/compact_memory 2>/dev/null

# Unlock unconditionally before reverting vendor thermal tables.
chattr -R -i /data/vendor/thermal/config 2>/dev/null
if [ -f "$PM_DIR/lib/thermal.sh" ]; then
    . "$PM_DIR/lib/thermal.sh"
    pm_thermal_revert
fi

for svc in perfd perfd.dyn qti-perfd perf-l2; do
    start "$svc" 2>/dev/null || true
done

pm_logn "restore_done: stock state recovered"
echo "restore done"