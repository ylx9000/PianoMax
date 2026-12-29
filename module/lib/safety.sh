#!/system/bin/sh
# PianoMax • Copyright (C) 2026 ylx9000 • PolyForm Noncommercial 1.0.0
# Shared by the CLI, guard and WebUI. Never write through an unknown zone.
PM_DEV_CACHE=""
pm_device_matches() {
    [ -n "$PM_DEV_CACHE" ] || PM_DEV_CACHE=$(getprop ro.product.device)
    [ "$PM_DEV_CACHE" = piano ]
}
pm_rom_supported() {
    pm_device_matches && [ -d /data/vendor/thermal/config ]
}

pm_atomic() {
    printf '%s\n' "$2" > "$1.tmp.$$" && mv -f "$1.tmp.$$" "$1"
}

pm_owner_live() {
    pm_num "$1" && [ -d "/proc/$1" ] || return 1
    # Unknown stat format is not proof that a living writer is gone.
    if IFS= read -r _ps 2>/dev/null < "/proc/$1/stat"; then
        case "${_ps##*) }" in Z\ *|X\ *) return 1 ;; esac
    fi
    return 0
}
pm_writer_active() {
    _active_pid=$(readlink "$PM_DIR/.writer" 2>/dev/null) || return 1
    pm_owner_live "$_active_pid"
}
pm_lock() {
    # Nested commands run synchronously under the original writer.
    _owner=$(readlink "$PM_DIR/.writer" 2>/dev/null)
    if [ -n "$_owner" ]; then
        if pm_owner_live "$_owner"; then
            [ "$_owner" = "$PM_WRITER" ]
            return $?
        fi
        if ! mkdir "$PM_DIR/.lock_gc" 2>/dev/null; then
            _gc_mt=$(_pm_mtime "$PM_DIR/.lock_gc")
            _gc_now=$(date +%s 2>/dev/null)
            if pm_num "$_gc_mt" && pm_num "$_gc_now" && [ $((_gc_now - _gc_mt)) -gt 5 ]; then
                rmdir "$PM_DIR/.lock_gc" 2>/dev/null || true
            fi
            mkdir "$PM_DIR/.lock_gc" 2>/dev/null || return 1
        fi
        if [ "$(readlink "$PM_DIR/.writer" 2>/dev/null)" = "$_owner" ] && ! pm_owner_live "$_owner"; then
            rm -f "$PM_DIR/.writer"
        fi
        rmdir "$PM_DIR/.lock_gc" 2>/dev/null || return 1
    fi
    ln -s "$$" "$PM_DIR/.writer" 2>/dev/null || return 1
    PM_WRITER=$$
    export PM_WRITER
}
pm_unlock() {
    [ "$PM_WRITER" = "$$" ] || return 0
    [ "$(readlink "$PM_DIR/.writer")" = "$$" ] && rm -f "$PM_DIR/.writer"
    unset PM_WRITER
}
pm_enter() {
    [ "$(getprop ro.product.device)" = piano ] || { echo err:unsupported_device; exit 2; }
    if ! pm_lock; then
        # A guard starting up can hold the lock for a few milliseconds.
        # Never borrow an unrelated writer's lock, even after a timeout.
        _lk_tries=0; _lk_ok=0
        case "$1" in
            restore) _lk_limit=20; _lk_delay=0.5 ;;
            profile|set|start) _lk_limit=12; _lk_delay=0.05 ;;
            *) _lk_limit=0 ;;
        esac
        while [ "$_lk_tries" -lt "$_lk_limit" ]; do
            sleep "$_lk_delay" 2>/dev/null || break
            if pm_lock; then _lk_ok=1; break; fi
            _lk_tries=$((_lk_tries + 1))
        done
        if [ "$_lk_ok" != 1 ]; then
            command -v pm_logw >/dev/null 2>&1 && pm_logw "lock_busy: caller=$1 owner=$(readlink "$PM_DIR/.writer" 2>/dev/null)"
            echo err:busy
            exit 2
        fi
    fi
    trap 'command -v pm_policy_batch_end >/dev/null 2>&1 && pm_policy_batch_end; pm_unlock' EXIT
    if [ "$1" != restore ]; then
        [ ! -f "$PM_DIR/disable" ] && [ ! -f "$PM_DIR/remove" ] || { echo err:disabled; exit 2; }
        [ "$1" = start ] && return 0
        _pm_tgt=${2:-}
        if [ "$_pm_tgt" = powersave ] || [ "$_pm_tgt" = balanced ]; then
            [ ! -f "$PM_DIR/.applying" ] && [ ! -f "$PM_DIR/.ota_detected" ] || { echo err:restore_failed; exit 2; }
        else
            [ ! -f "$PM_DIR/.restore_pending" ] && [ ! -f "$PM_DIR/.applying" ] && [ ! -f "$PM_DIR/.ota_detected" ] || { echo err:restore_failed; exit 2; }
            [ ! -f "$PM_STAGE" ] && [ ! -f "$PM_DIR/.tripped" ] || { echo err:cooling; exit 2; }
        fi
    fi
}
pm_range() {
    pm_num "$1" && [ "$1" -ge "$2" ] && [ "$1" -le "$3" ]
}
pm_valid_trips() {
    # The shell interprets a leading zero as octal in arithmetic contexts.
    case "$1:$2" in 0*|*:0*) return 1 ;; esac
    pm_range "$1" 85000 120000 && pm_range "$2" 45000 90000
}
pm_config_valid() {
    pm_get _name "$PM_PROFILE" || return 1
    case "$_name" in 省电|均衡|性能|极限|狂暴) ;; *) return 1 ;; esac
    pm_get _kind "$PM_ZONES" || return 1
    case "$_kind" in module|kernel) ;; *) return 1 ;; esac
    read -r _a _b _extra < "$PM_TARGET" && [ -z "$_extra" ] &&
        pm_range "$_a" 556800 3532800 && pm_range "$_b" 1017600 4320000 || return 1
    read -r _a _b _extra < "$PM_TRIP" && [ -z "$_extra" ] &&
        pm_valid_trips "$_a" "$_b" || return 1
    read -r _a _b _extra < "$PM_BUS" && [ -z "$_extra" ] &&
        pm_range "$_a" 547000 4761000 && pm_range "$_b" 350000 1211000 || return 1
    pm_get _lvl "$PM_GPU" && pm_range "$_lvl" 0 12
}
pm_save_profile() {
    [ "$#" -eq 9 ] || return 1
    touch "$PM_DIR/.config_pending" &&
        pm_atomic "$PM_TARGET" "$2 $3" && pm_atomic "$PM_TRIP" "$7 $8" &&
        pm_atomic "$PM_GPU" "$4" && pm_atomic "$PM_BUS" "$5 $6" &&
        pm_atomic "$PM_ZONES" "$9" && pm_atomic "$PM_PROFILE" "$1" &&
        pm_config_valid && rm -f "$PM_DIR/.config_pending"
}
pm_preset_key_var() {
    _pk_n=""
    IFS= read -r _pk_n 2>/dev/null < "$PM_PROFILE"
    case "$_pk_n" in
        省电) PM_CTX_KEY=powersave ;;
        性能) PM_CTX_KEY=performance ;;
        极限) PM_CTX_KEY=extreme ;;
        狂暴) PM_CTX_KEY=overdrive ;;
        *)    PM_CTX_KEY=balanced ;;
    esac
}
pm_zones_kernel_var() {
    _zk_v=""
    IFS= read -r _zk_v 2>/dev/null < "$PM_ZONES"
    if [ "$_zk_v" = module ] && pm_rom_supported; then
        PM_CTX_ZONES_KERNEL=no
    else
        PM_CTX_ZONES_KERNEL=yes
    fi
}
pm_preset_key() {
    case "$(pm_profile_name)" in
        省电) echo powersave ;; 性能) echo performance ;; 极限) echo extreme ;; 狂暴) echo overdrive ;; *) echo balanced ;;
    esac
}

