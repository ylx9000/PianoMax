#!/system/bin/sh
# PianoMax - configuration export
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.
#
# Exports module.prop, presets.txt, and active config into a store-only zip
# (configuration snapshot, not a flashable module archive). Falls back to
# plain kv text if crc32 or unzip validation is unavailable.

if [ -z "${PM_DIR:-}" ] || [ ! -f "$PM_DIR/module.prop" ]; then
    PM_DIR=$(dirname "$0")
    i=0
    while [ "$i" -lt 4 ] && [ ! -f "$PM_DIR/module.prop" ]; do
        PM_DIR=$(dirname "$PM_DIR")
        i=$((i + 1))
    done
fi
command -v pm_profile_name >/dev/null 2>&1 || . "$PM_DIR/lib/common.sh"
: "${PM_COMP:=diag}"

pm_crc32_available() {
    for a in /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox busybox; do
        if "$a" crc32 "$PM_DIR/module.prop" >/dev/null 2>&1; then return 0; fi
    done
    return 1
}

pm_crc32() {
    for a in /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox busybox; do
        _crc_out=$("$a" crc32 "$1" 2>/dev/null) || continue
        set -- $_crc_out
        [ -n "${1:-}" ] && { echo "$1"; return 0; }
    done
    return 1
}

u16() { printf "\x$(printf %02x $(( $1 & 255)))\x$(printf %02x $(( ($1 >> 8) & 255)))"; }
u32() { printf "\x$(printf %02x $(( $1 & 255)))\x$(printf %02x $(( ($1 >> 8) & 255)))\x$(printf %02x $(( ($1 >> 16) & 255)))\x$(printf %02x $(( ($1 >> 24) & 255)))"; }

