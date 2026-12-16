#!/system/bin/sh
# PianoMax - single-shot status collector
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.

[ -n "${PM_DIR:-}" ] || PM_DIR=$(cd "$(dirname "$0")/.." 2>/dev/null && pwd)
[ -f "$PM_DIR/lib/common.sh" ] || PM_DIR=$(dirname "$0")
[ -n "${PM_DIR:-}" ] && [ -f "$PM_DIR/lib/common.sh" ] && . "$PM_DIR/lib/common.sh"

MODE=${1:-full}
case "$MODE" in --snapshot|snapshot|light) MODE=snapshot ;; esac

kv() { echo "$1=$2"; }

# ---- module ----
_ver=""; _id=""
while IFS= read -r _v; do
    case "$_v" in
        version=*) _ver=${_v#*=} ;;
        id=*)      _id=${_v#*=} ;;
    esac
done < "$PM_DIR/module.prop" 2>/dev/null
kv version "$_ver"
kv id "$_id"
if [ -f "$PM_DIR/disable" ]; then kv state disabled
elif [ -f "$PM_OFF" ]; then kv state off
else kv state on; fi
S=""
IFS= read -r S 2>/dev/null < "$PM_STATE"
case "$S" in
    "") kv hold "starting" ;;
    *)  kv hold "${S%%'|'*}" ;;
esac
_g=""
_gpid=""
IFS= read -r _gpid 2>/dev/null < "$PM_DIR/.guard_lock/pid"
if [ -n "$_gpid" ] && grep -aq guard.sh "/proc/$_gpid/cmdline" 2>/dev/null; then
    _g=$_gpid
else
    _g=$(pm_guard_pid 2>/dev/null)
    case $_g in "") _g=down ;; esac
fi
kv guard "$_g"
_pn=""; IFS= read -r _pn 2>/dev/null < "$PM_PROFILE"
case $_pn in "") _pn=极限 ;; esac
kv profile "$_pn"
_z=""; IFS= read -r _z 2>/dev/null < "$PM_ZONES"
kv zones "$_z"
kv thermald "$(getprop init.svc.mi_thermald)"

# ---- live clocks ----
IFS= read -r _v 2>/dev/null < "$CFG/policy0/scaling_cur_freq";  kv cur0 "$_v"
IFS= read -r _v 2>/dev/null < "$CFG/policy6/scaling_cur_freq";  kv cur6 "$_v"
IFS= read -r _v 2>/dev/null < "$CFG/policy0/scaling_max_freq";  kv max0 "$_v"
IFS= read -r _v 2>/dev/null < "$CFG/policy6/scaling_max_freq";  kv max6 "$_v"
IFS= read -r _v 2>/dev/null < "$CFG/policy0/scaling_min_freq";  kv min0 "$_v"
IFS= read -r _v 2>/dev/null < "$CFG/policy6/scaling_min_freq";  kv min6 "$_v"
IFS= read -r _v 2>/dev/null < "$CFG/policy0/scaling_governor";  kv gov  "$_v"
IFS= read -r _v 2>/dev/null < "$CFG/policy0/cpuinfo_max_freq";  kv hw0  "$_v"
IFS= read -r _v 2>/dev/null < "$CFG/policy6/cpuinfo_max_freq";  kv hw6  "$_v"
IFS= read -r _v 2>/dev/null < "$GPU/clock_mhz";                 kv gpu  "$_v"
IFS= read -r _v 2>/dev/null < "$GPU/thermal_pwrlevel";          kv tp   "$_v"
IFS= read -r _v 2>/dev/null < "$GPU/max_pwrlevel";              kv gpu_lvl "$_v"
IFS= read -r _v 2>/dev/null < "$GPU/max_gpuclk";                kv gpu_hw "$_v"
IFS= read -r _v 2>/dev/null < "$GPU/max_pwrlevel"; _gl=$_v
if [ -n "$_gl" ]; then
    _v=$(awk -v n=$((_gl + 1)) '{ print $n }' "$GPU/gpu_available_frequencies" 2>/dev/null)
    [ -n "$_v" ] || _v=0
    kv gpu_cap "$_v"
fi
IFS= read -r _v 2>/dev/null < "$BUS/DDR/cur_freq";              kv ddr  "$_v"
IFS= read -r _v 2>/dev/null < "$BUS/LLCC/cur_freq";             kv llcc "$_v"

# ---- temperatures & spoof state ----
PM_SPOOF_STATE=$PM_DIR/.spoof
SPOOF_RAW=""
IFS= read -r SPOOF_RAW 2>/dev/null < "$PM_SPOOF_STATE"
case "$SPOOF_RAW" in
    on|max) SPOOF_TIER=max ;;
    normal) SPOOF_TIER=normal ;;
    lock)   SPOOF_TIER=lock ;;
    *)      SPOOF_TIER=off ;;