PM_SKIN_ZONES=" 57 58 59 60 63 64 65 66 67 68 "
PM_CPU_ZONES=" 1 2 3 4 5 6 7 8 9 10 11 12 13 14 "
PM_GPU_ZONES=" 23 24 25 26 27 28 29 30 "
pm_zone_is_cpu() {
    case "$1" in
        cpu-[0-9]*|cpuss-*|cpu[0-9]|cpu[0-9]-[0-9]*|cpu[0-9]-usr) return 0 ;;
    esac
    return 1
}
pm_zone_is_gpu() {
    case "$1" in
        gpuss-*|fgpuss-*|gpu|gpu[0-9]|gpu-[0-9]*|gpu-usr) return 0 ;;
    esac
    return 1
}
pm_zone_is_skin() {
    case "$1" in
        ""|*batt*|cpu_therm|flash_therm|*bcl*|pm8550*|pmih010x*|pm8010*|pmd802x*|pmr735d*) return 1 ;;
        quiet_therm|wifi_therm|display_therm|backlight_therm|charger_therm|charger1_therm|conn_therm|conn_therm2|xo-therm|shell_front|shell_back|shell_frame|skin*|board*) return 0 ;;
    esac
    return 1
}
pm_zone_is_protected_hw() {
    case "$1" in
        ""|*batt*|*charg*|*usb*|*bcl*|*ibat*|*vbat*|*wireless*|*unknown*|pm8550*|pmih010x*|pm8010*|pmd802x*|pmr735d*) return 0 ;;
    esac
    return 1
}
pm_zone_is_od_extra() {
    case "$PM_SKIN_ZONES" in *" $1 "*) return 1 ;; esac
    pm_zone_is_skin "$2" && return 1
    pm_zone_is_protected_hw "$2" && return 1
    case "$2" in
        ddr|ddr-*|camera-0|camera-1|video|socd|cdsp|adsp|nsphvx-*|nsphmx-*) return 0 ;;
    esac
    return 1
}
pm_zone_spoofable() {
    case "$2" in ddr|ddr-*) return 1 ;; esac
    case "$PM_SKIN_ZONES" in *" $1 "*) return 1 ;; esac
    pm_zone_is_skin "$2" && return 1
    if pm_zone_is_cpu "$2" || pm_zone_is_gpu "$2"; then return 0; fi
    # Camera/video/DSP and socd stay under the stock governor.
    # No emulation or mode changes on sensors outside the silicon guard.
    return 1
}

