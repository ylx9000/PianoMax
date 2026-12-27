#!/system/bin/sh
# PianoMax - single-shot status collector
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.

[ -n "${PM_DIR:-}" ] || PM_DIR=$(cd "$(dirname "$0")/.." 2>/dev/null && pwd)
[ -f "$PM_DIR/lib/common.sh" ] || PM_DIR=$(dirname "$0")
if [ -x "$PM_DIR/bin/pm-fast" ]; then
    exec "$PM_DIR/bin/pm-fast" status "$@"
fi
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
done 2>/dev/null < "$PM_DIR/module.prop"
kv version "$_ver"
kv id "$_id"
if [ -f "$PM_DIR/disable" ] || [ -f "$PM_DIR/remove" ]; then kv state disabled
elif [ -f "$PM_OFF" ]; then kv state off
else kv state on; fi
S=""
IFS= read -r S 2>/dev/null < "$PM_STATE"
if [ -z "$S" ] && [ "$PM_RUN_DIR" != "$PM_DIR" ]; then
    IFS= read -r S 2>/dev/null < "$PM_DIR/.state"
fi
case "$S" in
    "") kv hold "starting" ;;
    *)  kv hold "${S%%'|'*}" ;;
esac
_g=$(pm_guard_pid 2>/dev/null) || _g=down
if [ "$_g" != down ]; then
    pm_heartbeat_fresh || _g=down
fi
pm_get _failures "$PM_DIR/.failures"; kv failures "$_failures"
pm_get _skips "$PM_DIR/.skips"; kv skipped "$_skips"
pm_get _table "$PM_DIR/.thermal_mode"; kv table "$_table"
if [ -f "$PM_DIR/.restore_pending" ]; then kv restore_pending 1; else kv restore_pending 0; fi
pm_thresholds
kv nolimit "$NOLIMIT"
if pm_cooler_lock_on; then kv cooler_lock 1; else kv cooler_lock 0; fi
if [ -f "$PM_DIR/.cooler_optout" ]; then kv cooler_optout 1; else kv cooler_optout 0; fi
_ext444=0
if [ -f "$PM_LOG" ]; then
    _ext444=$(tail -n 300 "$PM_LOG" 2>/dev/null | grep -c 'policy_retry.*restored_mode=444' 2>/dev/null) || _ext444=0
fi
case "$_ext444" in ''|*[!0-9]*) _ext444=0 ;; esac
kv ext_lock_444 "$_ext444"
pm_get _flag "$PM_CPUIDLE" && [ "$_flag" = 1 ] && kv cpuidle 1 || kv cpuidle 0
pm_get _flag "$PM_JOYOSE" && [ "$_flag" = 1 ] && kv joyose 1 || kv joyose 0
pm_get _sc "$TM/sconfig"; kv sconfig "${_sc:--}"
pm_load_ctx
pm_get _upm "$PM_UPMIG"
if ! pm_num "$_upm"; then
    case "$PM_CTX_KEY" in
        overdrive) _upm=25 ;;
        extreme)   _upm=35 ;;
        *)         _upm=45 ;;
    esac
fi
kv upmigrate "$_upm"
_scn=0
if [ -n "$_table" ]; then
    _scdir=/data/vendor/thermal/config
    _list="$PM_PERSIST/thermal/scenes.list"
    if [ -s "$_list" ] && [ ! -L "$_list" ]; then
        while IFS= read -r _scene; do
            case "$_scene" in */*|thermal-map*.conf|thermal-region-map.conf) continue ;; thermal-*.conf) ;; *) continue ;; esac
            [ -f "$_scdir/$_scene" ] && [ ! -L "$_scdir/$_scene" ] && _scn=$((_scn + 1))
        done < "$_list"
    else
        for _sf in "$_scdir"/thermal-*.conf; do
            case "${_sf##*/}" in thermal-map*.conf|thermal-region-map.conf) continue ;; esac
            [ -f "$_sf" ] && [ ! -L "$_sf" ] && _scn=$((_scn + 1))
        done
    fi
