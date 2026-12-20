#!/system/bin/sh
# PianoMax • Copyright (C) 2026 ylx9000 • PolyForm Noncommercial 1.0.0
# Shared by the CLI, guard and WebUI. Never write through an unknown zone.
pm_rom_supported() {
    [ "$(getprop ro.product.device)" = piano ] && [ -d /data/vendor/thermal/config ]
}

pm_atomic() {
    printf '%s\n' "$2" > "$1.tmp.$$" && mv -f "$1.tmp.$$" "$1"
}

pm_owner_live() {
    pm_num "$1" && [ -d "/proc/$1" ] || return 1
    # Unknown status is not proof that a living writer is gone.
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
        mkdir "$PM_DIR/.reclaim" 2>/dev/null || return 1
        if [ "$(readlink "$PM_DIR/.writer")" = "$_owner" ] && ! pm_owner_live "$_owner"; then
            rm -f "$PM_DIR/.writer"
        fi
        rmdir "$PM_DIR/.reclaim" || return 1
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
        if [ "$1" = restore ]; then
            _lk_tries=0
            while [ "$_lk_tries" -lt 20 ]; do
                sleep 0.5 2>/dev/null || sleep 1
                pm_lock && break
                _lk_tries=$((_lk_tries + 1))
            done
        fi
        if [ "$PM_WRITER" != "$$" ]; then
            command -v pm_logw >/dev/null 2>&1 && pm_logw "lock_busy: caller=$1 owner=$(readlink "$PM_DIR/.writer" 2>/dev/null)"
            echo err:busy
            exit 2
        fi
    fi
    trap 'pm_unlock' EXIT
    if [ "$1" != restore ]; then
        [ ! -f "$PM_DIR/disable" ] && [ ! -f "$PM_DIR/remove" ] || { echo err:disabled; exit 2; }
        [ "$1" = start ] && return 0
        [ ! -f "$PM_DIR/.restore_pending" ] && [ ! -e "$PM_PERSIST/thermal/.await_reload" ] && [ ! -f "$PM_DIR/.applying" ] || { echo err:restore_failed; exit 2; }
        if [ "$1" = profile ] && [ -f "$PM_OFF" ]; then return 0; fi
        [ ! -f "$PM_STAGE" ] && [ ! -f "$PM_DIR/.tripped" ] || { echo err:cooling; exit 2; }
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
    pm_get _lvl "$PM_GPU" && pm_range "$_lvl" 0 12 || return 1
    for _switch in "$PM_NOLIMIT" "$PM_CPUIDLE" "$PM_JOYOSE"; do
        [ -e "$_switch" ] || continue
        pm_get _flag "$_switch" && pm_range "$_flag" 0 1 || return 1
    done
    if [ -e "$PM_GPU_MINP" ]; then
        pm_get _floor_gpu "$PM_GPU_MINP" && pm_range "$_floor_gpu" 0 13 || return 1
    fi
    if [ -e "$PM_MIN_TARGET" ]; then
        read -r _m0v _m6v _unexpected < "$PM_MIN_TARGET" && [ -z "$_unexpected" ] &&
        read -r _ceil0 _ceil6 < "$PM_TARGET" && pm_range "$_m0v" 556800 "$_ceil0" &&
            pm_range "$_m6v" 1017600 "$_ceil6" || return 1
    fi
    return 0
}
pm_save_profile() {
    [ "$#" -eq 9 ] || return 1
    touch "$PM_DIR/.config_pending" &&
        pm_atomic "$PM_TARGET" "$2 $3" && pm_atomic "$PM_TRIP" "$7 $8" &&
        pm_atomic "$PM_GPU" "$4" && pm_atomic "$PM_BUS" "$5 $6" &&
        pm_atomic "$PM_ZONES" "$9" && pm_atomic "$PM_PROFILE" "$1" &&
        pm_profile_extras "$1" "$2" "$3" && pm_config_valid && rm -f "$PM_DIR/.config_pending"
}
pm_profile_extras() {
    case "$1" in
        狂暴)
            pm_atomic "$PM_NOLIMIT" 1 && pm_atomic "$PM_CPUIDLE" 1 &&
                pm_atomic "$PM_JOYOSE" 1 && pm_atomic "$PM_MIN_TARGET" "$2 $3" &&
                pm_atomic "$PM_GPU_MINP" 0 || return 1 ;;
        极限|性能|省电|均衡)
            rm -f "$PM_NOLIMIT" "$PM_CPUIDLE" "$PM_JOYOSE" || return 1
            case "$1" in
                极限) pm_atomic "$PM_MIN_TARGET" "2400000 2841600" && pm_atomic "$PM_GPU_MINP" 3 || return 1 ;;
                性能) pm_atomic "$PM_MIN_TARGET" "1555200 1958400" && pm_atomic "$PM_GPU_MINP" 6 || return 1 ;;
                *) rm -f "$PM_MIN_TARGET" "$PM_GPU_MINP" || return 1 ;;
            esac ;;
        *) return 1 ;;
    esac
    rm -f "$PM_DIR/.gov" "$PM_UPMIG"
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
        gpuss-*|gpu|gpu[0-9]|gpu-[0-9]*|gpu-usr) return 0 ;;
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
pm_zone_spoofable() {
    case "$PM_SKIN_ZONES" in *" $1 "*) return 1 ;; esac
    pm_zone_is_skin "$2" && return 1
    if pm_zone_is_cpu "$2" || pm_zone_is_gpu "$2"; then return 0; fi
    case "$2" in
        ddr|camera-[01]|video|socd|cdsp|adsp|nsphvx-*|nsphmx-*) return 0 ;;
    esac
    return 1
}