# Rebuild in memory using real SM8750P (sunp) sensor names with numeric fallback.
pm_build_zone_cache() {
    if [ "${1:-}" != "--force" ] && [ -n "${PM_SILICON_ZONES:-}" ] && [ "$PM_SILICON_ZONES" != " " ]; then
        return 0
    fi
    PM_SILICON_ZONES=" "; PM_SILICON_NAMED=" "; PM_SILICON_FALLBACK=" "
    PM_ALL_CPU=" "; PM_ALL_GPU=" "; PM_DDR_ZONES=" "
    PM_COMPUTE_ZONES=" "; PM_OD_EXTRA_ZONES=" "; PM_OD_SPOOFABLE=" "; PM_SPOOF_CORE=" "
    PM_SPOOFABLE=" "; PM_PRIMARY_CPU=" "; PM_PRIMARY_GPU=" "; PM_PRIMARY=" "
    PM_SKIN_NAMED=" "; PM_SKIN_FALLBACK=" "; PM_SKIN_READ=" "
    _pc0=0; _pc1=0; _pcs=0; _pco=0; _pgpu=0
    _tz_ids=""
    for _zd in /sys/class/thermal/thermal_zone*; do
        [ -d "$_zd" ] || continue
        _idn=${_zd##*zone}
        pm_num "$_idn" || continue
        _tz_ids="$_tz_ids$_idn
"
    done
    _tz_sorted=$(printf '%s' "$_tz_ids" | sort -n)
    for _idn in $_tz_sorted; do
        _zd="/sys/class/thermal/thermal_zone$_idn"
        [ -d "$_zd" ] || continue
        pm_get _typ "$_zd/type" || continue
        if pm_zone_is_skin "$_typ"; then
            PM_SKIN_NAMED="$PM_SKIN_NAMED$_idn "
            continue
        fi
        case "$_typ" in
            ddr|ddr-*)
                PM_DDR_ZONES="$PM_DDR_ZONES$_idn "
                if pm_zone_is_od_extra "$_idn" "$_typ"; then
                    PM_OD_EXTRA_ZONES="$PM_OD_EXTRA_ZONES$_idn "
                fi
                continue ;;
        esac
        if pm_zone_spoofable "$_idn" "$_typ"; then
            PM_COMPUTE_ZONES="$PM_COMPUTE_ZONES$_idn "
            if pm_zone_is_cpu "$_typ"; then
                PM_ALL_CPU="$PM_ALL_CPU$_idn "
                _pick=0
                case "$_typ" in
                    cpu-0-*) [ "$_pc0" -lt 1 ] && { _pick=1; _pc0=$((_pc0 + 1)); } ;;
                    cpu-1-*) [ "$_pc1" -lt 2 ] && { _pick=1; _pc1=$((_pc1 + 1)); } ;;
                    cpuss-*) [ "$_pcs" -lt 1 ] && { _pick=1; _pcs=$((_pcs + 1)); } ;;
                    *)       [ "$_pco" -lt 2 ] && { _pick=1; _pco=$((_pco + 1)); } ;;
                esac
                if [ "$_pick" = 1 ]; then
                    PM_PRIMARY_CPU="$PM_PRIMARY_CPU$_idn "
                else
                    PM_SPOOF_CORE="$PM_SPOOF_CORE$_idn "
                    PM_SPOOFABLE="$PM_SPOOFABLE$_idn "
                fi
                PM_SILICON_NAMED="$PM_SILICON_NAMED$_idn "
            elif pm_zone_is_gpu "$_typ"; then
                PM_ALL_GPU="$PM_ALL_GPU$_idn "
                if [ "$_pgpu" -lt 2 ]; then
                    PM_PRIMARY_GPU="$PM_PRIMARY_GPU$_idn "
                    _pgpu=$((_pgpu + 1))
                else
                    PM_SPOOF_CORE="$PM_SPOOF_CORE$_idn "
                    PM_SPOOFABLE="$PM_SPOOFABLE$_idn "
                fi
                PM_SILICON_NAMED="$PM_SILICON_NAMED$_idn "
            else
                PM_SPOOFABLE="$PM_SPOOFABLE$_idn "
            fi
        elif pm_zone_is_od_extra "$_idn" "$_typ"; then
            PM_OD_EXTRA_ZONES="$PM_OD_EXTRA_ZONES$_idn "
            if [ "$_typ" != socd ]; then
                PM_OD_SPOOFABLE="$PM_OD_SPOOFABLE$_idn "
            fi
        else
            case "$PM_SKIN_ZONES" in
                *" $_idn "*)
                    case "$_typ" in
                        ""|*ambient*|*batt*|*charg*|*usb*|*bcl*|*ibat*|*vbat*|*wireless*|*unknown*|cpu*|gpu*|pm8550*|pmih010x*|pm8010*|pmd802x*|pmr735d*) ;;
                        *) PM_SKIN_FALLBACK="$PM_SKIN_FALLBACK$_idn "; continue ;;
                    esac ;;
            esac
            case "$_typ" in
                ""|*batt*|*charger*|*usb*|*bcl*|*ibat*|*vbat*|*wireless*|*unknown*|pm8550*|pmih010x*|pm8010*|pmd802x*|pmr735d*) continue ;;
                *) case "$PM_CPU_ZONES$PM_GPU_ZONES" in
                    *" $_idn "*) PM_SILICON_FALLBACK="$PM_SILICON_FALLBACK$_idn " ;;
                    *) continue ;;
                esac ;;
            esac
        fi
    done
    PM_PRIMARY="$PM_PRIMARY_CPU$PM_PRIMARY_GPU"
    if [ "$PM_SILICON_NAMED" != " " ]; then
        PM_SILICON_ZONES=$PM_SILICON_NAMED
    else
        PM_SILICON_ZONES=$PM_SILICON_FALLBACK
    fi
    if [ "$PM_SKIN_NAMED" != " " ]; then
        PM_SKIN_READ=$PM_SKIN_NAMED
    else
        PM_SKIN_READ=$PM_SKIN_FALLBACK
    fi
}
pm_zone_cache_ok() { [ -n "$PM_SILICON_ZONES" ]; }

