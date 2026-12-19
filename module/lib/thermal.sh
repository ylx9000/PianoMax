#!/system/bin/sh
# PianoMax • Copyright (C) 2026 ylx9000 • PolyForm Noncommercial 1.0.0
# Multi-scene thermal table override with immutable file locks and full backup/revert.
T_ROOT=/data/vendor/thermal
T_DIR=$T_ROOT/config
T_FILE=$T_DIR/thermal-normal.conf
T_SRC=$PM_DIR/thermal
T_STAMP=$PM_DIR/.thermal_mode
T_BACK=$PM_PERSIST/thermal

T_SCENES="thermal-normal.conf thermal-cgame.conf thermal-mgame.conf thermal-tgame.conf thermal-yuanshen.conf thermal-xingtie.conf thermal-highfps.conf thermal-wgame.conf thermal-wnormal.conf thermal-per-normal.conf thermal-hp-normal.conf thermal-hp-mgame.conf thermal-nolimits.conf thermal-winplay.conf thermal-jkchess.conf thermal-video.conf thermal-4k.conf thermal-class0.conf thermal-huanji.conf thermal-camera.conf thermal-navigation.conf thermal-videochat.conf thermal-cclassvideo.conf thermal-cvideo.conf thermal-wclass0.conf thermal-wvideo.conf thermal-chg-only.conf thermal-recharge.conf"

