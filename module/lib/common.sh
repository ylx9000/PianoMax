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
PM_MIN_TARGET=$PM_DIR/.min_target
PM_STAGE=$PM_DIR/.stage
PM_TRIP=$PM_DIR/.trip
PM_GPU=$PM_DIR/.gpu
PM_GPU_MINP=$PM_DIR/.gpu_minp
PM_BUS=$PM_DIR/.bus
PM_ZONES=$PM_DIR/.zones
PM_PROFILE=$PM_DIR/.profile
PM_NOLIMIT=$PM_DIR/.nolimit
PM_JOYOSE=$PM_DIR/.joyose
PM_CPUIDLE=$PM_DIR/.cpuidle
PM_UPMIG=$PM_DIR/.upmigrate
PM_OFF=/data/adb/modules/.pianomax_off
PM_PERSIST=/data/adb/.pianomax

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
    case "$_msg" in
        "$_evt: "*) _msg=${_msg#"$_evt: "} ;;
        "$_evt:"*)  _msg=${_msg#"$_evt:"} ;;
        "$_evt "*)  _msg=${_msg#"$_evt "} ;;
    esac
    echo "$(date +%m-%d\ %H:%M:%S) $_lvl $PM_COMP $_evt $_msg" >> "$PM_LOG" 2>/dev/null
}
pm_log()  { PM_COMP=${PM_COMP:-core}; pm_logv I "$@"; }
pm_logw() { PM_COMP=${PM_COMP:-core}; pm_logv W "$@"; }
pm_loge() { PM_COMP=${PM_COMP:-core}; pm_logv E "$@"; }
pm_logn() { PM_COMP=${PM_COMP:-core}; pm_logv N "$@"; }
pm_logd() { PM_COMP=${PM_COMP:-core}; pm_logv D "$@"; }

PM_LOG_MAX=262144
PM_LOG_KEEP=1800
pm_log_trim() {
    [ -f "$PM_LOG" ] || return 0
    sz=$(wc -c 2>/dev/null < "$PM_LOG")
    [ "${sz:-0}" -gt "$PM_LOG_MAX" ] || return 0
    tail -n "$PM_LOG_KEEP" "$PM_LOG" > "$PM_LOG.tmp" 2>/dev/null && mv "$PM_LOG.tmp" "$PM_LOG"
}

pm_cat() { cat "$1" 2>/dev/null; }

PM_FAILS=0
PM_SKIPS=0
pm_wr() {
    [ -e "$1" ] || { PM_FAILS=$((PM_FAILS + 1)); pm_loge "wr_miss: node absent $1"; return 1; }
    if pm_remember "$1" && echo "$2" > "$1" 2>/dev/null; then return 0; fi
    PM_FAILS=$((PM_FAILS + 1)); pm_loge "wr_fail: kernel refused $1 value=$2"; return 1
}

pm_wr_opt() {
    [ -e "$1" ] || { PM_SKIPS=$((PM_SKIPS + 1)); return 0; }
    _pm_had=0
    [ -s "$PM_SAVED/${1#/}" ] && _pm_had=1
    if pm_remember "$1" && echo "$2" > "$1" 2>/dev/null; then return 0; fi
    [ "$_pm_had" = 1 ] || rm -f "$PM_SAVED/${1#/}"
    PM_SKIPS=$((PM_SKIPS + 1))
    pm_logd "wr_opt: skipped $1 value=$2"
    return 0
}