pm_sample() {
    PM_CPU_PEAK=0; PM_GPU_PEAK=0
    PM_TMAX=0; PM_TMAX_ZONE=""; PM_TSKIN=0; PM_SKIN_SOURCE=none; PM_REAL=0; PM_CPU_OK=0; PM_GPU_OK=0; PM_DDR_PEAK=0; PM_DDR_OK=0
    _cpu_set=${PM_ALL_CPU:-$PM_PRIMARY_CPU}
    [ "$_cpu_set" = " " ] && _cpu_set=$PM_PRIMARY_CPU
    _gpu_set=${PM_ALL_GPU:-$PM_PRIMARY_GPU}
    [ "$_gpu_set" = " " ] && _gpu_set=$PM_PRIMARY_GPU
    for _z in $PM_SILICON_ZONES; do
        [ ! -e "$PM_SAVED/emulated/$_z" ] || continue
        pm_get _temp "/sys/class/thermal/thermal_zone$_z/temp" && pm_range "$_temp" 1000 200000 || continue
        if [ "$_temp" -gt "$PM_TMAX" ]; then
            PM_TMAX=$_temp
            PM_TMAX_ZONE=$_z
        fi
        PM_REAL=$((PM_REAL+1))
        case "$_cpu_set" in *" $_z "*) [ "$_temp" -le "$PM_CPU_PEAK" ] || PM_CPU_PEAK=$_temp ;; esac
        case "$_gpu_set" in *" $_z "*) [ "$_temp" -le "$PM_GPU_PEAK" ] || PM_GPU_PEAK=$_temp ;; esac
        case "$PM_PRIMARY_CPU" in *" $_z "*) PM_CPU_OK=1 ;; esac
        case "$PM_PRIMARY_GPU" in *" $_z "*) PM_GPU_OK=1 ;; esac
    done
    for _z in $PM_SKIN_READ; do
        pm_get _temp "/sys/class/thermal/thermal_zone$_z/temp" && pm_range "$_temp" 1000 200000 || continue
        if [ "$_temp" -gt "$PM_TSKIN" ]; then
            PM_TSKIN=$_temp
            PM_SKIN_SOURCE="zone$_z"
        fi
    done
    if [ "$PM_TSKIN" -eq 0 ] && [ -r "$TM/board_sensor_temp" ]; then
        if pm_get _bt "$TM/board_sensor_temp" && pm_range "$_bt" 1000 200000; then
            PM_TSKIN=$_bt
            PM_SKIN_SOURCE=board
        fi
    fi
    for _z in $PM_DDR_ZONES; do
        [ ! -e "$PM_SAVED/emulated/$_z" ] || continue
        pm_get _t "/sys/class/thermal/thermal_zone$_z/temp" && pm_num "$_t" || continue
        [ "$_t" -gt 1000 ] && [ "$_t" -lt 150000 ] || continue
        PM_DDR_OK=1
        [ "$_t" -gt "$PM_DDR_PEAK" ] && PM_DDR_PEAK=$_t
    done
    [ "$PM_CPU_OK" = 1 ] && [ "$PM_GPU_OK" = 1 ] && [ "$PM_TSKIN" -gt 0 ] && {
        [ "$PM_DDR_OK" = 1 ] ||
            { [ -z "${PM_DDR_ZONES# }" ] && [ "$ZONES_KERNEL" != module ]; }
    }
}
pm_thermal_ready() {
    pm_sample && [ "$PM_TMAX" -lt "$PM_TRIPC" ] &&
        [ "$PM_TSKIN" -lt "$PM_TRIPS" ] && [ "$PM_DDR_PEAK" -lt "$PM_TRIPDDR" ]
}
pm_nolimit_on() {
    [ -f "$PM_DIR/.nolimit" ] || return 1
    _nl_v=""
    IFS= read -r _nl_v 2>/dev/null < "$PM_DIR/.nolimit" || _nl_v=""
    [ "$_nl_v" = "1" ] && pm_get _nl_name "$PM_PROFILE" && [ "$_nl_name" = 狂暴 ] &&
        pm_get _nl_z "$PM_ZONES" && [ "$_nl_z" = module ] && pm_rom_supported
}
PM_TRIPDDR=90000
pm_thresholds() {
    pm_trip_pair_vars
    PM_TRIPS_RAW=$PM_TRIPS
    pm_get SPOOF_MODE "$PM_DIR/.spoof"
    pm_get ZONES_KERNEL "$PM_ZONES"
    NOLIMIT=0
    pm_nolimit_on && NOLIMIT=1
}
pm_now() {
    read -r _time _rest < /proc/uptime || return 1
    PM_NOW=${_time%%.*}
    pm_num "$PM_NOW"
}
# Absolute overdrive (NOLIMIT=1) skips all software step-down and trip actions.
pm_decide() {
    DECISION=hold
    if [ "${NOLIMIT:-0}" = "1" ]; then
        COOL_SINCE=""
        return 0
    fi
    if [ "$STAGE" = 3 ]; then
        case "$REASON" in silicon|gpu|skin|ddr|sensors) ;; *) COOL_SINCE=""; return 0 ;; esac
    fi
    if [ "$VALID" != 1 ] || [ "$TC" -ge "$TRIPC" ] || [ "$TS" -ge "$TRIPS" ] || [ "${TD:-0}" -ge "${PM_TRIPDDR:-90000}" ]; then
        COOL_SINCE=""
        [ "$STAGE" -lt 3 ] || return 0
        if [ "$VALID" != 1 ] || [ "${TD:-0}" -ge "${PM_TRIPDDR:-90000}" ] || [ "$STAGE" -ge 2 ] ||
            [ "$TC" -ge $((TRIPC+10000)) ] || [ "$TS" -ge $((TRIPS+10000)) ]; then
            DECISION=restore
        elif [ "$STAGE" = 0 ] || [ $((PM_NOW-LAST_CHANGE)) -ge 20 ]; then
            DECISION=down
        fi
    elif [ "$STAGE" -gt 0 ]; then
        _dc=3000; _ds=2000
        if [ "$STAGE" = 3 ]; then _dc=6000; _ds=3000; fi
        if [ "$TC" -gt $((TRIPC-_dc)) ] || [ "$TS" -gt $((TRIPS-_ds)) ] || [ "${TD:-0}" -gt $((PM_TRIPDDR-_dc)) ]; then
            COOL_SINCE=""
        else
            [ -n "$COOL_SINCE" ] || COOL_SINCE=$PM_NOW
            if [ $((PM_NOW-COOL_SINCE)) -ge 15 ]; then
                DECISION=recover
                COOL_SINCE=""
            fi
        fi
    fi
    return 0
}

