#!/system/bin/sh
# PianoMax - shared helpers
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.

# Derive PM_DIR by walking up until module.prop is found; honour pre-set PM_DIR.
if [ -n "${PM_DIR:-}" ] && [ -f "$PM_DIR/module.prop" ]; then :; else
PM_DIR=$(dirname "$0")
i=0
while [ $i -lt 4 ] && [ ! -f "$PM_DIR/module.prop" ]; do
    PM_DIR=$(dirname "$PM_DIR")
    i=$((i + 1))
done
PM_DIR=$(cd "$PM_DIR" 2>/dev/null && pwd) || PM_DIR=$(dirname "$0")
fi
PM_LOG=$PM_DIR/pianomax.log
PM_STATE=$PM_DIR/.state
PM_TARGET=$PM_DIR/.target
PM_STAGE=$PM_DIR/.stage
PM_TRIP=$PM_DIR/.trip
PM_GPU=$PM_DIR/.gpu
PM_BUS=$PM_DIR/.bus
PM_ZONES=$PM_DIR/.zones
PM_PROFILE=$PM_DIR/.profile
PM_OFF=/data/adb/modules/.pianomax_off

CFG=/sys/devices/system/cpu/cpufreq
TM=/sys/devices/virtual/thermal/thermal_message
GPU=/sys/class/kgsl/kgsl-3d0
BUS=/sys/devices/system/cpu/bus_dcvs

# ---- structured logging ----
# Line format: <ts> <L> <comp> <evt> <msg> [k=v ...]
# Levels: E=error W=warning N=notice I=info D=debug
PM_COMP=${PM_COMP:-core}
pm_logv() {
    _lvl=$1; shift
    _msg="$*"
    _evt=$(printf %s "${_msg%%[ :]*}" | tr -cd "a-z0-9A-Z_" | tr "A-Z" "a-z")
    [ -n "$_evt" ] || _evt=evt
    echo "$(date +%m-%d\ %H:%M:%S) $_lvl $PM_COMP $_evt $_msg" >> "$PM_LOG" 2>/dev/null
}
pm_log()  { PM_COMP=${PM_COMP:-core}; pm_logv I "$@"; }
pm_logw() { PM_COMP=${PM_COMP:-core}; pm_logv W "$@"; }
pm_loge() { PM_COMP=${PM_COMP:-core}; pm_logv E "$@"; }
pm_logn() { PM_COMP=${PM_COMP:-core}; pm_logv N "$@"; }
pm_logd() { PM_COMP=${PM_COMP:-core}; pm_logv D "$@"; }

PM_LOG_MAX=131072
PM_LOG_KEEP=1000
pm_log_trim() {
    [ -f "$PM_LOG" ] || return 0
    sz=$(wc -c < "$PM_LOG" 2>/dev/null)
    [ "${sz:-0}" -gt "$PM_LOG_MAX" ] || return 0
    tail -n "$PM_LOG_KEEP" "$PM_LOG" > "$PM_LOG.tmp" 2>/dev/null && mv "$PM_LOG.tmp" "$PM_LOG"
}

pm_cat() { cat "$1" 2>/dev/null; }

PM_FAILS=0
pm_wr() {
    [ -e "$1" ] || { PM_FAILS=$((PM_FAILS + 1)); pm_loge "wr_miss: node absent $1"; return 1; }
    if echo "$2" > "$1" 2>/dev/null; then return 0; fi
    PM_FAILS=$((PM_FAILS + 1)); pm_loge "wr_fail: kernel refused $1 value=$2"; return 1
}

# Output: "<manager>|<module_root>"
pm_detect_root() {
    m=unknown
    root=/data/adb/modules
    if [ -n "${KSU:-}" ] || [ -x /data/adb/ksud ]; then
        m=ksu
    elif [ -n "${APATCH:-}" ] || [ -x /data/adb/apd ]; then
        m=apatch
    elif [ -n "${MAGISK_VER_CODE:-}" ]; then
        m=magisk
    elif [ -x /data/adb/magisk/busybox ] || command -v magisk >/dev/null 2>&1; then
        m=magisk
    elif [ -d /sbin/.magisk ] || [ -d /debug_ramdisk ]; then
        m=magisk
    elif [ "$(id -u 2>/dev/null)" = "0" ]; then
        m=rootonly
    fi
    [ -d "$root" ] || root=unknown
    echo "$m|$root"
}

pm_num() { case "$1" in ''|*[!0-9]*) return 1;; *) return 0;; esac; }