esac
# Mirror apply_temp_spoof's degrade on kernel-governed presets (powersave).
if [ "$SPOOF_TIER" = "normal" ] || [ "$SPOOF_TIER" = "max" ]; then
    [ "$(pm_zones_kernel)" = "yes" ] && SPOOF_TIER=lock
fi
SPOOFABLE=" "
if [ "$SPOOF_TIER" = "max" ] || [ "$SPOOF_TIER" = "normal" ]; then
    pm_zone_cache_ok || pm_build_zone_cache
    SPOOFABLE=""
    if [ "$SPOOF_TIER" = "normal" ]; then
        IFS= read -r SPOOFABLE 2>/dev/null < "$PM_DIR/.tz_spoofable_core"
    else
        IFS= read -r SPOOFABLE 2>/dev/null < "$PM_DIR/.tz_spoofable"
    fi
    [ -n "$SPOOFABLE" ] || SPOOFABLE=" "
fi
SPOOF_CAP=0
case "$SPOOF_TIER" in
    max)    IFS= read -r _cap < "$PM_DIR/.tz_spoofable" ;;
    normal) IFS= read -r _cap < "$PM_DIR/.tz_spoofable_core" ;;
esac
if [ -n "$_cap" ]; then set -- $_cap; SPOOF_CAP=$#; fi
case "$SPOOF_CAP" in ''|*[!0-9]*) SPOOF_CAP=0 ;; esac
T_SKIN_MAX=0; T_HOT_MAX=0
ZTOT=0; ZD=0; SPOOF_N=0
V_CPU=0; V_GPU=0
for z in /sys/class/thermal/thermal_zone*; do
    ZTOT=$((ZTOT + 1))
    v=""
    IFS= read -r v 2>/dev/null < "$z/temp" || v=""
    case "$v" in ''|*[!0-9]*) v=0 ;; esac
    zn=${z##*/}; zn=${zn#thermal_zone}
    case "$PM_SKIN_ZONES" in
        *" $zn "*) [ "$v" -gt "$T_SKIN_MAX" ] && T_SKIN_MAX=$v ;;
    esac
    case "$v" in
        25000)
            case "$SPOOFABLE" in *" $zn "*) SPOOF_N=$((SPOOF_N + 1)) ;; esac ;;
        *) [ "$v" -gt "$T_HOT_MAX" ] && T_HOT_MAX=$v ;;
    esac
    case "$PM_CPU_ZONES" in
        *" $zn "*) [ "$v" -ne 25000 ] && [ "$v" -gt "$V_CPU" ] && V_CPU=$v ;;
    esac
    case "$PM_GPU_ZONES" in
        *" $zn "*) [ "$v" -ne 25000 ] && [ "$v" -gt "$V_GPU" ] && V_GPU=$v ;;
    esac
    m=""
    IFS= read -r m 2>/dev/null < "$z/mode"
    [ "$m" = "disabled" ] && ZD=$((ZD + 1))
done
BATT_T=""
IFS= read -r BATT_T 2>/dev/null < /sys/class/power_supply/battery/temp
case "$BATT_T" in ''|*[!0-9]*) BATT_T=0 ;; esac
TRIPC=105000; TRIPS=60000
_trip=""
IFS= read -r _trip 2>/dev/null < "$PM_TRIP"
if [ -n "$_trip" ]; then
    _x=${_trip%% *}
    _y=${_trip#* }
    case "$_x" in ''|*[!0-9]*) ;; *) TRIPC=$_x ;; esac
    [ "$_y" != "$_trip" ] && case "$_y" in ''|*[!0-9]*) ;; *) TRIPS=$_y ;; esac
fi
kv t_skin "$((T_SKIN_MAX / 1000))"
kv t_hot "$((T_HOT_MAX / 1000))"
kv trip_c "$((TRIPC / 1000))"
kv trip_s "$((TRIPS / 1000))"
# -1 marks spoofed cluster temperatures as unobservable in WebUI.
if [ "$SPOOF_N" -gt 0 ]; then kv t_cpu -1; else kv t_cpu $(( V_CPU / 1000 )); fi
if [ "$SPOOF_N" -gt 0 ]; then kv t_gpu -1; else kv t_gpu $(( V_GPU / 1000 )); fi
kv t_batt "$(( BATT_T / 10 ))"
if [ "$SPOOF_TIER" = "lock" ]; then
    kv spoof lock
elif [ "$SPOOF_TIER" != "off" ] && [ "$SPOOF_N" -gt 0 ]; then
    kv spoof "$SPOOF_TIER"
else
    kv spoof off
fi
kv spoof_n "$SPOOF_N"
kv spoof_cap "$SPOOF_CAP"
kv trip "$TRIPC $TRIPS"

OV_CACHE=""
IFS= read -r OV_CACHE 2>/dev/null < "$PM_DIR/.override"
if [ -n "$OV_CACHE" ]; then
    kv override "$OV_CACHE"