# Volatile kernel parameters are scoped to this boot. Settings survive reboot.
PM_SAVED=/dev/.pianomax-values
pm_remember() {
    case "$1" in /sys/*|/proc/sys/*|/dev/cpuctl/*|/dev/cpuset/*) ;; *) return 1 ;; esac
    _saved="$PM_SAVED/${1#/}"
    [ -s "$_saved" ] && return 0
    if [ -n "${KSH_VERSION:-}" ]; then
        _orig=$(<"$1") 2>/dev/null || return 1
    else
        _orig=$(pm_cat "$1") || return 1
    fi
    [ -n "$_orig" ] || return 1
    case "$1" in
        "$CFG"/policy*/scaling_max_freq)
            _hw=""
            if pm_get _hw "${1%/*}/cpuinfo_max_freq" && pm_num "$_hw" && pm_num "$_orig" && [ "$_orig" -lt "$_hw" ]; then
                _orig=$_hw
            fi ;;
        "$CFG"/policy0/scaling_min_freq)
            if pm_num "$_orig" && [ "$_orig" -gt 1152000 ]; then
                _bm=$(pm_cat /dev/.pianomax-boot-min/policy0)
                if pm_num "$_bm" && [ "$_bm" -gt 0 ] && [ "$_bm" -le 1152000 ]; then _orig=$_bm; else _orig=556800; fi
            fi ;;
        "$CFG"/policy6/scaling_min_freq)
            if pm_num "$_orig" && [ "$_orig" -gt 1401600 ]; then
                _bm=$(pm_cat /dev/.pianomax-boot-min/policy6)
                if pm_num "$_bm" && [ "$_bm" -gt 0 ] && [ "$_bm" -le 1401600 ]; then _orig=$_bm; else _orig=1017600; fi
            fi ;;
    esac
    { [ -d "${_saved%/*}" ] || mkdir -p "${_saved%/*}"; } && printf '%s\n' "$_orig" > "$_saved"
}
pm_write_cap() {
    pm_range "$2" 1 10000000 && pm_remember "$1" || return 1
    if pm_get _cap_cur "$1" && [ "$_cap_cur" = "$2" ]; then return 0; fi
    pm_write_node "$1" "$2" || return 1
    pm_get _cap_got "$1" && pm_range "$_cap_got" 1 10000000
}
# One guard pass. Abort at the first failed cluster so restoration owns all
# subsequent writes and the second cluster cannot recreate a stale snapshot.
pm_guard_kernel_caps() {
    for _gk_pol in 0 6; do
        if [ "$_gk_pol" = 0 ]; then
            _gk_live=$1; _gk_goal=$2
        else
            _gk_live=$3; _gk_goal=$4
        fi
        [ "$_gk_live" -gt "$_gk_goal" ] || continue
        _gk_dir="$CFG/policy$_gk_pol"
        _gk_min=$(pm_cat "$_gk_dir/scaling_min_freq")
        if pm_num "$_gk_min" && [ "$_gk_min" -gt "$_gk_goal" ]; then
            pm_wr_opt "$_gk_dir/scaling_min_freq" "$_gk_goal"
        fi
        if ! pm_write_cap "$_gk_dir/scaling_max_freq" "$_gk_goal"; then
            pm_logw "cap_failed: policy=$_gk_pol before=$_gk_live target=$_gk_goal min=$_gk_min readback=$(pm_cat "$_gk_dir/scaling_max_freq")"
            return 1
        fi
    done
    return 0
}
pm_restore_cap() {
    _cap_saved="$PM_SAVED/${1#/}"
    [ -s "$_cap_saved" ] || return 0
    pm_get _cap_base "$_cap_saved" && pm_range "$_cap_base" 1 10000000 || return 1
    _cap_hw=$(pm_cat "${1%/*}/cpuinfo_max_freq")
    _cap_hi=$_cap_base
    if pm_num "$_cap_hw" && [ "$_cap_hw" -gt "$_cap_hi" ]; then _cap_hi=$_cap_hw; fi
    # Require a real write success; never delete snapshot on write error.
    pm_write_node "$1" "$_cap_base" || return 1
    # Stock thermal/perf HAL may still clamp the live ceiling within valid hardware bounds.
    pm_get _cap_got "$1" && pm_range "$_cap_got" 1 "$_cap_hi" && rm -f "$_cap_saved"
}

