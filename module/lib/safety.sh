#!/system/bin/sh
# PianoMax • Copyright (C) 2026 ylx9000 • PolyForm Noncommercial 1.0.0
# Shared by the CLI, guard and WebUI. Never write through an unknown zone.
pm_rom_supported() {
    case "$(getprop ro.build.version.incremental)" in
        OS3.0.309.0.WPYCNXM|3.0.309.0.WPYCNXM) return 0 ;;
    esac
    return 1
}

pm_atomic() {
    printf '%s\n' "$2" > "$1.tmp.$$" && mv -f "$1.tmp.$$" "$1"
}

pm_writer_active() {
    _active_pid=$(readlink "$PM_DIR/.writer" 2>/dev/null) || return 1
    pm_num "$_active_pid" && [ -d "/proc/$_active_pid" ]
}
pm_lock() {
    # Nested commands run synchronously under the original writer.
    _owner=$(readlink "$PM_DIR/.writer" 2>/dev/null)
    if [ -n "$_owner" ]; then
        if [ "$_owner" = "$PM_WRITER" ] && [ -d "/proc/$_owner" ]; then return 0; fi
        [ ! -d "/proc/$_owner" ] || return 1
        rm -f "$PM_DIR/.writer"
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
    pm_lock || { echo err:busy; exit 2; }
    trap 'pm_unlock' EXIT
    if [ "$1" != restore ]; then
        [ ! -f "$PM_DIR/disable" ] && [ ! -f "$PM_DIR/remove" ] || { echo err:disabled; exit 2; }
        [ "$1" = start ] && return 0
        [ ! -f "$PM_DIR/.restore_pending" ] || { echo err:restore_failed; exit 2; }
        [ ! -f "$PM_STAGE" ] && [ ! -f "$PM_DIR/.tripped" ] || { echo err:cooling; exit 2; }
    fi
}
pm_range() {
    pm_num "$1" && [ "$1" -ge "$2" ] && [ "$1" -le "$3" ]
}
pm_valid_trips() {
    # The shell interprets a leading zero as octal in arithmetic contexts.
    case "$1:$2" in 0*|*:0*) return 1 ;; esac
    pm_range "$1" 85000 110000 && pm_range "$2" 45000 75000
}
pm_config_valid() {
    pm_get _name "$PM_PROFILE" || return 1
    case "$_name" in 省电|均衡|性能|极限) ;; *) return 1 ;; esac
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
pm_preset_key() {
    case "$(pm_profile_name)" in
        省电) echo powersave ;; 性能) echo performance ;; 极限) echo extreme ;; *) echo balanced ;;
    esac
}

PM_SKIN_ZONES=" 57 58 59 60 63 64 65 66 67 68 "
PM_CPU_ZONES=" 1 2 3 4 5 6 7 8 9 10 11 12 13 14 "
PM_GPU_ZONES=" 23 24 25 26 27 28 29 30 "
pm_zone_spoofable() {
    case "$PM_SKIN_ZONES" in *" $1 "*) return 1 ;; esac
    case "$2" in
        cpu[0-9]|cpu[0-9]-[0-9]|cpu[0-9]-[0-9]-usr|cpu[0-9]-usr|gpu|gpu[0-9]|gpu-[0-9]|gpu-[0-9]-usr|gpu-usr|ddr|camera-[01]|video|socd|cdsp|adsp) return 0 ;;
    esac
    return 1
}