else
    kv override "$(dumpsys thermalservice 2>/dev/null | grep -m1 IsStatusOverride | tr -d ' ')"
fi

# ---- memory ----
MEMFREE=""; MEMAVAIL=""; CMAFREE=""
while IFS= read -r _ln; do
    case "$_ln" in
        MemFree:*)      set -- $_ln; MEMFREE=$2 ;;
        MemAvailable:*) set -- $_ln; MEMAVAIL=$2 ;;
        CmaFree:*)      set -- $_ln; CMAFREE=$2 ;;
    esac
done < /proc/meminfo 2>/dev/null
kv memfree "$MEMFREE"
kv memavail "$MEMAVAIL"
kv cmafree "$CMAFREE"

# ---- zones ----
kv zone_off "$ZD"
kv zone_on "$((ZTOT - ZD))"
kv zone_total "$ZTOT"

# ---- polling state keys ----
if [ "$MODE" != "never" ]; then
_tg=""; IFS= read -r _tg 2>/dev/null < "$PM_TARGET"
_b0=""; _b6=""
case "$_tg" in *" "*) _b0=${_tg%% *} _b6=${_tg#* } ;; esac
case $_b0 in ''|*[!0-9]*) _b0=3532800 ;; esac
case $_b6 in ''|*[!0-9]*) _b6=4320000 ;; esac
kv p_target       "$_b0 $_b6"
_st=""; IFS= read -r _st 2>/dev/null < "$PM_STAGE"
kv p_stage        "${_st:--}"
_t=""
IFS= read -r _t 2>/dev/null < "$PM_DIR/.gpu";      kv p_gpu "${_t:--}"
_t=""; IFS= read -r _t 2>/dev/null < "$PM_DIR/.gov";  kv d_gov "${_t:--}"
_t=""; IFS= read -r _t 2>/dev/null < "$PM_DIR/.trip"; kv d_trip "${_t:--}"
_t=""; IFS= read -r _t 2>/dev/null < "$PM_DIR/.spoof"; kv d_spoof_tier "${_t:--}"
_rfr=""
IFS= read -r _rfr 2>/dev/null < "$PM_DIR/.refresh_cache"
if [ -z "$_rfr" ]; then
    _rfr=$(settings get secure user_refresh_rate 2>/dev/null)
    [ -n "$_rfr" ] && [ "$_rfr" != "null" ] && echo "$_rfr" > "$PM_DIR/.refresh_cache" 2>/dev/null
fi
kv p_refresh "$_rfr"
fi

# ---- full-only slider nodes ----
# /proc/sys/* seq_files read 1 byte per mksh builtin read, so use pm_cat there.
if [ "$MODE" != "snapshot" ]; then
    _v=""
    kv p_min_free   "$(pm_cat "/proc/sys/vm/min_free_kbytes")"
    kv p_extfrag    "$(pm_cat "/proc/sys/vm/extfrag_threshold")"
    kv p_proact     "$(pm_cat "/proc/sys/vm/compaction_proactiveness")"
    IFS= read -r _v 2>/dev/null < /sys/kernel/mm/lru_gen/min_ttl_ms;            kv p_min_ttl    "$_v"
    IFS= read -r _v 2>/dev/null < /sys/kernel/debug/sched/base_slice_ns;        kv p_slice      "$_v"
    IFS= read -r _v 2>/dev/null < /sys/kernel/debug/sched/migration_cost_ns;    kv p_mig        "$_v"
    IFS= read -r _v 2>/dev/null < /dev/cpuctl/top-app/cpu.uclamp.min;           kv p_uclamp_min "$_v"
    IFS= read -r _v 2>/dev/null < /dev/cpuctl/background/cpu.uclamp.max;        kv p_bg_max     "$_v"
    kv p_rtdef  "$(pm_cat "/proc/sys/kernel/sched_util_clamp_min_rt_default")"
    kv p_boost_ms   "$(pm_cat "/proc/sys/walt/input_boost/input_boost_ms")"
    kv p_edboost    "$(pm_cat "/proc/sys/walt/sched_ed_boost")"
    IFS= read -r _v 2>/dev/null < "$GPU/idle_timer";                            kv p_gpu_idle   "$_v"
    IFS= read -r _v 2>/dev/null < "$GPU/ifpc";                                  kv p_gpu_ifpc   "$_v"
    IFS= read -r _v 2>/dev/null < "$GPU/min_pwrlevel";                          kv p_gpu_minp   "$_v"
    IFS= read -r _v 2>/dev/null < "$BUS/DDR/soc:qcom,memlat:ddr:prime/min_freq"; kv p_ddr       "$_v"
    IFS= read -r _v 2>/dev/null < "$BUS/LLCC/soc:qcom,memlat:llcc:prime/min_freq"; kv p_llcc    "$_v"
    kv p_watchdog "$(settings get global watchdog_timeout_millis 2>/dev/null)"
fi