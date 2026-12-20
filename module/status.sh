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
if [ -f "$PM_DIR/disable" ] || [ -f "$PM_DIR/remove" ]; then kv state disabled
elif [ -f "$PM_OFF" ]; then kv state off
else kv state on; fi
S=""
IFS= read -r S 2>/dev/null < "$PM_STATE"
case "$S" in
    "") kv hold "starting" ;;
    *)  kv hold "${S%%'|'*}" ;;
esac
_g=$(pm_guard_pid 2>/dev/null) || _g=down
if [ "$_g" != down ]; then
    pm_heartbeat_fresh || _g=down
fi
pm_get _failures "$PM_DIR/.failures"; kv failures "$_failures"
pm_get _table "$PM_DIR/.thermal_mode"; kv table "$_table"
if [ -f "$PM_DIR/.restore_pending" ] || [ -e "$PM_PERSIST/thermal/.await_reload" ] ||
   { [ -e "$PM_DIR/.applying" ] && ! pm_writer_active; } ||
   { [ -f "$PM_OFF" ] && { [ -s "$PM_DIR/.thermal_mode" ] || [ -d "$PM_PERSIST/thermal" ]; }; }; then kv restore_pending 1; else kv restore_pending 0; fi
if pm_nolimit_on; then kv nolimit 1; else kv nolimit 0; fi
[ "$(pm_cat "$PM_CPUIDLE")" = "1" ] && kv cpuidle 1 || kv cpuidle 0
[ "$(pm_cat "$PM_JOYOSE")" = "1" ] && kv joyose 1 || kv joyose 0
_sc=$(pm_cat "$TM/sconfig"); kv sconfig "${_sc:--}"
_upm=$(pm_cat "$PM_UPMIG")
if ! pm_num "$_upm"; then
    case "$(pm_preset_key)" in
        overdrive) _upm=40 ;;
        extreme)   _upm=45 ;;
        *)         _upm=55 ;;
    esac
fi
kv upmigrate "$_upm"
_scn=0
if [ -n "$_table" ]; then
    . "$PM_DIR/lib/thermal.sh"
    for _sf in $T_SCENES; do
        [ -f "$T_DIR/$_sf" ] && _scn=$((_scn+1))
    done
fi
kv scenes_count "$_scn"
if [ -e "$PM_PERSIST/thermal/.await_reload" ]; then kv recovery reload
elif [ -e "$PM_DIR/.restore_pending" ]; then kv recovery pending
elif [ -e "$PM_DIR/.applying" ]; then kv recovery applying
else kv recovery idle; fi
pm_get _retry "$PM_DIR/.restore_retry"
kv retry_count "${_retry%% *}"
kv guard "$_g"
_pn=""; IFS= read -r _pn 2>/dev/null < "$PM_PROFILE"
case $_pn in "") _pn=均衡 ;; esac
kv profile "$_pn"
_z=""; IFS= read -r _z 2>/dev/null < "$PM_ZONES"
kv zones "$_z"
kv thermald "$(getprop init.svc.mi_thermald)"

# ---- live clocks ----
pm_get _v "$CFG/policy0/scaling_cur_freq";  kv cur0 "$_v"
pm_get _v "$CFG/policy6/scaling_cur_freq";  kv cur6 "$_v"
pm_get _v "$CFG/policy0/scaling_max_freq";  kv max0 "$_v"
pm_get _v "$CFG/policy6/scaling_max_freq";  kv max6 "$_v"
pm_get _v "$CFG/policy0/scaling_min_freq";  kv min0 "$_v"
pm_get _v "$CFG/policy6/scaling_min_freq";  kv min6 "$_v"
pm_get _v "$CFG/policy0/scaling_governor";  kv gov  "$_v"
pm_get _v "$CFG/policy0/cpuinfo_max_freq";  kv hw0  "$_v"
pm_get _v "$CFG/policy6/cpuinfo_max_freq";  kv hw6  "$_v"
pm_get _v "$GPU/clock_mhz";                 kv gpu  "$_v"
pm_get _v "$GPU/thermal_pwrlevel";          kv tp   "$_v"
pm_get _gl "$GPU/max_pwrlevel";             kv gpu_lvl "$_gl"
pm_get _v "$GPU/max_gpuclk";                kv gpu_hw "$_v"
if [ -n "$_gl" ]; then
    _v=$(awk -v n=$((_gl + 1)) '{ print $n }' "$GPU/gpu_available_frequencies" 2>/dev/null)
    [ -n "$_v" ] || _v=0
    kv gpu_cap "$_v"