_pm_mtime() { stat -c %Y "$1" 2>/dev/null; }

# Zero-fork builtin single-line read (not for multi-line files).
pm_get() {
    IFS= read -r "$1" < "$2" 2>/dev/null
}

# ---- zone classification ----
PM_SKIN_ZONES=" 57 58 59 60 63 64 65 66 67 68 "
PM_CPU_ZONES=" 1 2 3 4 5 6 7 8 9 10 11 12 13 14 "
PM_GPU_ZONES=" 23 24 25 26 27 28 29 30 "
PM_SPOOF_CORE_ZONES=" 1 2 3 4 5 6 7 8 9 10 11 12 13 14 \
16 17 18 19 20 21 23 24 25 26 27 28 29 30 "
PM_SPOOFABLE=" "

pm_build_zone_cache() {
    : > "$PM_DIR/.tz_types"
    : > "$PM_DIR/.tz_silicon"
    : > "$PM_DIR/.tz_compute"
    PM_SPOOFABLE=" "
    PM_SPOOF_CORE=" "
    _bz_silicon=" "
    _bz_compute=" "
    _bz_n=0
    while [ "$_bz_n" -le 99 ]; do
        _bz_dir="/sys/class/thermal/thermal_zone$_bz_n"
        if [ -d "$_bz_dir" ]; then
            t=""
            IFS= read -r t < "$_bz_dir/type" 2>/dev/null
            if pm_zone_spoofable "$_bz_n" "$t"; then
                cls=spoofable
                PM_SPOOFABLE="$PM_SPOOFABLE$_bz_n "
                _bz_compute="$_bz_compute$_bz_n "
                _bz_silicon="$_bz_silicon$_bz_n "
                case "$PM_SPOOF_CORE_ZONES" in
                    *" $_bz_n "*) PM_SPOOF_CORE="$PM_SPOOF_CORE$_bz_n " ;;
                esac
            else
                cls=-
                case "$PM_SKIN_ZONES" in
                    *" $_bz_n "*) ;;
                    *)
                        case "$t" in
                            pm8550*|pmih010x*) _bz_silicon="$_bz_silicon$_bz_n " ;;
                        esac ;;
                esac
            fi
            echo "$_bz_n $cls $t" >> "$PM_DIR/.tz_types"
        fi
        _bz_n=$((_bz_n + 1))
    done
    echo "$PM_SPOOFABLE" > "$PM_DIR/.tz_spoofable"
    echo "$PM_SPOOF_CORE" > "$PM_DIR/.tz_spoofable_core"
    if [ "$_bz_silicon" != " " ]; then
        PM_SILICON_ZONES="$_bz_silicon"
        echo "$PM_SILICON_ZONES" > "$PM_DIR/.tz_silicon"
    fi
    if [ "$_bz_compute" != " " ]; then
        PM_COMPUTE_ZONES="$_bz_compute"
        echo "$PM_COMPUTE_ZONES" > "$PM_DIR/.tz_compute"
    fi
}

# Re-verify every cached zone type so a ROM zone renumbering cannot slip through.
pm_zone_cache_ok() {
    [ -s "$PM_DIR/.tz_types" ] || return 1
    [ -s "$PM_DIR/.tz_silicon" ] || return 1
    [ -s "$PM_DIR/.tz_compute" ] || return 1
    _cz_n=0
    while IFS= read -r _cz_line; do
        [ -n "$_cz_line" ] || continue
        _cz_n=$((_cz_n + 1))
        _cz_id=${_cz_line%% *}
        _cz_rest=${_cz_line#* }
        _cz_ty=${_cz_rest#* }
        [ -n "$_cz_id" ] || return 1
        _cz_now=""
        IFS= read -r _cz_now < "/sys/class/thermal/thermal_zone$_cz_id/type" 2>/dev/null || return 1
        [ "$_cz_now" = "$_cz_ty" ] || return 1
    done < "$PM_DIR/.tz_types"
    [ "$_cz_n" -ge 3 ] || return 1
    IFS= read -r PM_SILICON_ZONES < "$PM_DIR/.tz_silicon" 2>/dev/null
    IFS= read -r PM_COMPUTE_ZONES < "$PM_DIR/.tz_compute" 2>/dev/null
    return 0
}

pm_zone_spoofable() {
    case "$PM_SKIN_ZONES" in
        *" $1 "*) return 1 ;;
    esac
    case "$2" in
        *bcl*|*batt*|*battery*|*charger*|*usb*|*ibat*|*vbat*|*wireless*|pm8550*|pmih010x*|quiet_therm|backlight_therm|conn_therm*|flash_therm|wifi_therm|display_therm|ambient*)
            return 1 ;;
    esac
    return 0
}