pm_pin_opt() {
    # Sysctl permissions can be kernel-owned. Snapshot the value only,
    # without trying to pin the mode or forcing a read-only node writable.
    case "$1" in /proc/sys/*) pm_wr_opt "$1" "$2"; return $? ;; esac
    [ -e "$1" ] || { PM_SKIPS=$((PM_SKIPS + 1)); return 0; }
    _pm_had=0; [ -s "$PM_SAVED/${1#/}" ] && _pm_had=1
    _pm_mf="$PM_SAVED/modes/${1#/}"
    _pm_hadm=0; [ -s "$_pm_mf" ] && _pm_hadm=1
    _pm_m=""
    pm_remember "$1" || { PM_SKIPS=$((PM_SKIPS + 1)); return 0; }
    if [ "$_pm_hadm" = 0 ]; then
        _pm_m=$(stat -c %a "$1" 2>/dev/null)
        if ! { pm_num "$_pm_m" && mkdir -p "${_pm_mf%/*}" && pm_atomic "$_pm_mf" "$_pm_m"; }; then
            [ "$_pm_had" = 1 ] || rm -f "$PM_SAVED/${1#/}"
            PM_SKIPS=$((PM_SKIPS+1))
            pm_logw "pin_opt: no permission snapshot for $1"
            return 0
        fi
    fi
    chmod 644 "$1" 2>/dev/null || true
    if echo "$2" > "$1" 2>/dev/null; then
        chmod 444 "$1" 2>/dev/null || true
        return 0
    fi
    if [ "$_pm_hadm" = 0 ]; then
        pm_num "$_pm_m" && chmod "$_pm_m" "$1" 2>/dev/null || true
        rm -f "$_pm_mf"
    fi
    [ "$_pm_had" = 1 ] || rm -f "$PM_SAVED/${1#/}"
    PM_SKIPS=$((PM_SKIPS + 1))
    pm_logd "pin_opt: skipped $1 value=$2"
    return 0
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
    IFS= read -r "$1" 2>/dev/null < "$2" || {
        read -r "$1" <<EOF

EOF
        return 1
    }
}

. "$PM_DIR/lib/safety.sh"

# Reconstruct missing working state files from the active preset before applying.
pm_state_rebuild() {
    if [ "$1" != balanced ] && [ -s "$PM_TARGET" ] && [ -s "$PM_TRIP" ] && [ -s "$PM_GPU" ] &&
       [ -s "$PM_BUS" ] && [ -s "$PM_ZONES" ] && [ -s "$PM_PROFILE" ] &&
       [ ! -f "$PM_DIR/.config_pending" ]; then
        pm_config_valid && return 0
    fi
    _rb=""
    IFS= read -r _rb 2>/dev/null < "$PM_PROFILE"
    if [ "$1" = balanced ] || [ -f "$PM_DIR/.config_pending" ]; then _rb=均衡; fi
    case "$_rb" in
        省电) _rbk=powersave ;;
        均衡) _rbk=balanced ;;
        性能) _rbk=performance ;;
        极限) _rbk=extreme ;;
        狂暴) _rbk=overdrive ;;
        *) _rbk=balanced ;;
    esac
    _rbl=""
    [ -s "$PM_DIR/presets.txt" ] && \
        _rbl=$(grep "^$_rbk	" "$PM_DIR/presets.txt" 2>/dev/null | head -n 1)
    [ -n "$_rbl" ] || return 1
    set -- $_rbl
    shift
    if [ "$_rbk" = overdrive ] && [ "$(pm_cat "$PM_ZONES")" = kernel ]; then
        set -- "$1" "$2" "$3" "$4" "$5" "$6" "$7" "$8" kernel
    fi
    pm_save_profile "$@" || return 1
    if [ "$_rbk" = overdrive ]; then
        [ "$(pm_cat "$PM_NOLIMIT")" = 0 ] || pm_atomic "$PM_NOLIMIT" 1 || return 1
        pm_atomic "$PM_CPUIDLE" 1
        pm_atomic "$PM_JOYOSE" 1
        pm_atomic "$PM_MIN_TARGET" "$2 $3"
        pm_atomic "$PM_GPU_MINP" 0
    elif [ "$_rbk" = extreme ]; then
        rm -f "$PM_NOLIMIT" "$PM_CPUIDLE" "$PM_JOYOSE"
        pm_atomic "$PM_MIN_TARGET" "2400000 2841600"
        pm_atomic "$PM_GPU_MINP" 3
    elif [ "$_rbk" = performance ]; then
        rm -f "$PM_NOLIMIT" "$PM_CPUIDLE" "$PM_JOYOSE"
        pm_atomic "$PM_MIN_TARGET" "1555200 1958400"
        pm_atomic "$PM_GPU_MINP" 6
    else
        rm -f "$PM_NOLIMIT" "$PM_CPUIDLE" "$PM_JOYOSE" "$PM_MIN_TARGET" "$PM_GPU_MINP"
    fi
    rm -f "$PM_DIR/.gov"
    pm_logn "state_rebuild: from preset $_rbk"
    return 0
}

# Zero-fork reader for guard.sh's 1 Hz loop (sets PM_TRIPC / PM_TRIPS).
PM_TRIPC=105000
PM_TRIPS=60000
pm_trip_pair_vars() {
    PM_TRIPC=105000; PM_TRIPS=60000
    _tp_v=""
    IFS= read -r _tp_v 2>/dev/null < "$PM_TRIP" || _tp_v=""
    if [ -n "$_tp_v" ]; then
        _tp_x=${_tp_v%% *}
        _tp_y=${_tp_v#* }
        if pm_valid_trips "$_tp_x" "$_tp_y"; then
            PM_TRIPC=$_tp_x
            PM_TRIPS=$_tp_y
        fi
    fi
    return 0
}
pm_trip_pair() {
    pm_trip_pair_vars
    echo "$PM_TRIPC $PM_TRIPS"
}
pm_trip_compute() { set -- $(pm_trip_pair); echo "$1"; }
pm_trip_skin()    { set -- $(pm_trip_pair); echo "$2"; }

# Called before the first apply or when an optional state file is absent.
pm_preset_field() {
    grep "^$(pm_preset_key)	" "$PM_DIR/presets.txt" | head -n 1 | cut -f"$1"
}
pm_gpu_level() { v=$(pm_cat "$PM_GPU" | tr -d ' '); pm_num "$v" && echo "$v" || pm_preset_field 5; }
pm_gpu_minp() {
    v=$(pm_cat "$PM_GPU_MINP" | tr -d ' ')
    if pm_num "$v" && [ "$v" -ge 0 ] && [ "$v" -le 13 ]; then
        echo "$v"
        return 0
    fi
    case "$(pm_preset_key)" in
        overdrive)   echo 0 ;;
        extreme)     echo 3 ;;
        performance) echo 6 ;;
        *)           echo 12 ;;
    esac
}
pm_bus_ddr()   { v=$(pm_cat "$PM_BUS" | cut -d' ' -f1); pm_num "$v" && echo "$v" || pm_preset_field 6; }
pm_bus_llcc()  { v=$(pm_cat "$PM_BUS" | cut -d' ' -f2); pm_num "$v" && echo "$v" || pm_preset_field 7; }

pm_zones_kernel() {
    v=""
    IFS= read -r v 2>/dev/null < "$PM_ZONES"
    [ "$v" = module ] && pm_rom_supported && echo no || echo yes
}
pm_profile_name() {
    v=""
    IFS= read -r v 2>/dev/null < "$PM_PROFILE"
    [ -n "$v" ] && echo "$v" || echo 均衡
}

# Only cache scaling_available_frequencies when it still includes cpuinfo_max_freq.
PM_LADDER_VAL=""
pm_ladder_var() {
    _pl_dir=$1
    _pl_key=${_pl_dir##*/}
    _pl_cache="$PM_DIR/.ladder-$_pl_key"
    _pl_hw=""
    IFS= read -r _pl_hw 2>/dev/null < "$_pl_dir/cpuinfo_max_freq"
    _pl=""
    if [ -s "$_pl_cache" ]; then
        IFS= read -r _pl 2>/dev/null < "$_pl_cache"
        case " $_pl " in
            *" $_pl_hw "*) ;;
            *) _pl=""; rm -f "$_pl_cache" 2>/dev/null ;;
        esac
    fi
    if [ -z "$_pl" ]; then
        IFS= read -r _pl 2>/dev/null < "$_pl_dir/scaling_available_frequencies"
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
        pm_num "$_sd_f" || continue
        if [ "$_sd_pct" -lt 100 ] && [ "$_sd_f" -gt "$_sd_want" ]; then continue; fi
        _sd_d=$((_sd_f > _sd_want ? _sd_f - _sd_want : _sd_want - _sd_f))
        if [ "$_sd_d" -lt "$_sd_bestd" ]; then _sd_bestd=$_sd_d; _sd_best=$_sd_f; fi
    done
    if [ "$_sd_best" -gt 0 ]; then PM_STEP_VAL=$_sd_best
    elif [ "$_sd_pct" -lt 100 ]; then PM_STEP_VAL=0; return 1
    else PM_STEP_VAL=$_sd_t; fi
}
pm_step_down() {
    pm_step_down_var "$1" "$2" "$3" || return 1
    echo "$PM_STEP_VAL"
}

