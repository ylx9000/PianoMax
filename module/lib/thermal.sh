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

pm_thermald_pid() {
    _tp=$(pidof mi_thermald 2>/dev/null) || return 1
    for _tp_one in $_tp; do
        case "$_tp_one" in
            ''|*[!0-9]*) continue ;;
            *) echo "$_tp_one"; return 0 ;;
        esac
    done
    return 1
}

pm_scenes_unlock() {
    chattr -i "$T_ROOT" "$T_ROOT/decrypt.txt" "$T_DIR" 2>/dev/null || true
    for _s in $T_SCENES; do
        [ -e "$T_DIR/$_s" ] && chattr -i "$T_DIR/$_s" 2>/dev/null || true
    done
}

pm_scenes_lock() {
    for _s in $T_SCENES; do
        [ -f "$T_DIR/$_s" ] && chattr +i "$T_DIR/$_s" 2>/dev/null || true
    done
}

pm_thermal_dir_check() {
    if [ ! -d "$T_DIR" ]; then
        PM_COMP=thermal pm_logw "dir_missing: $T_DIR unavailable"
    fi
    _tprop=$(getprop vendor.sys.thermal.data.path 2>/dev/null)
    if [ -n "$_tprop" ] && [ "$_tprop" != "$T_ROOT" ] && [ "$_tprop" != "$T_ROOT/" ]; then
        PM_COMP=thermal pm_logw "path_mismatch: vendor.sys.thermal.data.path=$_tprop"
    fi
}

# Deterministic 28-scene manifest covering both present files and explicit absences.
pm_scene_manifest() (
    cd "$1" || exit 1
    set --
    for _bc in $T_SCENES; do
        [ ! -L "$_bc" ] && [ ! -L "$_bc.absent" ] || exit 1
        if [ -f "$_bc.absent" ]; then
            [ ! -s "$_bc.absent" ] && [ ! -e "$_bc" ] || exit 1
            set -- "$@" "$_bc.absent"
        else
            [ ! -e "$_bc.absent" ] && [ -f "$_bc" ] && [ -s "$_bc" ] || exit 1
            set -- "$@" "$_bc"
        fi
    done
    [ "$#" -eq 28 ] && sha256sum "$@"
)

pm_backup_complete() {
    [ -d "$T_BACK" ] && [ ! -L "$T_BACK" ] &&
        [ -f "$T_BACK/manifest.v2" ] && [ ! -L "$T_BACK/manifest.v2" ] || return 1
    _current=$(pm_scene_manifest "$T_BACK") || return 1
    _expected=$(cat "$T_BACK/manifest.v2") || return 1
    [ -n "$_expected" ] && [ "$_current" = "$_expected" ]
}

pm_thermal_capture() {
    _cap_mode=${1:-swap}
    [ ! -L "$T_BACK" ] || return 1
    if [ -d "$T_BACK" ]; then
        if pm_backup_complete; then
            return 0
        fi
        # Allow upgrading users with an intact legacy checksum backup to finish reverting cleanly.
        if [ "$_cap_mode" = revert ] && [ ! -e "$T_BACK/manifest.v2" ] && [ -s "$T_BACK/checksum" ]; then
            if (cd "$T_BACK" && sha256sum -c checksum >/dev/null 2>&1); then
                PM_COMP=thermal pm_logw "capture: using intact legacy checksum backup for revert"
                return 0
            fi
        fi
        PM_COMP=thermal pm_loge "capture: incomplete or invalid backup in $T_BACK"
        return 1
    fi
    [ ! -e "$T_BACK" ] && [ ! -L "$T_BACK" ] || return 1
    _tempdir=$T_BACK.tmp.$$
    if ! (mkdir -p "$PM_PERSIST" && mkdir -m 700 "$_tempdir"); then
        PM_COMP=thermal pm_loge "capture: cannot create temp backup dir $_tempdir"
        return 1
    fi
    for _s in $T_SCENES; do
        _dst="$T_DIR/$_s"
        if [ -L "$_dst" ] || pm_is_own_table "$_dst"; then
            PM_COMP=thermal pm_loge "capture: missing provenance scene=$_s"
            rm -rf "$_tempdir"
            return 1
        fi
        if [ -e "$_dst" ]; then
            if ! { [ -s "$_dst" ] && cp -p "$_dst" "$_tempdir/$_s" && cmp -s "$_dst" "$_tempdir/$_s"; }; then
                PM_COMP=thermal pm_loge "capture: failed to back up $_s"
                rm -rf "$_tempdir"
                return 1
            fi
        else
            if ! touch "$_tempdir/$_s.absent"; then
                PM_COMP=thermal pm_loge "capture: failed to mark absent $_s"
                rm -rf "$_tempdir"
                return 1
            fi
        fi
    done
    if ! pm_scene_manifest "$_tempdir" > "$_tempdir/manifest.v2"; then
        rm -rf "$_tempdir"
        return 1
    fi
    if ! mv "$_tempdir" "$T_BACK"; then
        PM_COMP=thermal pm_loge "capture: failed to commit backup dir $T_BACK"
        rm -rf "$_tempdir"
        return 1
    fi
}