fi
kv scenes_count "$_scn"
kv guard "$_g"
_pn=""; IFS= read -r _pn 2>/dev/null < "$PM_PROFILE"
case $_pn in "") _pn=均衡 ;; esac
kv profile "$_pn"
_zout=kernel
if [ "$ZONES_KERNEL" = module ] && pm_rom_supported; then _zout=module; fi
kv zones "$_zout"
_pm_bg=$(pm_cat "$PM_DIR/.bgsync_state")
kv bgsync "$_pm_bg"
_pm_th=$(getprop init.svc.mi_thermald)
case "$_pm_th" in
    running) kv thermald running ;;
    restarting|starting) kv thermald restarting ;;
    *)
        case "$_pm_bg" in
            pending:*) kv thermald restarting ;;
            *) kv thermald "${_pm_th:-stopped}" ;;
        esac ;;
esac
pm_get _v "$CFG/policy6/scaling_governor"; kv gov6 "$_v"
pm_get _v "$BUS/DDR/soc:qcom,memlat:ddr:prime/max_freq"; kv ddr_cap "$_v"
pm_get _v "$BUS/LLCC/soc:qcom,memlat:llcc:prime/max_freq"; kv llcc_cap "$_v"
pm_get _v "$BUS/DDR/soc:qcom,memlat:ddr:prime/min_freq"; kv ddr_floor "$_v"
pm_get _v "$BUS/LLCC/soc:qcom,memlat:llcc:prime/min_freq"; kv llcc_floor "$_v"
pm_get _v "$GPU/min_pwrlevel"; kv gpu_floor_live "$_v"
pm_get _v "$GPU/ifpc"; kv live_ifpc "$_v"
pm_get _v /sys/devices/system/cpu/qcom_lpm/parameters/sleep_disabled; kv live_sleep "$_v"
if read -r _bd _bl _extra 2>/dev/null < "$PM_BUS" &&
   pm_num "$_bd" && pm_num "$_bl" && [ -z "$_extra" ]; then
    kv p_ddr_target "$_bd"
    kv p_llcc_target "$_bl"
else
    kv p_ddr_target "$PM_CTX_DDR"
    kv p_llcc_target "$PM_CTX_LLCC"
fi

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
    _v=0
    if pm_range "$_gl" 0 13 && pm_get _freqs "$GPU/gpu_available_frequencies"; then
        case "$_freqs" in
            *[!0-9[:space:]]*) ;;
            *)
                _fi=0
                for _freq in $_freqs; do
                    if [ "$_fi" -eq "$_gl" ]; then _v=$_freq; break; fi
                    _fi=$((_fi + 1))
                done ;;
        esac
    fi
    kv gpu_cap "$_v"
fi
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
    [ "$PM_CTX_ZONES_KERNEL" = "yes" ] && SPOOF_TIER=lock
fi
pm_build_zone_cache
case "$SPOOF_TIER" in
    normal) SPOOFABLE=$PM_SPOOF_CORE ;;
    max)
        SPOOFABLE=$PM_SPOOFABLE
        pm_nolimit_on && SPOOFABLE="$SPOOFABLE$PM_OD_SPOOFABLE"
        ;;
    *) SPOOFABLE=" " ;;
esac
set -- $SPOOFABLE
SPOOF_CAP=$#
_valid=0
pm_sample && _valid=1
T_SKIN_MAX=$PM_TSKIN; T_HOT_MAX=$PM_TMAX; T_HOT_ZONE=""
if pm_num "$PM_TMAX_ZONE"; then
    pm_get T_HOT_ZONE "/sys/class/thermal/thermal_zone$PM_TMAX_ZONE/type" || T_HOT_ZONE="zone$PM_TMAX_ZONE"