pm_cmdline_is() {
    tr '\000' ' ' < "/proc/$1/cmdline" 2>/dev/null | grep -q "$2"
}

# Reconstruct missing working state files from the active preset before applying.
pm_state_rebuild() {
    [ -f "$PM_TARGET" ] && return 0
    _rb=""
    IFS= read -r _rb < "$PM_PROFILE" 2>/dev/null
    case "$_rb" in
        省电) _rbk=powersave ;;
        均衡) _rbk=balanced ;;
        性能) _rbk=performance ;;
        *)    _rbk=extreme ;;
    esac
    _rbl=""
    [ -s "$PM_DIR/presets.txt" ] && \
        _rbl=$(grep "^$_rbk	" "$PM_DIR/presets.txt" 2>/dev/null | head -n 1)
    if [ -z "$_rbl" ]; then
        case "$_rbk" in
            powersave)   _rbl="powersave	省电	1555200	1958400	10	1353000	533000	90000	50000	kernel" ;;
            balanced)    _rbl="balanced	均衡	2400000	2841600	6	3187000	933000	100000	55000	module" ;;
            performance) _rbl="performance	性能	3072000	3513600	4	4224000	1066000	105000	62000	module" ;;
            *)           _rbl="extreme	极限	3532800	4320000	0	4761000	1211000	105000	75000	module" ;;
        esac
    fi
    set -- $(echo "$_rbl" | cut -f2-10)
    echo "$2 $3" > "$PM_TARGET"
    echo "$7 $8" > "$PM_TRIP"
    echo "$4" > "$PM_GPU"
    echo "$5 $6" > "$PM_BUS"
    echo "$9" > "$PM_ZONES"
    rm -f "$PM_DIR/.gov"
    pm_logn "state_rebuild: from preset $_rbk"
    return 0
}

PM_SILICON_ZONES=" 0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 \
22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 \
56 62 69 70 71 72 73 74 75 76 "
PM_COMPUTE_ZONES=" 0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 \
22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39 40 41 42 43 44 45 46 \
56 62 "

# Sets globals PM_TMAX (millidegrees) and PM_REAL (non-spoofed active count);
# callers must invoke directly without command substitution so globals persist.
PM_REAL=0
PM_TMAX=0
pm_temp_compute() {
    PM_TMAX=0
    PM_REAL=0
    for z in $PM_SILICON_ZONES; do
        IFS= read -r v < "/sys/class/thermal/thermal_zone$z/temp" 2>/dev/null || continue
        pm_num "$v" || continue
        case "$v" in
            0|25000) ;;
            *) PM_REAL=$((PM_REAL + 1)) ;;
        esac
        [ "$v" -gt "$PM_TMAX" ] && PM_TMAX=$v
    done
    return 0
}

# Quarter-family rotating sweep; sets PM_TROT without clobbering PM_REAL.
PM_ROT=0
PM_TROT=0
pm_temp_compute_rot() {
    PM_TROT=0
    i=0
    for z in $PM_SILICON_ZONES; do
        case $((i % 4)) in
            $PM_ROT) ;;
            *) i=$((i + 1)); continue ;;
        esac
        i=$((i + 1))
        v=""
        IFS= read -r v < "/sys/class/thermal/thermal_zone$z/temp" 2>/dev/null || continue
        pm_num "$v" || continue
        [ "$v" -gt "$PM_TROT" ] && PM_TROT=$v
    done
    PM_ROT=$(( (PM_ROT + 1) % 4 ))
    return 0
}

# Zero-fork reader for guard.sh's 1 Hz loop (sets PM_TSKIN).
PM_TSKIN=0
pm_temp_skin_var() {
    PM_TSKIN=0
    for _ts_z in $PM_SKIN_ZONES; do
        _ts_v=""
        IFS= read -r _ts_v < "/sys/class/thermal/thermal_zone$_ts_z/temp" 2>/dev/null || continue
        pm_num "$_ts_v" || continue
        [ "$_ts_v" -gt "$PM_TSKIN" ] && PM_TSKIN=$_ts_v
    done
    return 0
}
pm_temp_skin() {
    pm_temp_skin_var
    echo "$PM_TSKIN"
}