pm_stage0() { v=$(pm_cat "$PM_STAGE" | cut -d' ' -f1); pm_num "$v" && echo "$v"; }
pm_stage6() { v=$(pm_cat "$PM_STAGE" | cut -d' ' -f2); pm_num "$v" && echo "$v"; }
pm_base0()  { v=$(pm_cat "$PM_TARGET" | cut -d' ' -f1); pm_num "$v" && echo "$v" || pm_preset_field 3; }
pm_base6()  { v=$(pm_cat "$PM_TARGET" | cut -d' ' -f2); pm_num "$v" && echo "$v" || pm_preset_field 4; }

pm_target0() { v=$(pm_stage0); [ -n "$v" ] && echo "$v" || pm_base0; }
pm_target6() { v=$(pm_stage6); [ -n "$v" ] && echo "$v" || pm_base6; }

pm_min0() {
    v=$(pm_cat "$PM_MIN_TARGET" | cut -d' ' -f1)
    if pm_num "$v"; then echo "$v"; return 0; fi
    [ "$(pm_zones_kernel)" = no ] || return 0
    case "$(pm_preset_key)" in
        overdrive)   pm_base0 ;;
        extreme)     echo 2400000 ;;
        performance) echo 1555200 ;;
    esac
}
pm_min6() {
    v=$(pm_cat "$PM_MIN_TARGET" | cut -d' ' -f2)
    if pm_num "$v"; then echo "$v"; return 0; fi
    [ "$(pm_zones_kernel)" = no ] || return 0
    case "$(pm_preset_key)" in
        overdrive)   pm_base6 ;;
        extreme)     echo 2841600 ;;
        performance) echo 1958400 ;;
    esac
}