# Rebuild in memory using real SM8750P (sunp) sensor names with numeric fallback.
pm_build_zone_cache() {
    PM_SILICON_ZONES=" "; PM_COMPUTE_ZONES=" "; PM_SPOOF_CORE=" "
    PM_SPOOFABLE=" "; PM_PRIMARY_CPU=" "; PM_PRIMARY_GPU=" "; PM_PRIMARY=" "
    PM_SKIN_NAMED=" "; PM_SKIN_FALLBACK=" "; PM_SKIN_READ=" "
    _pcpu=0; _pgpu=0
    for _zd in /sys/class/thermal/thermal_zone*; do
        [ -d "$_zd" ] || continue
        _idn=${_zd##*zone}
        pm_num "$_idn" && pm_get _typ "$_zd/type" || continue
        if pm_zone_is_skin "$_typ"; then
            PM_SKIN_NAMED="$PM_SKIN_NAMED$_idn "
            continue
        fi
        if pm_zone_spoofable "$_idn" "$_typ"; then
            PM_COMPUTE_ZONES="$PM_COMPUTE_ZONES$_idn "
            if pm_zone_is_cpu "$_typ"; then
                if [ "$_pcpu" -lt 3 ]; then
                    PM_PRIMARY_CPU="$PM_PRIMARY_CPU$_idn "
                    _pcpu=$((_pcpu + 1))
                else
                    PM_SPOOF_CORE="$PM_SPOOF_CORE$_idn "
                    PM_SPOOFABLE="$PM_SPOOFABLE$_idn "
                fi
            elif pm_zone_is_gpu "$_typ"; then
                if [ "$_pgpu" -lt 2 ]; then
                    PM_PRIMARY_GPU="$PM_PRIMARY_GPU$_idn "
                    _pgpu=$((_pgpu + 1))
                else
                    PM_SPOOF_CORE="$PM_SPOOF_CORE$_idn "
                    PM_SPOOFABLE="$PM_SPOOFABLE$_idn "
                fi
            else
                PM_SPOOFABLE="$PM_SPOOFABLE$_idn "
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
                ""|*batt*|*charger*|*usb*|*bcl*|*ibat*|*vbat*|*wireless*|*unknown*) continue ;;
                pm8550*|pmih010x*|pm8010*|pmd802x*|pmr735d*) ;;
                *) case "$PM_CPU_ZONES$PM_GPU_ZONES" in
                    *" $_idn "*) : ;; # Monitor heat, but do not certify unknown types.
                    *) continue ;;
                esac ;;
            esac
        fi
        PM_SILICON_ZONES="$PM_SILICON_ZONES$_idn "
    done
    PM_PRIMARY="$PM_PRIMARY_CPU$PM_PRIMARY_GPU"
    if [ "$PM_SKIN_NAMED" != " " ]; then
        PM_SKIN_READ=$PM_SKIN_NAMED
    else
        PM_SKIN_READ=$PM_SKIN_FALLBACK
    fi
}
pm_zone_cache_ok() { [ -n "$PM_SILICON_ZONES" ]; }