# Rebuild in memory. No multi-file cache to tear during diagnosis or updates.
pm_build_zone_cache() {
    PM_SILICON_ZONES=" "; PM_COMPUTE_ZONES=" "; PM_SPOOF_CORE=" "
    PM_SPOOFABLE=" "; PM_PRIMARY=" "; PM_SKIN_READ=" "
    for _zd in /sys/class/thermal/thermal_zone*; do
        [ -d "$_zd" ] || continue
        _idn=${_zd##*zone}
        pm_num "$_idn" && pm_get _typ "$_zd/type" || continue
        case "$PM_SKIN_ZONES" in
            *" $_idn "*)
                # Do not count a known non-skin sensor just because an ID matched.
                case "$_typ" in
                    ""|*ambient*|*batt*|*charg*|*usb*|*bcl*|*ibat*|*vbat*|*wireless*|*unknown*|cpu*|gpu*|pm8550*|pmih010x*) continue ;;
                esac
                PM_SKIN_READ="$PM_SKIN_READ$_idn "; continue ;;
        esac
        if pm_zone_spoofable "$_idn" "$_typ"; then
            PM_COMPUTE_ZONES="$PM_COMPUTE_ZONES$_idn "
            case "$_typ" in
                cpu*|gpu*)
                    # Reserve independent readings from each cluster for protection.
                    case "$_idn" in
                        1|8|13|23|28)
                            case "$_typ:$_idn" in
                                cpu*:1|cpu*:8|cpu*:13|gpu*:23|gpu*:28) PM_PRIMARY="$PM_PRIMARY$_idn " ;;
                            esac ;;
                        *) PM_SPOOF_CORE="$PM_SPOOF_CORE$_idn "
                           PM_SPOOFABLE="$PM_SPOOFABLE$_idn " ;;
                    esac ;;
                *) PM_SPOOFABLE="$PM_SPOOFABLE$_idn " ;;
            esac
        else
            case "$_typ" in
                pm8550*|pmih010x*) ;;
                ""|*batt*|*charger*|*usb*|*bcl*|*ibat*|*vbat*|*wireless*|*unknown*) continue ;;
                *) case "$PM_CPU_ZONES$PM_GPU_ZONES" in
                    *" $_idn "*) : ;; # Monitor heat, but do not certify unknown types.
                    *) continue ;;
                esac ;;
            esac
        fi
        PM_SILICON_ZONES="$PM_SILICON_ZONES$_idn "
    done
}
pm_zone_cache_ok() { [ -n "$PM_SILICON_ZONES" ]; }