pm_settings_get() {
    cmd settings get "$1" "$2" 2>/dev/null || settings get "$1" "$2"
}
pm_settings_put() {
    cmd settings put "$1" "$2" "$3" >/dev/null 2>&1 || settings put "$1" "$2" "$3"
}
pm_settings_del() {
    cmd settings delete "$1" "$2" >/dev/null 2>&1 || settings delete "$1" "$2" >/dev/null
}
pm_setting() {
    _save="$PM_PERSIST/$1.$2"
    _cur=$(pm_settings_get "$1" "$2") || return 1
    if [ ! -s "$_save" ]; then
        [ -n "$_cur" ] && mkdir -p "$PM_PERSIST" && pm_atomic "$_save" "$_cur" || return 1
    fi
    [ "$_cur" = "$3" ] && return 0
    pm_settings_put "$1" "$2" "$3" && [ "$(pm_settings_get "$1" "$2")" = "$3" ]
}
pm_restore_settings() {
    # An immediate reboot can interrupt Android's settings persistence.
    # On removal retain both originals for the post-boot verification pass.
    for _save in "$PM_PERSIST"/secure.* "$PM_PERSIST"/global.* "$PM_PERSIST"/system.*; do
        [ -s "$_save" ] || continue
        _key=${_save##*/}
        _ns=${_key%%.*}
        _key=${_key#*.}
        pm_get _val "$_save" || { PM_FAILS=$((PM_FAILS+1)); continue; }
        _cur=$(pm_settings_get "$_ns" "$_key")
        if [ "$_cur" = "$_val" ]; then
            [ -f "$PM_DIR/remove" ] || rm -f "$_save"
            continue
        fi
        if [ "$_val" = null ]; then
            pm_settings_del "$_ns" "$_key"
        else
            pm_settings_put "$_ns" "$_key" "$_val"
        fi
        _got=$(pm_settings_get "$_ns" "$_key")
        if [ "$_got" = "$_val" ]; then
            [ -f "$PM_DIR/remove" ] || rm -f "$_save"
        else
            command -v pm_loge >/dev/null 2>&1 && pm_loge "setting_restore_fail: ns=$_ns key=$_key want=$_val got=${_got:-none}"
            PM_FAILS=$((PM_FAILS+1))
        fi
    done
}