pm_table_copy_to() {
    _src=$1
    _dst=$2
    _kind=$3
    _tmp=$T_DIR/.pianomax.$$
    chattr -i "$_dst" 2>/dev/null || true
    if ! { cp -p "$_src" "$_tmp" && cmp -s "$_src" "$_tmp"; }; then
        rm -f "$_tmp"
        PM_COMP=thermal pm_loge "copy: staging failed kind=$_kind dst=${_dst##*/}"
        return 1
    fi
    if [ "$_kind" = module ]; then
        if ! { chown root:system "$_tmp" && chmod 0444 "$_tmp"; }; then
            rm -f "$_tmp"
            PM_COMP=thermal pm_loge "copy: chown/chmod failed dst=${_dst##*/}"
            return 1
        fi
    fi
    if ! { mv -f "$_tmp" "$_dst" && restorecon "$_dst" && cmp -s "$_src" "$_dst"; }; then
        rm -f "$_tmp"
        PM_COMP=thermal pm_loge "copy: commit/verify failed kind=$_kind dst=${_dst##*/}"
        return 1
    fi
}

pm_table_copy() {
    pm_table_copy_to "$1" "$T_FILE" "$2"
}

pm_table_reload() {
    _purpose=${1:-swap}
    _before=$(stat -c '%y:%s' "$T_ROOT/decrypt.txt" 2>/dev/null)
    _pid_before=$(pm_thermald_pid 2>/dev/null)
    if ! setprop ctl.restart mi_thermald 2>/dev/null; then
        stop mi_thermald 2>/dev/null
        start mi_thermald 2>/dev/null
    fi
    _tries=0
    _after=""
    _pid_after=""
    _svc=""
    while [ "$_tries" -lt 24 ]; do
        sleep 0.25
        _tries=$((_tries+1))
        _svc=$(getprop init.svc.mi_thermald 2>/dev/null)
        _after=$(stat -c '%y:%s' "$T_ROOT/decrypt.txt" 2>/dev/null)
        _pid_after=$(pm_thermald_pid 2>/dev/null)
        if [ -s "$T_ROOT/decrypt.txt" ] && [ -n "$_after" ] &&
            [ "$_after" != "$_before" ] && [ "$_svc" = running ]; then
            PM_COMP=thermal pm_logn "verify: reload observed via=decrypt pid=${_pid_before:-none}->${_pid_after:-none} polls=$_tries"
            return 0
        fi
        if [ -n "$_pid_before" ] && [ -n "$_pid_after" ] &&
            [ "$_pid_after" != "$_pid_before" ] && [ "$_svc" = running ]; then
            _dec_state=absent
            [ -s "$T_ROOT/decrypt.txt" ] && _dec_state=present
            PM_COMP=thermal pm_logn "verify: reload observed via=pid pid=${_pid_before}->${_pid_after} decrypt=$_dec_state polls=$_tries"
            return 0
        fi
        if [ "$_tries" -eq 12 ]; then
            stop mi_thermald 2>/dev/null
            start mi_thermald 2>/dev/null
        fi
    done
    _dsz=$(stat -c %s "$T_ROOT/decrypt.txt" 2>/dev/null || echo missing)
    if [ "$_purpose" = revert ] && [ "$_svc" = running ]; then
        PM_COMP=thermal pm_logw "verify: revert files restored, reload unconfirmed svc=$_svc pid=${_pid_before:-none}->${_pid_after:-none} decrypt=$_dsz"
        return 0
    fi
    PM_COMP=thermal pm_loge "verify: daemon reload unconfirmed purpose=$_purpose svc=${_svc:-unknown} pid=${_pid_before:-none}->${_pid_after:-none} decrypt=$_dsz before=${_before:-none} after=${_after:-none}"
    return 1
}