pm_sample() {
    PM_TMAX=0; PM_TSKIN=0; PM_REAL=0; PM_CPU_OK=0; PM_GPU_OK=0
    for _z in $PM_SILICON_ZONES; do
        pm_get _temp "/sys/class/thermal/thermal_zone$_z/temp" && pm_range "$_temp" 1000 200000 || continue
        [ "$_temp" -gt "$PM_TMAX" ] && PM_TMAX=$_temp
        [ "$_temp" -ne 25000 ] || continue
        PM_REAL=$((PM_REAL+1))
        case "$PM_PRIMARY" in *" $_z "*)
            case "$PM_CPU_ZONES" in *" $_z "*) PM_CPU_OK=1 ;; esac
            case "$PM_GPU_ZONES" in *" $_z "*) PM_GPU_OK=1 ;; esac ;;
        esac
    done
    for _z in $PM_SKIN_READ; do
        pm_get _temp "/sys/class/thermal/thermal_zone$_z/temp" && pm_range "$_temp" 1000 200000 || continue
        [ "$_temp" -gt "$PM_TSKIN" ] && PM_TSKIN=$_temp
    done
    [ "$PM_CPU_OK" = 1 ] && [ "$PM_GPU_OK" = 1 ] && [ "$PM_TSKIN" -gt 0 ]
}
pm_thresholds() {
    pm_trip_pair_vars
    PM_TRIPS_RAW=$PM_TRIPS
    pm_get SPOOF_MODE "$PM_DIR/.spoof"
    pm_get ZONES_KERNEL "$PM_ZONES"
    case "$SPOOF_MODE" in normal|max|on)
        [ "$ZONES_KERNEL" = module ] && PM_TRIPS=$((PM_TRIPS-3000)) ;;
    esac
}
pm_now() {
    read -r _time _rest < /proc/uptime || return 1
    PM_NOW=${_time%%.*}
    pm_num "$PM_NOW"
}
# Pure decision step. Every interruption breaks the continuous cool interval.
pm_decide() {
    DECISION=hold
    if [ "$VALID" != 1 ] || [ "$TC" -ge "$TRIPC" ] || [ "$TS" -ge "$TRIPS" ]; then
        COOL_SINCE=""
        [ "$STAGE" -lt 3 ] || return 0
        if [ "$VALID" != 1 ] || [ "$STAGE" -ge 2 ] ||
            [ "$TC" -ge $((TRIPC+3000)) ] || [ "$TS" -ge $((TRIPS+3000)) ]; then
            DECISION=restore
        elif [ "$STAGE" = 0 ] || [ $((PM_NOW-LAST_CHANGE)) -ge 15 ]; then
            DECISION=down
        fi
    elif [ "$STAGE" -gt 0 ]; then
        _dc=8000; _ds=5000
        if [ "$STAGE" = 3 ]; then _dc=15000; _ds=8000; fi
        if [ "$TC" -gt $((TRIPC-_dc)) ] || [ "$TS" -gt $((TRIPS-_ds)) ]; then
            COOL_SINCE=""
        else
            [ -n "$COOL_SINCE" ] || COOL_SINCE=$PM_NOW
            if [ $((PM_NOW-COOL_SINCE)) -ge 120 ]; then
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
    case "$1" in /sys/*|/proc/sys/*|/dev/cpuctl/*) ;; *) return 1 ;; esac
    _saved="$PM_SAVED/${1#/}"
    [ -s "$_saved" ] && return 0
    _orig=$(pm_cat "$1") || return 1
    [ -n "$_orig" ] && mkdir -p "${_saved%/*}" && pm_atomic "$_saved" "$_orig"
}
# Preserve a tighter cap if it was already there or appeared after our last
# request. Keep the original snapshot intact. The two runtime-only fields are
# last requested cap and the lowest external ceiling observed this session.
pm_cap_plan() {
    case "$1" in
        "$CFG/policy0/scaling_max_freq") _cap_meta=$PM_SAVED/cap0 ;;
        "$CFG/policy6/scaling_max_freq") _cap_meta=$PM_SAVED/cap6 ;;
        *) return 1 ;;
    esac
    pm_get _cap_base "$PM_SAVED/${1#/}" && pm_range "$_cap_base" 1 10000000 || return 1
    _cap_bound=$_cap_base
    _cap_last=$_cap_base
    if [ -e "$_cap_meta" ]; then
        read -r _cap_last _cap_bound _cap_extra < "$_cap_meta" && [ -z "$_cap_extra" ] &&
            pm_range "$_cap_bound" 1 "$_cap_base" && pm_range "$_cap_last" 1 "$_cap_bound" || return 1
    fi
    pm_get _cap_now "$1" && pm_range "$_cap_now" 1 10000000 || return 1
    if [ "$_cap_now" -ne "$_cap_last" ] && [ "$_cap_now" -lt "$_cap_bound" ]; then
        _cap_bound=$_cap_now
    fi
    return 0
}
pm_write_cap() {
    pm_range "$2" 1 10000000 && pm_remember "$1" && pm_cap_plan "$1" || return 1
    _cap_next=$2
    [ "$_cap_next" -le "$_cap_bound" ] || _cap_next=$_cap_bound
    pm_atomic "$_cap_meta" "$_cap_next $_cap_bound" || return 1
    [ "$_cap_now" = "$_cap_next" ] || echo "$_cap_next" > "$1" || return 1
    pm_get _cap_got "$1" && pm_range "$_cap_got" 1 "$_cap_next"
}
pm_restore_cap() {
    pm_cap_plan "$1" || return 1
    [ "$_cap_now" = "$_cap_bound" ] || echo "$_cap_bound" > "$1" || return 1
    pm_get _cap_got "$1" && pm_range "$_cap_got" 1 "$_cap_bound" || return 1
    if [ "$_cap_got" -lt "$_cap_base" ]; then
        pm_logn "restore_cap: kept lower $1 value=$_cap_got saved=$_cap_base"
    fi
    rm -f "$_cap_meta" && rm -f "$PM_SAVED/${1#/}"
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
    for _save in "$PM_PERSIST"/secure.* "$PM_PERSIST"/global.*; do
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
        if [ "$(settings get "$_ns" "$_key")" = "$_val" ]; then
            rm -f "$_save"
        else
            PM_FAILS=$((PM_FAILS+1))
        fi
    done
}