pm_guard_pid() {
    p=""
    pm_get p "$PM_DIR/.guard_lock/pid" || return 1
    pm_num "$p" && [ -d "/proc/$p" ] &&
        tr '\000' '\n' 2>/dev/null < "/proc/$p/cmdline" | grep -Fxq "$PM_DIR/guard.sh" || return 1
    echo "$p"
}

pm_heartbeat_fresh() {
    pm_now && pm_get _beat "$PM_DIR/.heartbeat" &&
        pm_num "$_beat" && [ "$PM_NOW" -ge "$_beat" ] && [ $((PM_NOW-_beat)) -le 15 ]
}
pm_guard_healthy() {
    pm_guard_pid >/dev/null && pm_heartbeat_fresh
}

pm_guard_up() {
    [ -f "$PM_DIR/remove" ] && return 1
    [ -f "$PM_DIR/disable" ] && return 1
    [ -f "$PM_OFF" ] && return 1
    return 0
}

pm_guard_start() {
    pm_guard_up || return 1
    if pm_guard_pid >/dev/null 2>&1; then
        pm_guard_healthy && return 0
        pm_guard_stop || return 1
    fi
    setsid sh "$PM_DIR/guard.sh" </dev/null >/dev/null 2>&1 &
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
    gp=$(pm_guard_pid) || return 0
    kill "$gp" 2>/dev/null
    n=0
    while [ "$(pm_guard_pid)" = "$gp" ]; do
        [ "$n" -lt 10 ] || return 1
        sleep 0.5
        n=$((n+1))
    done
}