pm_legacy_unlock() {
    pm_scenes_unlock
}

# Refuse to overwrite a scene modified by another writer or module.
pm_scene_check() {
    [ -d "$T_DIR" ] || return 1
    for _cs in $T_SCENES; do
        _cf="$T_DIR/$_cs"
        [ ! -L "$_cf" ] || return 1
        if [ -e "$_cf" ]; then
            [ -f "$_cf" ] || return 1
            if [ "$1" = before ] && pm_is_own_table "$_cf"; then continue; fi
            cmp -s "$_cf" "$T_BACK/$_cs" || return 1
        elif [ ! -f "$T_BACK/$_cs.absent" ]; then
            return 1
        fi
    done
}

pm_match_all() {
    for _check in $T_SCENES; do
        [ ! -L "$T_DIR/$_check" ] && cmp -s "$1" "$T_DIR/$_check" || return 1
    done
}

pm_thermal_revert() {
    pm_thermal_dir_check
    if [ ! -d "$T_BACK" ]; then
        [ ! -e "$T_BACK" ] && [ ! -L "$T_BACK" ] || return 1
        [ ! -e "$T_STAMP" ] && [ ! -e "$PM_DIR/.thermal_ts" ] || return 1
        for _s in $T_SCENES; do
            if pm_is_own_table "$T_DIR/$_s"; then
                PM_COMP=thermal pm_loge "revert: orphan scene=$_s"
                return 1
            fi
        done
        [ "$(getprop init.svc.mi_thermald)" = running ]
        return $?
    fi
    pm_thermal_capture revert || return 1
    pm_scene_check before || { PM_COMP=thermal pm_loge "revert: scene conflict"; return 1; }
    pm_scenes_unlock
    for _s in $T_SCENES; do
        _dst="$T_DIR/$_s"
        if [ -f "$T_BACK/$_s.absent" ]; then
            if [ -e "$_dst" ]; then
                pm_is_own_table "$_dst" || return 1
                chattr -i "$_dst" 2>/dev/null || true
                rm -f "$_dst" || return 1
            fi
        elif [ -s "$T_BACK/$_s" ] && ! cmp -s "$T_BACK/$_s" "$_dst"; then
            pm_table_copy_to "$T_BACK/$_s" "$_dst" original || return 1
        fi
    done
    pm_scene_check after || { PM_COMP=thermal pm_loge "revert: post-restore verification failed"; return 1; }
    pm_table_reload revert || return 1
    pm_scene_check after && [ "$(getprop init.svc.mi_thermald)" = running ] || return 1
    rm -f "$T_STAMP" "$PM_DIR/.thermal_ts" "$PM_DIR/.thermal_captured" || return 1
    _retired="$T_BACK.retired.$$"
    [ ! -e "$_retired" ] && mv "$T_BACK" "$_retired" || return 1
    rm -rf "$_retired" || PM_COMP=thermal pm_logw "cleanup: retired snapshot retained"
    PM_COMP=thermal pm_logn "revert: stock tables restored"
}

pm_thermal_swap() {
    _mode=$1
    _source=$T_SRC/$_mode/thermal-normal.conf
    pm_thermal_dir_check
    pm_rom_supported && [ -s "$_source" ] && [ -d "$T_DIR" ] || return 1
    pm_thermal_capture swap && pm_backup_complete && pm_scene_check before || return 1
    pm_scenes_unlock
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
           pm_table_reload swap &&
           pm_match_all "$_source" &&
           pm_atomic "$T_STAMP" "$_mode"; then
            restorecon "$T_DIR" 2>/dev/null || true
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