pm_is_own_table() {
    [ -s "$1" ] || return 1
    for _variant in "$T_SRC"/*/thermal-normal.conf; do
        cmp -s "$1" "$_variant" && return 0
    done
    return 1
}

pm_scenes_unlock() {
    chattr -i "$T_DIR" 2>/dev/null || true
    for _s in $T_SCENES; do
        [ -e "$T_DIR/$_s" ] && chattr -i "$T_DIR/$_s" 2>/dev/null || true
    done
}

pm_scenes_lock() {
    for _s in $T_SCENES; do
        [ -f "$T_DIR/$_s" ] && chattr +i "$T_DIR/$_s" 2>/dev/null || true
    done
}

pm_thermal_capture() {
    if [ -d "$T_BACK" ]; then
        if [ -s "$T_BACK/checksum" ]; then
            (cd "$T_BACK" && sha256sum -c checksum >/dev/null 2>&1) || return 1
        fi
        return 0
    fi
    _tempdir=$T_BACK.tmp.$$
    mkdir -p "$PM_PERSIST" && mkdir -m 700 "$_tempdir" || return 1
    _has_sum=0
    for _s in $T_SCENES; do
        _dst="$T_DIR/$_s"
        if [ -e "$_dst" ] && ! pm_is_own_table "$_dst"; then
            [ -s "$_dst" ] && cp -p "$_dst" "$_tempdir/$_s" &&
                cmp -s "$_dst" "$_tempdir/$_s" || { rm -rf "$_tempdir"; return 1; }
            (cd "$_tempdir" && sha256sum "$_s" >> checksum) || { rm -rf "$_tempdir"; return 1; }
            _has_sum=1
        else
            touch "$_tempdir/$_s.absent" || { rm -rf "$_tempdir"; return 1; }
        fi
    done
    [ "$_has_sum" = 1 ] || touch "$_tempdir/absent"
    mv "$_tempdir" "$T_BACK"
}

pm_table_copy_to() {
    _src=$1
    _dst=$2
    _kind=$3
    _tmp=$T_DIR/.pianomax.$$
    chattr -i "$_dst" 2>/dev/null || true
    cp -p "$_src" "$_tmp" && cmp -s "$_src" "$_tmp" || { rm -f "$_tmp"; return 1; }
    if [ "$_kind" = module ]; then
        chown root:system "$_tmp" && chmod 0444 "$_tmp" || { rm -f "$_tmp"; return 1; }
    fi
    mv -f "$_tmp" "$_dst" && restorecon "$_dst" && cmp -s "$_src" "$_dst"
}

pm_table_copy() {
    pm_table_copy_to "$1" "$T_FILE" "$2"
}

pm_table_reload() {
    _before=$(stat -c '%y:%s' "$T_ROOT/decrypt.txt" 2>/dev/null)
    setprop ctl.restart mi_thermald || return 1
    _tries=0
    while [ "$_tries" -lt 16 ]; do
        sleep 0.25
        _after=$(stat -c '%y:%s' "$T_ROOT/decrypt.txt" 2>/dev/null)
        if [ -s "$T_ROOT/decrypt.txt" ] && [ -n "$_after" ] &&
            [ "$_after" != "$_before" ] && [ "$(getprop init.svc.mi_thermald)" = running ]; then
            PM_COMP=thermal pm_logn "verify: reload observed"
            return 0
        fi
        _tries=$((_tries+1))
    done
    PM_COMP=thermal pm_loge "verify: daemon reload unconfirmed"
    return 1
}

pm_legacy_unlock() {
    pm_scenes_unlock
}

pm_thermal_revert() {
    pm_scenes_unlock
    if [ ! -d "$T_BACK" ]; then
        _any=0
        for _s in $T_SCENES; do
            if pm_is_own_table "$T_DIR/$_s"; then
                rm -f "$T_DIR/$_s" || return 1
                _any=1
            fi
        done
        rm -f "$T_STAMP" "$PM_DIR/.thermal_ts" "$PM_DIR/.thermal_captured"
        if [ "$_any" = 1 ]; then pm_table_reload || return 1; fi
        return 0
    fi
    pm_thermal_capture || return 1
    for _s in $T_SCENES; do
        _dst="$T_DIR/$_s"
        if [ -f "$T_BACK/$_s.absent" ]; then
            if pm_is_own_table "$_dst"; then
                rm -f "$_dst" || return 1
            fi
        elif [ -s "$T_BACK/$_s" ]; then
            pm_table_copy_to "$T_BACK/$_s" "$_dst" original || return 1
        fi
    done
    # Legacy single-file backup compatibility
    if [ -f "$T_BACK/absent" ] && [ ! -f "$T_BACK/thermal-normal.conf.absent" ]; then
        pm_is_own_table "$T_FILE" && { rm -f "$T_FILE" || return 1; }
    elif [ -s "$T_BACK/original" ] && [ ! -s "$T_BACK/thermal-normal.conf" ]; then
        pm_table_copy_to "$T_BACK/original" "$T_FILE" original || return 1
    fi
    rm -f "$T_STAMP" "$PM_DIR/.thermal_ts"
    pm_table_reload || return 1
    rm -rf "$T_BACK"
    rm -f "$PM_DIR/.thermal_captured"
}

pm_thermal_swap() {
    _mode=$1
    _source=$T_SRC/$_mode/thermal-normal.conf
    pm_rom_supported && [ -s "$_source" ] && [ -d "$T_DIR" ] || return 1
    pm_scenes_unlock
    pm_thermal_capture || return 1
    if [ "$(pm_cat "$T_STAMP")" = "$_mode" ] && [ -s "$T_ROOT/decrypt.txt" ]; then
        _all_ok=1
        for _s in $T_SCENES; do
            cmp -s "$_source" "$T_DIR/$_s" || { _all_ok=0; break; }
        done
        if [ "$_all_ok" = 1 ]; then
            pm_scenes_lock
            return 0
        fi
    fi
    rm -f "$T_STAMP"
    _copy_ok=1
    for _s in $T_SCENES; do
        pm_table_copy_to "$_source" "$T_DIR/$_s" module || { _copy_ok=0; break; }
    done
    if [ "$_copy_ok" = 1 ]; then
        pm_scenes_lock
        if pm_atomic "$PM_DIR/.thermal_ts" "$(date +%s)" &&
           pm_table_reload &&
           cmp -s "$_source" "$T_FILE" &&
           pm_atomic "$T_STAMP" "$_mode"; then
            set -- $T_SCENES
            PM_COMP=thermal pm_logn "swap: deployed mode=$_mode scenes=$#"
            return 0
        fi
    fi
    rm -f "$T_DIR/.pianomax.$$"
    PM_COMP=thermal pm_loge "swap: failed, reverting"
    pm_thermal_revert || PM_COMP=thermal pm_loge "revert: retry required"
    return 1
}