# Read-only scan of other active KernelSU/Magisk modules touching thermal or CPU/GPU ceilings.
pm_scan_conflicts() {
    _sc_root=/data/adb/modules
    [ -d "$_sc_root" ] || return 0
    for _md in "$_sc_root"/*; do
        [ -d "$_md" ] || continue
        _mid=${_md##*/}
        [ "$_mid" = "pianomax" ] && continue
        [ -f "$_md/disable" ] || [ -f "$_md/remove" ] && continue
        _reason=""
        for _sub in "$_md/system" "$_md/vendor" "$_md/odm"; do
            [ -d "$_sub" ] || continue
            _hit=$(find "$_sub" -type f \( -name '*thermal*' -o -name 'perfboostsconfig.xml' \) 2>/dev/null | head -n 1)
            if [ -n "$_hit" ]; then
                case "$_hit" in
                    *perfboostsconfig.xml) _reason="perfboostsconfig.xml" ;;
                    *) _reason="thermal override" ;;
                esac
                break
            fi
        done
        if [ -z "$_reason" ]; then
            for _sh in "$_md"/service.sh "$_md"/post-fs-data.sh; do
                [ -f "$_sh" ] || continue
                if grep -Eq 'mi_thermald|scaling_max_freq|max_pwrlevel' "$_sh" 2>/dev/null; then
                    _reason="tuning script"
                    break
                fi
            done
        fi
        [ -n "$_reason" ] && echo "$_mid|$_reason"
    done
    return 0
}

# Read-only UFS wear estimation helper; outputs "<life_pct>|<eol_pct>".
pm_ufs_health() {
    _est=""
    _eol=""
    _hdir=/sys/devices/platform/soc/1d84000.ufshc/health_descriptor
    _dump=/sys/devices/virtual/mi_memory/mi_memory_device/ufshcd0/dump_health_desc
    if [ -r "$_hdir/life_time_estimation_a" ]; then
        _est=$(pm_cat "$_hdir/life_time_estimation_a" | tr -d ' \t\r\n')
    fi
    if [ -r "$_hdir/eol_info" ]; then
        _eol=$(pm_cat "$_hdir/eol_info" | tr -d ' \t\r\n')
    fi
    if { [ -z "$_est" ] || [ -z "$_eol" ]; } && [ -r "$_dump" ]; then
        [ -z "$_est" ] && _est=$(grep -m1 'bDeviceLifeTimeEstA' "$_dump" 2>/dev/null | sed 's/.*=[[:space:]]*//' | tr -d ' \t\r\n')
        [ -z "$_eol" ] && _eol=$(grep -m1 'bPreEOLInfo' "$_dump" 2>/dev/null | sed 's/.*=[[:space:]]*//' | tr -d ' \t\r\n')
    fi
    case "$(printf '%s' "$_est" | tr 'A-F' 'a-f')" in
        0x01|0x1) _life="0%-10%" ;;
        0x02|0x2) _life="10%-20%" ;;
        0x03|0x3) _life="20%-30%" ;;
        0x04|0x4) _life="30%-40%" ;;
        0x05|0x5) _life="40%-50%" ;;
        0x06|0x6) _life="50%-60%" ;;
        0x07|0x7) _life="60%-70%" ;;
        0x08|0x8) _life="70%-80%" ;;
        0x09|0x9) _life="80%-90%" ;;
        0x0a|0xa) _life="90%-100%" ;;
        0x0b|0xb) _life=">100%" ;;
        *)        _life="-" ;;
    esac
    case "$(printf '%s' "$_eol" | tr 'A-F' 'a-f')" in
        0x01|0x1) _eols="<80%" ;;
        0x02|0x2) _eols="~80%" ;;
        0x03|0x3) _eols=">90%" ;;
        *)        _eols="-" ;;
    esac
    echo "$_life|$_eols"
}

pm_gpu_allowed() {
    _tp=$(pm_cat "$GPU/thermal_pwrlevel")
    pm_range "$_tp" 0 13 && [ "$1" -ge "$_tp" ]
}