# Zero-fork reader for guard.sh's 1 Hz loop (sets PM_TRIPC / PM_TRIPS).
PM_TRIPC=105000
PM_TRIPS=60000
pm_trip_pair_vars() {
    PM_TRIPC=105000; PM_TRIPS=60000
    _tp_v=""
    IFS= read -r _tp_v < "$PM_TRIP" 2>/dev/null || _tp_v=""
    if [ -n "$_tp_v" ]; then
        _tp_x=${_tp_v%% *}
        _tp_y=${_tp_v#* }
        pm_num "$_tp_x" && PM_TRIPC=$_tp_x
        [ "$_tp_y" != "$_tp_v" ] && pm_num "$_tp_y" && PM_TRIPS=$_tp_y
    fi
    return 0
}
pm_trip_pair() {
    pm_trip_pair_vars
    echo "$PM_TRIPC $PM_TRIPS"
}
pm_trip_compute() { set -- $(pm_trip_pair); echo "$1"; }
pm_trip_skin()    { set -- $(pm_trip_pair); echo "$2"; }

pm_gpu_level() { v=$(pm_cat "$PM_GPU" | tr -d ' '); pm_num "$v" && echo "$v" || echo 0; }
pm_bus_ddr()   { v=$(pm_cat "$PM_BUS" | cut -d' ' -f1); pm_num "$v" && echo "$v" || echo 4761000; }
pm_bus_llcc()  { v=$(pm_cat "$PM_BUS" | cut -d' ' -f2); pm_num "$v" && echo "$v" || echo 1211000; }

pm_zones_kernel() {
    v=""
    IFS= read -r v < "$PM_ZONES" 2>/dev/null
    [ "$v" = "kernel" ] && echo yes || echo no
}
pm_profile_name() {
    v=""
    IFS= read -r v < "$PM_PROFILE" 2>/dev/null
    [ -n "$v" ] && echo "$v" || echo 极限
}

# Only cache scaling_available_frequencies when it still includes cpuinfo_max_freq.
PM_LADDER_VAL=""
pm_ladder_var() {
    _pl_dir=$1
    _pl_key=${_pl_dir##*/}
    _pl_cache="$PM_DIR/.ladder-$_pl_key"
    _pl_hw=""
    IFS= read -r _pl_hw < "$_pl_dir/cpuinfo_max_freq" 2>/dev/null
    _pl=""
    if [ -s "$_pl_cache" ]; then
        IFS= read -r _pl < "$_pl_cache" 2>/dev/null
        case " $_pl " in
            *" $_pl_hw "*) ;;
            *) _pl=""; rm -f "$_pl_cache" 2>/dev/null ;;
        esac
    fi
    if [ -z "$_pl" ]; then
        IFS= read -r _pl < "$_pl_dir/scaling_available_frequencies" 2>/dev/null
        case " $_pl " in
            *" $_pl_hw "*) echo "$_pl" > "$_pl_cache" 2>/dev/null ;;
        esac
    fi
    PM_LADDER_VAL="$_pl"
}
pm_ladder() {
    pm_ladder_var "$1"
    echo "$PM_LADDER_VAL"
}

# Zero-fork snapping for the 1 Hz guard loop; pm_step_down keeps the stdout API.
PM_STEP_VAL=0
pm_step_down_var() {
    _sd_dir=$1; _sd_t=$2; _sd_pct=$3
    _sd_want=$((_sd_t * _sd_pct / 100))
    _sd_best=0; _sd_bestd=999999999
    pm_ladder_var "$_sd_dir"
    set -- $PM_LADDER_VAL
    for _sd_f in "$@"; do
        _sd_d=$((_sd_f > _sd_want ? _sd_f - _sd_want : _sd_want - _sd_f))
        if [ "$_sd_d" -lt "$_sd_bestd" ]; then _sd_bestd=$_sd_d; _sd_best=$_sd_f; fi
    done
    if [ "$_sd_best" -gt 0 ]; then PM_STEP_VAL=$_sd_best; else PM_STEP_VAL=$_sd_t; fi
}
pm_step_down() {
    pm_step_down_var "$1" "$2" "$3"
    echo "$PM_STEP_VAL"
}

pm_stage0() { v=$(pm_cat "$PM_STAGE" | cut -d' ' -f1); pm_num "$v" && echo "$v"; }
pm_stage6() { v=$(pm_cat "$PM_STAGE" | cut -d' ' -f2); pm_num "$v" && echo "$v"; }
pm_base0()  { v=$(pm_cat "$PM_TARGET" | cut -d' ' -f1); pm_num "$v" && echo "$v" || echo 3532800; }
pm_base6()  { v=$(pm_cat "$PM_TARGET" | cut -d' ' -f2); pm_num "$v" && echo "$v" || echo 4320000; }