fi
pm_get _v "$CFG/policy6/scaling_governor"; kv gov6 "$_v"
pm_get _v "$BUS/DDR/soc:qcom,memlat:ddr:prime/min_freq"; kv ddr_floor "$_v"
pm_get _v "$BUS/LLCC/soc:qcom,memlat:llcc:prime/min_freq"; kv llcc_floor "$_v"
pm_get _v "$PM_BUS"; kv bus_target "$_v"
pm_get _v "$BUS/DDR/cur_freq";              kv ddr  "$_v"
pm_get _v "$BUS/LLCC/cur_freq";             kv llcc "$_v"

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
pm_build_zone_cache
case "$SPOOF_TIER" in
    normal) SPOOFABLE=$PM_SPOOF_CORE ;;
    max) SPOOFABLE=$PM_SPOOFABLE ;;
    *) SPOOFABLE=" " ;;
esac
set -- $SPOOFABLE
SPOOF_CAP=$#
T_SKIN_MAX=0; T_HOT_MAX=0
ZTOT=0; ZD=0; SPOOF_N=0
V_CPU=0; V_GPU=0
for z in /sys/class/thermal/thermal_zone*; do
    [ -d "$z" ] || continue
    ZTOT=$((ZTOT + 1))
    v=""
    IFS= read -r v 2>/dev/null < "$z/temp" || v=""
    case "$v" in ''|*[!0-9]*) v=0 ;; esac
    zn=${z##*/}; zn=${zn#thermal_zone}
    case "$PM_SKIN_READ$PM_SILICON_ZONES" in
        *" $zn "*) pm_range "$v" 1000 200000 || v=0 ;;
    esac
    case "$PM_SKIN_READ" in
        *" $zn "*) [ "$v" -gt "$T_SKIN_MAX" ] && T_SKIN_MAX=$v ;;
    esac
    case "$PM_SILICON_ZONES" in *" $zn "*) [ "$v" -gt "$T_HOT_MAX" ] && T_HOT_MAX=$v ;; esac
    case "$v" in
        25000)
            case "$SPOOFABLE" in *" $zn "*) [ -f "$PM_SAVED/emulated/$zn" ] && SPOOF_N=$((SPOOF_N + 1)) ;; esac ;;

    esac
    # Report only the same primary CPU/GPU sensors used for protection.
    if [ ! -e "$PM_SAVED/emulated/$zn" ]; then
        case "$PM_PRIMARY_CPU" in *" $zn "*) [ "$v" -gt "$V_CPU" ] && V_CPU=$v ;; esac
        case "$PM_PRIMARY_GPU" in *" $zn "*) [ "$v" -gt "$V_GPU" ] && V_GPU=$v ;; esac
    fi
    m=""
    IFS= read -r m 2>/dev/null < "$z/mode"
    [ "$m" = "disabled" ] && ZD=$((ZD + 1))
done
BATT_T=""
IFS= read -r BATT_T 2>/dev/null < /sys/class/power_supply/battery/temp
case "$BATT_T" in ''|*[!0-9]*) BATT_T="" ;; esac
pm_thresholds
TRIPC=$PM_TRIPC; TRIPS=$PM_TRIPS_RAW
if [ "$V_CPU" -gt 0 ] && [ "$V_GPU" -gt 0 ] && [ "$T_SKIN_MAX" -gt 0 ]; then
    kv sensors_valid 1
else
    kv sensors_valid 0
fi
kv effective_trip_s "$((PM_TRIPS/1000))"
if [ "$T_SKIN_MAX" -gt 0 ]; then kv t_skin "$((T_SKIN_MAX / 1000))"; else kv t_skin "-"; fi
if [ "$T_HOT_MAX" -gt 0 ]; then kv t_hot "$((T_HOT_MAX / 1000))"; else kv t_hot "-"; fi
kv trip_c "$((TRIPC / 1000))"
kv trip_s "$((TRIPS / 1000))"
# -1 marks spoofed cluster temperatures as unobservable in WebUI.
if [ "$SPOOF_N" -gt 0 ] || [ "$V_CPU" -eq 0 ]; then kv t_cpu -1; else kv t_cpu $(( V_CPU / 1000 )); fi
if [ "$SPOOF_N" -gt 0 ] || [ "$V_GPU" -eq 0 ]; then kv t_gpu -1; else kv t_gpu $(( V_GPU / 1000 )); fi
if [ -n "$BATT_T" ]; then kv t_batt "$(( BATT_T / 10 ))"; else kv t_batt "-"; fi
if [ "$SPOOF_TIER" = "lock" ] && [ -f "$PM_SAVED/override" ]; then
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
if [ ! -f "$PM_SAVED/override" ]; then
    kv override inactive
elif [ -n "$OV_CACHE" ]; then
    kv override "$OV_CACHE"