pm_sample() {
    PM_TMAX=0; PM_TSKIN=0; PM_REAL=0; PM_CPU_OK=0; PM_GPU_OK=0
    for _z in $PM_SILICON_ZONES; do
        pm_get _temp "/sys/class/thermal/thermal_zone$_z/temp" && pm_range "$_temp" 1000 200000 || continue
        [ "$_temp" -gt "$PM_TMAX" ] && PM_TMAX=$_temp
        [ ! -e "$PM_SAVED/emulated/$_z" ] || continue
        PM_REAL=$((PM_REAL+1))
        case "$PM_PRIMARY_CPU" in *" $_z "*) PM_CPU_OK=1 ;; esac
        case "$PM_PRIMARY_GPU" in *" $_z "*) PM_GPU_OK=1 ;; esac
    done
    for _z in $PM_SKIN_READ; do
        pm_get _temp "/sys/class/thermal/thermal_zone$_z/temp" && pm_range "$_temp" 1000 200000 || continue
        [ "$_temp" -gt "$PM_TSKIN" ] && PM_TSKIN=$_temp
    done
    [ "$PM_CPU_OK" = 1 ] && [ "$PM_GPU_OK" = 1 ] && [ "$PM_TSKIN" -gt 0 ]
}
pm_nolimit_on() {
    _nl_v=""
    IFS= read -r _nl_v < "$PM_DIR/.nolimit" 2>/dev/null || _nl_v=""
    [ "$_nl_v" = "1" ] && [ "$(pm_zones_kernel)" = no ]
}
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
# No gradual backoff in this mode. Critical or invalid readings still force restoration.
pm_decide() {
    DECISION=hold
    if [ "${NOLIMIT:-0}" = "1" ]; then
        if [ "$STAGE" -lt 3 ] && { [ "$VALID" != 1 ] || [ "$TC" -ge "$TRIPC" ] || [ "$TS" -ge "$TRIPS" ]; }; then
            DECISION=restore
        fi
        COOL_SINCE=""
        return 0
    fi
    if [ "$VALID" != 1 ] || [ "$TC" -ge "$TRIPC" ] || [ "$TS" -ge "$TRIPS" ]; then
        COOL_SINCE=""
        [ "$STAGE" -lt 3 ] || return 0
        if [ "$VALID" != 1 ] || [ "$STAGE" -ge 2 ] ||
            [ "$TC" -ge $((TRIPC+6000)) ] || [ "$TS" -ge $((TRIPS+6000)) ]; then
            DECISION=restore
        elif [ "$STAGE" = 0 ] || [ $((PM_NOW-LAST_CHANGE)) -ge 15 ]; then
            DECISION=down
        fi
    elif [ "$STAGE" -gt 0 ]; then
        _dc=5000; _ds=3000
        if [ "$STAGE" = 3 ]; then _dc=10000; _ds=5000; fi
        if [ "$TC" -gt $((TRIPC-_dc)) ] || [ "$TS" -gt $((TRIPS-_ds)) ]; then
            COOL_SINCE=""
        else
            [ -n "$COOL_SINCE" ] || COOL_SINCE=$PM_NOW
            if [ $((PM_NOW-COOL_SINCE)) -ge 20 ]; then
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
    _orig=$(pm_cat "$1") || return 1
    [ -n "$_orig" ] && mkdir -p "${_saved%/*}" && pm_atomic "$_saved" "$_orig"
}
pm_write_cap() {
    pm_range "$2" 1 10000000 && pm_remember "$1" || return 1
    echo "$2" > "$1" 2>/dev/null || return 1
    pm_get _cap_got "$1" && pm_range "$_cap_got" 1 10000000
}
pm_restore_cap() {
    _cap_saved="$PM_SAVED/${1#/}"
    [ -s "$_cap_saved" ] || return 0
    pm_get _cap_base "$_cap_saved" && pm_range "$_cap_base" 1 10000000 || return 1
    # Keep the snapshot on refusal, even if another limiter currently holds the cap low.
    echo "$_cap_base" > "$1" 2>/dev/null || return 1
    pm_get _cap_got "$1" && pm_range "$_cap_got" 1 "$_cap_base" && rm -f "$_cap_saved"
}

pm_setting() {
    _save="$PM_PERSIST/$1.$2"
    if [ ! -s "$_save" ]; then
        _val=$(settings get "$1" "$2") && [ -n "$_val" ] &&
            mkdir -p "$PM_PERSIST" && pm_atomic "$_save" "$_val" || return 1
    fi
    settings put "$1" "$2" "$3" && [ "$(settings get "$1" "$2")" = "$3" ]
}
pm_restore_settings() {
    for _save in "$PM_PERSIST"/secure.* "$PM_PERSIST"/global.* "$PM_PERSIST"/system.*; do
        [ -s "$_save" ] || continue
        _key=${_save##*/}
        _ns=${_key%%.*}
        _key=${_key#*.}
        pm_get _val "$_save" || { PM_FAILS=$((PM_FAILS+1)); continue; }
        if [ "$_val" = null ]; then
            settings delete "$_ns" "$_key" >/dev/null
        else
            settings put "$_ns" "$_key" "$_val"
        fi
        _got=$(settings get "$_ns" "$_key")
        if [ "$_got" = "$_val" ]; then
            rm -f "$_save"
        else
            command -v pm_loge >/dev/null 2>&1 && pm_loge "setting_restore_fail: ns=$_ns key=$_key want=$_val got=${_got:-none}"
            PM_FAILS=$((PM_FAILS+1))
        fi
    done
}