pm_target0() { v=$(pm_stage0); [ -n "$v" ] && echo "$v" || pm_base0; }
pm_target6() { v=$(pm_stage6); [ -n "$v" ] && echo "$v" || pm_base6; }

# Zero-fork hold resolvers for guard.sh (sets PM_HOLD0 / PM_HOLD6).
PM_HOLD0=3532800
PM_HOLD6=4320000
pm_hold_pair_vars() {
    _hp_s=""; _hp_t=""
    [ -f "$PM_STAGE" ] && IFS= read -r _hp_s < "$PM_STAGE" 2>/dev/null || _hp_s=""
    [ -f "$PM_TARGET" ] && IFS= read -r _hp_t < "$PM_TARGET" 2>/dev/null || _hp_t=""
    _hp_t0=3532800; _hp_t6=4320000
    case "$_hp_t" in *" "*)
        _hp_a=${_hp_t%% *}; _hp_b=${_hp_t#* }
        pm_num "$_hp_a" && _hp_t0=$_hp_a
        pm_num "$_hp_b" && _hp_t6=$_hp_b
    ;; esac
    case "$_hp_s" in *" "*)
        _hp_a=${_hp_s%% *}; _hp_b=${_hp_s#* }
        pm_num "$_hp_a" && _hp_t0=$_hp_a
        pm_num "$_hp_b" && _hp_t6=$_hp_b
    ;; esac
    pm_step_down_var "$CFG/policy0" "$_hp_t0" 100; PM_HOLD0=$PM_STEP_VAL
    pm_step_down_var "$CFG/policy6" "$_hp_t6" 100; PM_HOLD6=$PM_STEP_VAL
}

pm_hold0() { pm_step_down "$CFG/policy0" "$(pm_target0)" 100; }
pm_hold6() { pm_step_down "$CFG/policy6" "$(pm_target6)" 100; }

pm_guard_pid() {
    p=""
    IFS= read -r p < "$PM_DIR/.guard_lock/pid" 2>/dev/null
    if [ -n "$p" ] && [ -d "/proc/$p" ] && \
       grep -aq guard.sh "/proc/$p/cmdline" 2>/dev/null; then
        echo "$p"; return 0
    fi
    for p in /proc/[0-9]*; do
        grep -aq "$PM_DIR/guard.sh" "$p/cmdline" 2>/dev/null && { echo "${p##*/}"; return 0; }
    done
    return 1
}

pm_guard_up() {
    [ -f "$PM_DIR/disable" ] && return 1
    [ -f "$PM_OFF" ] && return 1
    return 0
}

pm_guard_start() {
    pm_guard_up || return 1
    gp=$(pm_guard_pid 2>/dev/null)
    if [ -n "$gp" ]; then
        lp=""
        IFS= read -r lp < "$PM_DIR/.guard_lock/pid" 2>/dev/null
        if [ -n "$lp" ] && [ "$lp" = "$gp" ] && [ -d "/proc/$lp" ]; then
            return 0
        fi
        [ -d "/proc/$gp" ] && kill -9 "$gp" 2>/dev/null
        rm -rf "$PM_DIR/.guard_lock" 2>/dev/null
        pm_logw "takeover: removed lockless instance $gp"
    fi
    PM_GUARD_APPLIED="${PM_GUARD_APPLIED:-0}" setsid sh "$PM_DIR/guard.sh" </dev/null >/dev/null 2>&1 &
    n=0
    while [ $n -lt 10 ]; do
        sleep 0.5 2>/dev/null || sleep 1
        gp=$(pm_guard_pid 2>/dev/null)
        if [ -n "$gp" ]; then pm_logn "guard_start: ok pid=$gp"; return 0; fi
        n=$((n + 1))
    done
    pm_loge "guard_start: FAILED"
    return 1
}

pm_guard_stop() {
    for p in /proc/[0-9]*; do
        grep -aq "$PM_DIR/guard.sh" "$p/cmdline" 2>/dev/null && kill "${p##*/}" 2>/dev/null
    done
    sleep 1
    lp=""
    IFS= read -r lp < "$PM_DIR/.guard_lock/pid" 2>/dev/null
    if [ -n "$lp" ] && [ -d "/proc/$lp" ] && \
       grep -aq guard.sh "/proc/$lp/cmdline" 2>/dev/null; then
        :
    else
        rm -rf "$PM_DIR/.guard_lock" 2>/dev/null
    fi
}