zip_member() {
    zname="$1"; zsrc="$2"; zout="$3"; zidx="$4"
    off=$(wc -c < "$zout")
    sz=$(wc -c < "$zsrc")
    crc=$(pm_crc32 "$zsrc")
    nl=${#zname}
    {
        u32 0x04034b50; u16 20; u16 0; u16 0
        u16 0; u16 0
        u32 "0x$crc"; u32 "$sz"; u32 "$sz"
        u16 "$nl"; u16 0
        printf '%s' "$zname"
        cat "$zsrc"
    } >> "$zout"
    echo "$off $crc $sz $nl $zname" >> "$zidx"
}

pm_export_run() {
    pm_enter export
    out="$PM_DIR/exports"
    mkdir -p "$out" || return 1
    name="pianomax-config-$(date +%Y%m%d-%H%M%S)-$$"
    kv="$out/$name.txt"
    {
        echo "# PianoMax configuration export"
        echo "# Recorded intent (state files + presets); run status.sh for live readbacks."
        echo "profile=$(pm_profile_name)"
        echo "target=$(cat "$PM_TARGET" 2>/dev/null)"
        echo "trip=$(cat "$PM_TRIP" 2>/dev/null)"
        echo "gpu=$(cat "$PM_GPU" 2>/dev/null)"
        echo "bus=$(cat "$PM_BUS" 2>/dev/null)"
        echo "zones=$(cat "$PM_ZONES" 2>/dev/null)"
        echo "spoof=$(cat "$PM_DIR/.spoof" 2>/dev/null || echo off)"
        echo "gov=$(cat "$PM_DIR/.gov" 2>/dev/null || echo default)"
        echo "thermal_mode=$(cat "$PM_DIR/.thermal_mode" 2>/dev/null)"
        echo ""
        sh "$PM_DIR/profile.sh" list
    } > "$kv" 2>/dev/null
    [ -s "$kv" ] || return 1
    # Apply the same retention limit even when ZIP support is unavailable.
    _n=0
    for f in $(ls -t "$out"/pianomax-config-*.txt 2>/dev/null); do
        _n=$((_n+1))
        [ "$_n" -le 6 ] || rm -f "$f" "${f%.txt}.zip"
    done
    echo "export: $kv"

    pm_crc32_available || { pm_logw "export: no crc32 applet, kv text only"; return 2; }
    zip="$out/$name.zip"
    idx="$out/.idx"
    : > "$zip"; : > "$idx"
    zip_member "module.prop" "$PM_DIR/module.prop" "$zip" "$idx"
    zip_member "presets.txt" "$PM_DIR/presets.txt" "$zip" "$idx"
    zip_member "config.txt" "$kv" "$zip" "$idx"
    cd_start=$(wc -c < "$zip")
    while read -r off crc sz nl zname; do
        {
            u32 0x02014b50; u16 20; u16 20; u16 0; u16 0
            u16 0; u16 0
            u32 "0x$crc"; u32 "$sz"; u32 "$sz"
            u16 "$nl"; u16 0; u16 0; u16 0; u16 0
            u32 0; u32 "$off"
            printf '%s' "$zname"
        } >> "$zip"
    done < "$idx"
    cdsize=$(( $(wc -c < "$zip") - cd_start ))
    {
        u32 0x06054b50; u16 0; u16 0
        u16 3; u16 3
        u32 "$cdsize"; u32 "$cd_start"
        u16 0
    } >> "$zip"
    rm -f "$idx"

    PM_UNZIP=""
    for u in /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox busybox; do
        if "$u" unzip -t "$zip" >/dev/null 2>&1; then PM_UNZIP="$u unzip"; break; fi
    done
    if [ -z "$PM_UNZIP" ] && command -v unzip >/dev/null 2>&1; then
        if unzip -t "$zip" >/dev/null 2>&1; then PM_UNZIP="unzip"; fi
    fi
    if [ -n "$PM_UNZIP" ]; then
        pm_logn "export: zip=$zip"
        echo "export: $zip"
    else
        rm -f "$zip"
        pm_logw "export: zip FAILED self-check, removed (kv text is the export)"
        echo "export: zip container failed validation; the kv text above is the export"
        return 3
    fi

}

pm_export_log_txt() {
    _ts=$(date +%Y%m%d-%H%M%S)
    umask 077
    _dir="$PM_DIR/exports"
    [ ! -L "$_dir" ] && mkdir -p "$_dir" && chmod 700 "$_dir" || { echo err:export_failed; return 1; }
    # Bound storage without deleting any files, even user-renamed copies.
    set -- "$_dir"/PianoMax-log-*.txt
    [ "$#" -lt 20 ] || { echo err:export_full; return 1; }
    _out=$(mktemp "$_dir/PianoMax-log-$_ts-XXXXXX") || { echo err:export_failed; return 1; }
    _ver=$(grep -m1 '^version=' "$PM_DIR/module.prop" 2>/dev/null | cut -d= -f2)
    _vcode=$(grep -m1 '^versionCode=' "$PM_DIR/module.prop" 2>/dev/null | cut -d= -f2)
    _env=$(pm_detect_root 2>/dev/null || echo "unknown|unknown")
    _tp=$(pidof mi_thermald 2>/dev/null | awk '{print $1}')
    _dstat=$(stat -c '%y %s bytes' /data/vendor/thermal/decrypt.txt 2>/dev/null || echo missing)
    {
        echo "==== 1. Export & Device Info ===="
        echo "exported_at=$(date '+%Y-%m-%d %H:%M:%S %z')"
        echo "version=${_ver:-unknown}"
        echo "versionCode=${_vcode:-unknown}"
        echo "device=$(getprop ro.product.device 2>/dev/null)"
        echo "model=$(getprop ro.product.model 2>/dev/null)"
        echo "rom=$(getprop ro.build.version.incremental 2>/dev/null)"
        echo "android=$(getprop ro.build.version.release 2>/dev/null)"
        echo "kernel=$(uname -r 2>/dev/null)"
        echo "root_manager=$_env"
        echo "uptime=$(cat /proc/uptime 2>/dev/null)"
        echo ""
        echo "==== 2. Module State & Thermal Files ===="
        for _sf in .profile .target .min_target .trip .gpu .gpu_minp .bus .zones .nolimit .cpuidle .joyose .spoof .gov .thermal_mode .state .stage .level .tripped .restore_pending .failures; do
            if [ -e "$PM_DIR/$_sf" ]; then
                echo "$_sf=$(cat "$PM_DIR/$_sf" 2>/dev/null | tr '\n' ' ' | sed 's/ $//')"
            else
                echo "$_sf=<absent>"
            fi
        done
        echo "pm_off=$([ -f "$PM_OFF" ] && echo 1 || echo 0)"
        echo "mi_thermald_svc=$(getprop init.svc.mi_thermald 2>/dev/null)"
        echo "mi_thermald_pid=${_tp:-none}"
        echo "decrypt_txt=$_dstat"
        if [ -d "$PM_PERSIST/thermal" ]; then
            echo "thermal_backup_dir=$PM_PERSIST/thermal"
            ls -la "$PM_PERSIST/thermal" 2>/dev/null | sed 's/^/  /'
        else
            echo "thermal_backup_dir=<absent>"
        fi
        echo ""
        echo "==== 3. Live Status Snapshot ===="
        sh "$PM_DIR/status.sh" full 2>&1 || echo "status.sh exited non-zero"
        echo ""
        echo "==== 4. 8-Section Diagnostic Sweep ===="
        sh "$PM_DIR/piano_diag.sh" 2>&1 || true
        echo ""
        echo "==== 5. Full Module Log ===="
        if [ -f "$PM_LOG" ]; then
            awk '{n[$3]++} END {printf "log_lines=%d E=%d W=%d N=%d I=%d D=%d\n",NR,n["E"],n["W"],n["N"],n["I"],n["D"]}' "$PM_LOG"
            echo "---- log start ----"
            cat "$PM_LOG" 2>/dev/null
            echo "---- log end ----"
        else
            echo "log_lines=0 (pianomax.log absent)"
        fi
        echo "---- export complete ----"
    } > "$_out" 2>/dev/null || { rm -f "$_out"; echo err:export_failed; return 1; }
    if [ "$(tail -n 1 "$_out")" != "---- export complete ----" ] ||
        [ -e "$_out.txt" ] || ! mv "$_out" "$_out.txt"; then
        rm -f "$_out"
        echo err:export_failed
        return 1
    fi
    _out="$_out.txt"
    PM_COMP=diag pm_logn "export_log: path=$_out"
    echo "ok:$_out"
}

case "${0##*/}" in
    export.sh)
        case "$1" in
            run) pm_export_run ;;
            log) pm_export_log_txt ;;
            *)   echo "usage: export.sh {run|log}" ;;
        esac
        ;;
esac