fi
V_CPU=$PM_CPU_PEAK; V_GPU=$PM_GPU_PEAK
ZTOT=0; ZD=0; SPOOF_N=0
ZOWN=0
_tpmic=-1; _socd=-1
for z in /sys/class/thermal/thermal_zone*; do
    [ -d "$z" ] || continue
    ZTOT=$((ZTOT + 1))
    zn=${z##*zone}
    [ ! -f "$PM_SAVED/emulated/$zn" ] || SPOOF_N=$((SPOOF_N + 1))
    m=""
    IFS= read -r m 2>/dev/null < "$z/mode"
    if [ "$m" = disabled ]; then
        ZD=$((ZD + 1))
        [ ! -f "$PM_SAVED$z/mode" ] || ZOWN=$((ZOWN + 1))
    fi
    _ty=""; IFS= read -r _ty 2>/dev/null < "$z/type" || continue
    case "$_ty" in
        pm8550_tz) _tv=$(pm_cat "$z/temp"); pm_num "$_tv" && [ "$_tv" -gt 0 ] && _tpmic=$((_tv / 1000)) ;;
        pmih010x_tz) [ "$_tpmic" -lt 0 ] && _tv=$(pm_cat "$z/temp") && pm_num "$_tv" && [ "$_tv" -gt 0 ] && _tpmic=$((_tv / 1000)) ;;
        socd) _tv=$(pm_cat "$z/temp"); pm_num "$_tv" && [ "$_tv" -ge 0 ] && [ "$_tv" -le 100 ] && _socd=$_tv ;;
    esac
done
BATT_T=""
IFS= read -r BATT_T 2>/dev/null < /sys/class/power_supply/battery/temp
case "$BATT_T" in ''|*[!0-9]*) BATT_T="" ;; esac
kv ddr_valid "$PM_DDR_OK"
TRIPC=$PM_TRIPC; TRIPS=$PM_TRIPS_RAW
kv sensors_valid "$_valid"
kv trip_ddr "$((PM_TRIPDDR / 1000))"
if [ "$PM_DDR_PEAK" -gt 0 ]; then kv t_ddr "$((PM_DDR_PEAK / 1000))"; else kv t_ddr "-"; fi
kv skin_source "$PM_SKIN_SOURCE"
kv effective_trip_s "$((PM_TRIPS/1000))"
if [ "$T_SKIN_MAX" -gt 0 ]; then kv t_skin "$((T_SKIN_MAX / 1000))"; else kv t_skin "-"; fi
if [ "$T_HOT_MAX" -gt 0 ]; then kv t_hot "$((T_HOT_MAX / 1000))"; else kv t_hot "-"; fi
kv t_hot_zone "${T_HOT_ZONE:--}"
kv trip_c "$((TRIPC / 1000))"
kv trip_s "$((TRIPS / 1000))"
# -1 marks spoofed cluster temperatures as unobservable in WebUI.
if [ "$SPOOF_N" -gt 0 ] || [ "$V_CPU" -eq 0 ]; then kv t_cpu -1; else kv t_cpu $(( V_CPU / 1000 )); fi
if [ "$SPOOF_N" -gt 0 ] || [ "$V_GPU" -eq 0 ]; then kv t_gpu -1; else kv t_gpu $(( V_GPU / 1000 )); fi
if [ -n "$BATT_T" ]; then kv t_batt "$(( BATT_T / 10 ))"; else kv t_batt "-"; fi
_bpct=$(pm_cat /sys/class/power_supply/battery/capacity)
case "$_bpct" in ''|*[!0-9]*) _bpct="-" ;; esac
kv bat_pct "$_bpct"
_bstat=$(pm_cat /sys/class/power_supply/battery/status)
kv bat_status "${_bstat:--}"
_buv=$(pm_cat /sys/class/power_supply/battery/voltage_now)
_bua=$(pm_cat /sys/class/power_supply/battery/current_now)
_bmv=0
case "$_buv" in ''|*[!0-9]*) kv bat_mv "-" ;; *) _bmv=$((_buv / 1000)); kv bat_mv "$_bmv" ;; esac
case "$_bua" in ''|*[!-0-9]*) kv bat_ma "-" ;; *) kv bat_ma "$((_bua / 1000))" ;; esac
_pw="-"
if [ "$_bmv" -gt 0 ]; then
    case "$_bua" in ''|*[!-0-9]*) ;; *) _abs=${_bua#-}; _pw=$(awk "BEGIN{printf \"%.1f\", ($_buv * $_abs) / 1e12}" 2>/dev/null || echo "-") ;; esac
fi
kv pwr_w "${_pw:--}"
_gb=$(pm_cat "$GPU/gpu_busy_percentage" | tr -d ' %')
case "$_gb" in ''|*[!0-9]*) _gb=0 ;; esac
kv gpu_busy "$_gb"
[ "$_tpmic" -ge 0 ] && kv t_pmic "$_tpmic" || kv t_pmic "-"
[ "$_socd" -ge 0 ] && kv socd_val "$_socd" || kv socd_val "-"
_hww=ok
if [ "${T_HOT_MAX:-0}" -ge 98000 ]; then _hww=thermal_wall
elif [ "$_bmv" -gt 0 ] && [ "$_bmv" -lt 3600 ]; then _hww=vbat_sag
elif pm_num "$_bpct" && [ "$_bpct" -lt 20 ] && { [ "$_bstat" = Charging ] || [ "$_bstat" = charging ]; }; then _hww=low_bat_chg
elif [ "$_socd" -ge 85 ]; then _hww=socd_high
fi
kv hw_warn "$_hww"
_board_t=""
if [ -r "$TM/board_sensor_temp" ]; then
    pm_get _bt "$TM/board_sensor_temp" && pm_range "$_bt" 1000 200000 && _board_t=$((_bt / 1000))
