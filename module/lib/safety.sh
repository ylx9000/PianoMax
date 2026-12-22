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
        [ ! -f "$PM_DIR/.restore_pending" ] && [ ! -f "$PM_DIR/.applying" ] && [ ! -f "$PM_DIR/.ota_detected" ] || { echo err:restore_failed; exit 2; }
        [ ! -f "$PM_STAGE" ] && [ ! -f "$PM_DIR/.tripped" ] || { echo err:cooling; exit 2; }
    fi
}
pm_range() {
    pm_num "$1" && [ "$1" -ge "$2" ] && [ "$1" -le "$3" ]
}
pm_valid_trips() {
    # The shell interprets a leading zero as octal in arithmetic contexts.
    case "$1:$2" in 0*|*:0*) return 1 ;; esac
    pm_range "$1" 85000 95000 && pm_range "$2" 45000 55000
}
pm_config_valid() {
    pm_get _name "$PM_PROFILE" || return 1
    case "$_name" in 省电|均衡|性能|极限|狂暴) ;; *) return 1 ;; esac
    pm_get _kind "$PM_ZONES" || return 1
    case "$_kind" in kernel) ;; *) return 1 ;; esac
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
# Use names rather than assuming stable thermal_zone numbers across firmware.
pm_build_zone_cache() {
    PM_SILICON_ZONES=" "; PM_ALL_CPU=" "; PM_ALL_GPU=" "; PM_DDR_ZONES=" "; PM_SKIN_READ=" "
    for _zd in /sys/class/thermal/thermal_zone*; do
        [ -d "$_zd" ] || continue
        _idn=${_zd##*zone}
        pm_num "$_idn" && pm_get _typ "$_zd/type" || continue
        if pm_zone_is_cpu "$_typ"; then
            PM_ALL_CPU="$PM_ALL_CPU$_idn "
        elif pm_zone_is_gpu "$_typ"; then
            PM_ALL_GPU="$PM_ALL_GPU$_idn "
        elif [ "$_typ" = ddr ]; then
            PM_DDR_ZONES="$PM_DDR_ZONES$_idn "
        elif pm_zone_is_skin "$_typ"; then
            PM_SKIN_READ="$PM_SKIN_READ$_idn "
        fi
    done
    PM_SILICON_ZONES="$PM_ALL_CPU$PM_ALL_GPU"
}
pm_zone_cache_ok() { [ "$PM_ALL_CPU" != " " ] && [ "$PM_ALL_GPU" != " " ]; }

pm_sample() {
    PM_CPU_PEAK=0; PM_GPU_PEAK=0; PM_DDR_PEAK=0
    PM_TMAX=0; PM_TMAX_ZONE=""; PM_TSKIN=0; PM_SKIN_SOURCE=none; PM_REAL=0; PM_CPU_OK=0; PM_GPU_OK=0
    _bad_zone=0
    for _z in $PM_SILICON_ZONES $PM_DDR_ZONES; do
        if [ -e "$PM_SAVED/emulated/$_z" ] ||
           ! pm_get _temp "/sys/class/thermal/thermal_zone$_z/temp" ||
           ! pm_range "$_temp" 1000 200000; then
            _bad_zone=1
            continue
        fi
        case "$PM_DDR_ZONES" in *" $_z "*)
            [ "$_temp" -le "$PM_DDR_PEAK" ] || PM_DDR_PEAK=$_temp
            continue ;;
        esac
        if [ "$_temp" -gt "$PM_TMAX" ]; then PM_TMAX=$_temp; PM_TMAX_ZONE=$_z; fi
        PM_REAL=$((PM_REAL+1))
        case "$PM_ALL_CPU" in
            *" $_z "*) PM_CPU_OK=1; [ "$_temp" -le "$PM_CPU_PEAK" ] || PM_CPU_PEAK=$_temp ;;
            *) PM_GPU_OK=1; [ "$_temp" -le "$PM_GPU_PEAK" ] || PM_GPU_PEAK=$_temp ;;
        esac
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
    [ "$_bad_zone" = 0 ] && [ "$PM_CPU_OK" = 1 ] && [ "$PM_GPU_OK" = 1 ] &&
        [ "$PM_TSKIN" -gt 0 ] && [ "$PM_DDR_PEAK" -gt 0 ]
}
# Legacy callers may query the old toggle but it can never bypass a check.
pm_nolimit_on() { return 1; }
pm_thresholds() {
    pm_trip_pair_vars
    PM_TRIPS_RAW=$PM_TRIPS
    PM_TRIPDDR=90000
    ZONES_KERNEL=kernel
    NOLIMIT=0
}

pm_below_limits() {
    [ "$PM_TMAX" -lt "$PM_TRIPC" ] && [ "$PM_DDR_PEAK" -lt "$PM_TRIPDDR" ] &&
        [ "$PM_TSKIN" -lt "$PM_TRIPS" ]
}
pm_heat_reason() {
    if [ "$PM_DDR_PEAK" -ge "$PM_TRIPDDR" ]; then echo ddr
    elif [ "$PM_GPU_PEAK" -ge "$PM_TRIPC" ]; then echo gpu
    elif [ "$PM_TSKIN" -ge "$PM_TRIPS" ]; then echo skin
    else echo silicon; fi
}
pm_cooled() {
    [ "$PM_TMAX" -le $((PM_TRIPC-5000)) ] && [ "$PM_DDR_PEAK" -le $((PM_TRIPDDR-5000)) ] &&
        [ "$PM_TSKIN" -le $((PM_TRIPS-3000)) ]
}
pm_now() {
    read -r _time _rest < /proc/uptime || return 1
    PM_NOW=${_time%%.*}
    pm_num "$PM_NOW"
}
# Release every performance floor together. Re-arm only after 15 continuous cool seconds.
pm_decide() {
    DECISION=hold
    if [ "$STAGE" = 3 ]; then
        case "$REASON" in silicon|gpu|ddr|skin|sensors) ;; *) COOL_SINCE=""; return 0 ;; esac
        if [ "$VALID" = 1 ] && pm_cooled; then
            [ -n "$COOL_SINCE" ] || COOL_SINCE=$PM_NOW
            if [ $((PM_NOW-COOL_SINCE)) -ge 15 ]; then DECISION=recover; fi
        else
            COOL_SINCE=""
        fi
    elif [ "$VALID" != 1 ] || ! pm_below_limits; then
        DECISION=restore
        COOL_SINCE=""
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
    _cap_hw=$(pm_cat "${1%/*}/cpuinfo_max_freq")
    _cap_hi=$_cap_base
    if pm_num "$_cap_hw" && [ "$_cap_hw" -gt "$_cap_hi" ]; then _cap_hi=$_cap_hw; fi
    # Require a real write success; never delete snapshot on write error.
    echo "$_cap_base" 2>/dev/null > "$1" || return 1
    # Stock thermal/perf HAL may still clamp the live ceiling within valid hardware bounds.
    pm_get _cap_got "$1" && pm_range "$_cap_got" 1 "$_cap_hi" && rm -f "$_cap_saved"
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