else
    kv override "$(timeout 2 dumpsys thermalservice 2>/dev/null | grep -m1 IsStatusOverride | tr -d ' ')"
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

_tg=""; IFS= read -r _tg 2>/dev/null < "$PM_TARGET"
_b0=""; _b6=""
case "$_tg" in *" "*) _b0=${_tg%% *} _b6=${_tg#* } ;; esac
case $_b0 in ''|*[!0-9]*) _b0=3532800 ;; esac
case $_b6 in ''|*[!0-9]*) _b6=4320000 ;; esac
kv p_target       "$_b0 $_b6"
_mt=$(pm_cat "$PM_MIN_TARGET"); kv p_min_target "${_mt:--}"
kv p_cpu_min0 "$(pm_min0)"
kv p_cpu_min6 "$(pm_min6)"
_st=""; IFS= read -r _st 2>/dev/null < "$PM_STAGE"
kv p_stage        "${_st:--}"
_t=""
IFS= read -r _t 2>/dev/null < "$PM_DIR/.gpu";      kv p_gpu "${_t:--}"
pm_get _gm "$GPU/min_pwrlevel"
kv gpu_floor_live "$_gm"
if [ -n "$_gm" ]; then kv p_gpu_minp "$_gm"; else kv p_gpu_minp "$(pm_gpu_minp)"; fi
_t=""; IFS= read -r _t 2>/dev/null < "$PM_DIR/.gov";  kv d_gov "${_t:--}"
_t=""; IFS= read -r _t 2>/dev/null < "$PM_DIR/.trip"; kv d_trip "${_t:--}"
_t=""; IFS= read -r _t 2>/dev/null < "$PM_DIR/.spoof"; kv d_spoof_tier "${_t:--}"
_rfr=""
IFS= read -r _rfr 2>/dev/null < "$PM_DIR/.refresh_cache"
if [ -z "$_rfr" ] || [ "$MODE" != snapshot ]; then
    # Android returns literal "null" for an unset refresh rate. Cache that
    # result too, but never cache a failed binder command.
    if _rfr=$(settings get secure user_refresh_rate 2>/dev/null); then
        case "$_rfr" in
            null) echo null > "$PM_DIR/.refresh_cache" 2>/dev/null ;;
            *) pm_num "$_rfr" && echo "$_rfr" > "$PM_DIR/.refresh_cache" 2>/dev/null ;;
        esac
    else
        _rfr=""
        rm -f "$PM_DIR/.refresh_cache"
    fi
fi
kv p_refresh "$_rfr"

# ---- full-only slider nodes ----
# /proc/sys/* seq_files read 1 byte per mksh builtin read, so use pm_cat there.
if [ "$MODE" != "snapshot" ]; then
    _v=""
    if pm_rom_supported; then kv rom_supported 1; else kv rom_supported 0; fi
    kv p_min_free   "$(pm_cat "/proc/sys/vm/min_free_kbytes")"
    kv p_extfrag    "$(pm_cat "/proc/sys/vm/extfrag_threshold")"
    kv p_proact     "$(pm_cat "/proc/sys/vm/compaction_proactiveness")"
    pm_get _v /sys/kernel/mm/lru_gen/min_ttl_ms;            kv p_min_ttl    "$_v"
    pm_get _v /sys/kernel/debug/sched/base_slice_ns;        kv p_slice      "$_v"
    pm_get _v /sys/kernel/debug/sched/migration_cost_ns;    kv p_mig        "$_v"
    pm_get _v /dev/cpuctl/top-app/cpu.uclamp.min;           kv p_uclamp_min "$_v"
    pm_get _v /dev/cpuctl/background/cpu.uclamp.max;        kv p_bg_max     "$_v"
    kv p_rtdef  "$(pm_cat "/proc/sys/kernel/sched_util_clamp_min_rt_default")"
    kv p_boost_ms   "$(pm_cat "/proc/sys/walt/input_boost/input_boost_ms")"
    kv p_edboost    "$(pm_cat "/proc/sys/walt/sched_ed_boost")"
    pm_get _v "$GPU/idle_timer";                            kv p_gpu_idle   "$_v"
    pm_get _v "$GPU/ifpc";                                  kv p_gpu_ifpc   "$_v"
    pm_get _v "$BUS/DDR/soc:qcom,memlat:ddr:prime/min_freq"; kv p_ddr       "$_v"
    pm_get _v "$BUS/LLCC/soc:qcom,memlat:llcc:prime/min_freq"; kv p_llcc    "$_v"
    kv p_watchdog "$(settings get global watchdog_timeout_millis 2>/dev/null)"
fi