fi
kv t_board "${_board_t:--}"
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
done 2>/dev/null < /proc/meminfo
kv memfree "$MEMFREE"
kv memavail "$MEMAVAIL"
kv cmafree "$CMAFREE"

# ---- zones ----
kv zone_off "$ZD"
kv zone_owned "$ZOWN"
kv zone_on "$((ZTOT - ZD))"
kv zone_total "$ZTOT"

# ---- polling state keys ----

_tg=""; IFS= read -r _tg 2>/dev/null < "$PM_TARGET"
_b0=""; _b6=""
case "$_tg" in *" "*) _b0=${_tg%% *} _b6=${_tg#* } ;; esac
case $_b0 in ''|*[!0-9]*) _b0=$PM_CTX_A ;; esac
case $_b6 in ''|*[!0-9]*) _b6=$PM_CTX_B ;; esac
kv p_target       "$_b0 $_b6"
pm_get _mt "$PM_MIN_TARGET"; kv p_min_target "${_mt:--}"
_m0=${_mt%% *}; _m6=${_mt#* }
if [ "$_mt" != "$_m0" ] && pm_num "$_m0" && pm_num "$_m6"; then
    kv p_cpu_min0 "$_m0"
    kv p_cpu_min6 "$_m6"
elif [ -z "$_mt" ] && [ "$ZONES_KERNEL" = kernel ]; then
    kv p_cpu_min0 ""
    kv p_cpu_min6 ""
else
    kv p_cpu_min0 "$PM_CTX_MIN0"
    kv p_cpu_min6 "$PM_CTX_MIN6"
fi
_st=""; IFS= read -r _st 2>/dev/null < "$PM_STAGE"
kv p_stage        "${_st:--}"
_t=""
IFS= read -r _t 2>/dev/null < "$PM_DIR/.gpu";      kv p_gpu "${_t:--}"
if pm_get _floor "$PM_GPU_MINP" && pm_range "$_floor" 0 13; then
    kv p_gpu_minp "$_floor"
elif [ -z "$_floor" ] && { [ "$_pn" = 均衡 ] || [ "$_pn" = 省电 ]; }; then
    kv p_gpu_minp 12
else
    kv p_gpu_minp "$PM_CTX_GPU_MINP"
fi
_t=""; IFS= read -r _t 2>/dev/null < "$PM_DIR/.gov";  kv d_gov "${_t:--}"
_t=""; IFS= read -r _t 2>/dev/null < "$PM_DIR/.trip"; kv d_trip "${_t:--}"
_t=""; IFS= read -r _t 2>/dev/null < "$PM_DIR/.spoof"; kv d_spoof_tier "${_t:--}"
_rfr=""
IFS= read -r _rfr 2>/dev/null < "$PM_DIR/.refresh_cache"
_rfr_fresh=0
if [ -n "$_rfr" ]; then
    if [ "$MODE" = snapshot ]; then
        _rfr_fresh=1
    else
        _rfr_mt=$(_pm_mtime "$PM_DIR/.refresh_cache")
        _rfr_now=$(date +%s 2>/dev/null)
        if pm_num "$_rfr_mt" && pm_num "$_rfr_now" && [ $((_rfr_now - _rfr_mt)) -ge 0 ] && [ $((_rfr_now - _rfr_mt)) -lt 30 ]; then
            _rfr_fresh=1
        fi
    fi
fi
if [ "$_rfr_fresh" != 1 ]; then
    # Android returns literal "null" for an unset refresh rate. Cache that
    # result too, but never cache a failed binder command.
    if _rfr=$(pm_settings_get secure user_refresh_rate); then
        case "$_rfr" in
            null) echo null 2>/dev/null > "$PM_DIR/.refresh_cache" ;;
            *) pm_num "$_rfr" && echo "$_rfr" 2>/dev/null > "$PM_DIR/.refresh_cache" ;;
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
    pm_get _v /proc/sys/vm/min_free_kbytes;                 kv p_min_free   "$_v"
    pm_get _v /proc/sys/vm/extfrag_threshold;               kv p_extfrag    "$_v"
    pm_get _v /proc/sys/vm/compaction_proactiveness;        kv p_proact     "$_v"
    pm_get _v /sys/kernel/mm/lru_gen/min_ttl_ms;            kv p_min_ttl    "$_v"
    pm_get _v /sys/kernel/debug/sched/base_slice_ns;        kv p_slice      "$_v"
    pm_get _v /sys/kernel/debug/sched/migration_cost_ns;    kv p_mig        "$_v"
    pm_get _v /dev/cpuctl/top-app/cpu.uclamp.min;           kv p_uclamp_min "$_v"
    pm_get _v /dev/cpuctl/background/cpu.uclamp.max;        kv p_bg_max     "$_v"
    pm_get _v /proc/sys/kernel/sched_util_clamp_min_rt_default; kv p_rtdef  "$_v"
    pm_get _v /proc/sys/walt/input_boost/input_boost_ms;    kv p_boost_ms   "$_v"
    pm_get _v /proc/sys/walt/sched_ed_boost;                kv p_edboost    "$_v"
    pm_get _v "$GPU/idle_timer";                            kv p_gpu_idle   "$_v"
    pm_get _v "$GPU/ifpc";                                  kv p_gpu_ifpc   "$_v"
    pm_get _v "$BUS/DDR/soc:qcom,memlat:ddr:prime/min_freq"; kv p_ddr       "$_v"
    pm_get _v "$BUS/LLCC/soc:qcom,memlat:llcc:prime/min_freq"; kv p_llcc    "$_v"
    kv p_watchdog "$(pm_settings_get global watchdog_timeout_millis)"
    # ---- storage / zram / conflicts (full only) ----
    pm_storage_values
    kv zram_algo "$_zalgo"
    kv zram_orig_mb "$_zorig"
    kv zram_compr_mb "$_zcompr"
    kv zram_disk_mb "$_zdisk"
    kv zram_wb "$_zwb"
    kv ufs_life "$_ulife"
    kv ufs_eol "$_ueol"
    _cfn=0; _cfl=""
    while IFS='|' read -r _cid _reason; do
        [ -n "$_cid" ] || continue
        _cfn=$((_cfn + 1))
        if [ -z "$_cfl" ]; then _cfl="$_cid"; else _cfl="$_cfl,$_cid"; fi
    done <<PM_CONFLICTS
$(pm_scan_conflicts 2>/dev/null)
PM_CONFLICTS
    kv conflict_n "$_cfn"
    kv conflicts "$_cfl"
fi
