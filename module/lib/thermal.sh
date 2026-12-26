#!/system/bin/sh
# PianoMax • Copyright (C) 2026 ylx9000 • PolyForm Noncommercial 1.0.0
# Multi-scene thermal table override with immutable file locks and full backup/revert.
T_ROOT=/data/vendor/thermal
T_DIR=$T_ROOT/config
T_FILE=$T_DIR/thermal-normal.conf
T_SRC=$PM_DIR/thermal
T_STAMP=$PM_DIR/.thermal_mode
T_BACK=$PM_PERSIST/thermal

T_SCENES_LEGACY="thermal-normal.conf thermal-cgame.conf thermal-mgame.conf thermal-tgame.conf thermal-yuanshen.conf thermal-xingtie.conf thermal-highfps.conf thermal-wgame.conf thermal-wnormal.conf thermal-per-normal.conf thermal-hp-normal.conf thermal-hp-mgame.conf thermal-nolimits.conf thermal-winplay.conf thermal-jkchess.conf thermal-video.conf thermal-4k.conf thermal-class0.conf thermal-huanji.conf thermal-camera.conf thermal-navigation.conf thermal-videochat.conf thermal-cclassvideo.conf thermal-cvideo.conf thermal-wclass0.conf thermal-wvideo.conf thermal-chg-only.conf thermal-recharge.conf"
T_SCENES_BASE="thermal-normal.conf thermal-boost.conf thermal-cgame.conf thermal-mgame.conf thermal-tgame.conf thermal-yuanshen.conf thermal-wgame.conf thermal-wnormal.conf thermal-nolimits.conf thermal-winplay.conf thermal-jkchess.conf thermal-video.conf thermal-4k.conf thermal-class0.conf thermal-huanji.conf thermal-camera.conf thermal-navigation.conf thermal-videochat.conf thermal-cclassvideo.conf thermal-cvideo.conf thermal-wclass0.conf thermal-wvideo.conf thermal-chg-only.conf thermal-recharge.conf"
T_SCENES="$T_SCENES_BASE"
PM_OWN_SHA=""

# High-control presets share one module thermal table to skip mi_thermald restarts
# on performance <-> extreme <-> overdrive switches. Per-tier CPU/GPU/bus caps and tripwires
# remain enforced independently by apply.sh and guard.sh.
pm_thermal_table_key() {
    case "$1" in
        performance|extreme|overdrive) echo overdrive ;;
        *) echo "$1" ;;
    esac
}

# Resolve authoritative scene list: active backup's scenes.list > legacy 28-scene backup > live discovery (CN + GL + boost).
pm_resolve_scenes() {
    if [ -s "$T_BACK/scenes.list" ] && [ ! -L "$T_BACK/scenes.list" ]; then
        T_SCENES=$(tr '
' ' ' < "$T_BACK/scenes.list")
        T_SCENES=$(echo $T_SCENES)
        [ -n "$T_SCENES" ] && return 0
    fi
    if [ -d "$T_BACK" ] && [ -f "$T_BACK/manifest.v2" ] && [ ! -e "$T_BACK/scenes.list" ]; then
        T_SCENES="$T_SCENES_LEGACY"
        return 0
    fi
    _rs_list="$T_SCENES_BASE"
    for _rs_dir in "$T_DIR" /odm/etc; do
        [ -d "$_rs_dir" ] || continue
        for _rs_f in "$_rs_dir"/thermal-*.conf; do
            [ -f "$_rs_f" ] && [ ! -L "$_rs_f" ] || continue
            _rs_b=${_rs_f##*/}
            case "$_rs_b" in
                thermal-map*.conf|thermal-region-map.conf) continue ;;
            esac
            case " $_rs_list " in
                *" $_rs_b "*) ;;
                *) _rs_list="$_rs_list $_rs_b" ;;
            esac
        done
    done
    T_SCENES="$_rs_list"
}

pm_own_hashes() {
    [ -n "$PM_OWN_SHA" ] && return 0
    _oh=$(sha256sum "$T_SRC"/*/thermal-normal.conf 2>/dev/null | awk '{printf " %s", $1}')
    [ -n "$_oh" ] || return 1
    PM_OWN_SHA="$_oh "
}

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
    set --
    [ -e "$T_ROOT" ] && set -- "$@" "$T_ROOT"
    [ -e "$T_ROOT/decrypt.txt" ] && set -- "$@" "$T_ROOT/decrypt.txt"
    [ -e "$T_DIR" ] && set -- "$@" "$T_DIR"
    for _s in $T_SCENES; do
        [ -e "$T_DIR/$_s" ] && set -- "$@" "$T_DIR/$_s"
    done
    [ "$#" -gt 0 ] && chattr -i "$@" 2>/dev/null || true
}

pm_scenes_lock() {
    set --
    for _s in $T_SCENES; do
        [ -f "$T_DIR/$_s" ] && set -- "$@" "$T_DIR/$_s"
    done
    [ "$#" -gt 0 ] && chattr +i "$@" 2>/dev/null || true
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

# Deterministic multi-scene manifest covering both present files and explicit absences.
pm_scene_manifest() (
    cd "$1" || exit 1
    _expect=0
    for _bc in $T_SCENES; do _expect=$((_expect + 1)); done
    [ "$_expect" -gt 0 ] || exit 1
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
    [ "$#" -eq "$_expect" ] && sha256sum "$@"
)

pm_backup_complete() {
    [ -d "$T_BACK" ] && [ ! -L "$T_BACK" ] &&
        [ -f "$T_BACK/manifest.v2" ] && [ ! -L "$T_BACK/manifest.v2" ] || return 1
    _current=$(pm_scene_manifest "$T_BACK") || return 1
    _expected=$(cat "$T_BACK/manifest.v2") || return 1
    [ -n "$_expected" ] && [ "$_current" = "$_expected" ]
}

_PM_JUST_CAPTURED=0
pm_thermal_capture() {
    _PM_JUST_CAPTURED=0
    _cap_mode=${1:-swap}
    [ ! -L "$T_BACK" ] || return 1
    pm_resolve_scenes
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
    _cap_abs=""
    set --
    for _s in $T_SCENES; do
        _dst="$T_DIR/$_s"
        if [ -L "$_dst" ]; then
            PM_COMP=thermal pm_loge "capture: symlink scene=$_s"
            rm -rf "$_tempdir"
            return 1
        fi
        if [ -e "$_dst" ]; then
            if [ ! -f "$_dst" ] || [ ! -s "$_dst" ]; then
                PM_COMP=thermal pm_loge "capture: empty or non-file $_s"
                rm -rf "$_tempdir"
                return 1
            fi
            set -- "$@" "$_dst"
        else
            _cap_abs="$_cap_abs $_tempdir/$_s.absent"
        fi
    done
    _cap_src_hashes=""
    if [ "$#" -gt 0 ]; then
        if ! pm_own_hashes; then
            rm -rf "$_tempdir"
            return 1
        fi
        if ! _cap_src_hashes=$(sha256sum "$@" 2>/dev/null) ||
           ! printf '%s\n' "$_cap_src_hashes" | awk -v own="$PM_OWN_SHA" '
            { if (index(own, " " $1 " ") > 0) bad=1; n++ }
            END { exit (bad || n==0) ? 1 : 0 }'; then
            PM_COMP=thermal pm_loge "capture: missing provenance (own table present)"
            rm -rf "$_tempdir"
            return 1
        fi
        if ! cp -p "$@" "$_tempdir/"; then
            PM_COMP=thermal pm_loge "capture: batch copy failed"
            rm -rf "$_tempdir"
            return 1
        fi
    fi
    if [ -n "$_cap_abs" ]; then
        if ! touch $_cap_abs; then
            PM_COMP=thermal pm_loge "capture: failed to mark absent scenes"
            rm -rf "$_tempdir"
            return 1
        fi
    fi
    if ! printf '%s
' $T_SCENES > "$_tempdir/scenes.list" ||
       ! pm_scene_manifest "$_tempdir" > "$_tempdir/manifest.v2"; then
        rm -rf "$_tempdir"
        return 1
    fi
    if [ -n "$_cap_src_hashes" ]; then
        if ! printf '%s\n' "$_cap_src_hashes" | awk -v mf="$_tempdir/manifest.v2" '
            BEGIN { while ((getline line < mf) > 0) { split(line, a); if (a[2] !~ /\.absent$/) { want[a[2]] = a[1]; need++ } } }
            { name=$2; sub(/^.*\//, "", name); if (!(name in want) || $1 != want[name]) bad=1; n++ }
            END { exit (bad || n != need) ? 1 : 0 }'; then
            PM_COMP=thermal pm_loge "capture: backup verification mismatch"
            rm -rf "$_tempdir"
            return 1
        fi
    fi
    if ! mv "$_tempdir" "$T_BACK"; then
        PM_COMP=thermal pm_loge "capture: failed to commit backup dir $T_BACK"
        rm -rf "$_tempdir"
        return 1
    fi
    _PM_JUST_CAPTURED=1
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
    if ! { mv -f "$_tmp" "$_dst" && restorecon "$_dst" >/dev/null 2>&1 && cmp -s "$_src" "$_dst"; }; then
        rm -f "$_tmp"
        PM_COMP=thermal pm_loge "copy: commit/verify failed kind=$_kind dst=${_dst##*/}"
        return 1
    fi
}

pm_table_copy() {
    pm_table_copy_to "$1" "$T_FILE" "$2"
}

_PM_RL_PURPOSE=""
_PM_RL_BEFORE=""
_PM_RL_PID=""
pm_table_reload_begin() {
    _PM_RL_PURPOSE=${1:-swap}
    _PM_RL_BEFORE=$(stat -c '%y:%s' "$T_ROOT/decrypt.txt" 2>/dev/null)
    _PM_RL_PID=$(pm_thermald_pid 2>/dev/null)
    if ! setprop ctl.restart mi_thermald 2>/dev/null; then
        stop mi_thermald 2>/dev/null
        start mi_thermald 2>/dev/null
    fi
}
pm_table_reload_wait() {
    _purpose=${_PM_RL_PURPOSE:-swap}
    _before=$_PM_RL_BEFORE
    _pid_before=$_PM_RL_PID
    _tries=0
    _after=""
    _pid_after=""
    _svc=""
    while [ "$_tries" -lt 120 ]; do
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
        if [ "$_tries" -eq 60 ]; then
            stop mi_thermald 2>/dev/null
            start mi_thermald 2>/dev/null
        fi
        sleep 0.05
        _tries=$((_tries+1))
    done
    _dsz=$(stat -c %s "$T_ROOT/decrypt.txt" 2>/dev/null || echo missing)
    if [ "$_purpose" = revert ] && [ "$_svc" = running ]; then
        PM_COMP=thermal pm_logw "verify: revert files restored, reload unconfirmed svc=$_svc pid=${_pid_before:-none}->${_pid_after:-none} decrypt=$_dsz"
        return 0
    fi
    PM_COMP=thermal pm_loge "verify: daemon reload unconfirmed purpose=$_purpose svc=${_svc:-unknown} pid=${_pid_before:-none}->${_pid_after:-none} decrypt=$_dsz before=${_before:-none} after=${_after:-none}"
    return 1
}
pm_table_reload() {
    pm_table_reload_begin "${1:-swap}" && pm_table_reload_wait
}

pm_legacy_unlock() {
    pm_scenes_unlock
}

# Refuse to overwrite a scene modified by another writer or module.
pm_scene_check() {
    _sc_mode=$1
    [ -d "$T_DIR" ] || return 1
    _sc_mf="$T_BACK/manifest.v2"
    if [ ! -s "$_sc_mf" ]; then
        # Legacy checksum-only backup fallback
        [ -s "$T_BACK/checksum" ] || return 1
        for _cs in $T_SCENES; do
            _cf="$T_DIR/$_cs"
            [ ! -L "$_cf" ] || return 1
            if [ -e "$_cf" ]; then
                [ -f "$_cf" ] || return 1
                if [ "$_sc_mode" = before ] && pm_is_own_table "$_cf"; then continue; fi
                cmp -s "$_cf" "$T_BACK/$_cs" || return 1
            elif [ ! -f "$T_BACK/$_cs.absent" ]; then
                return 1
            fi
        done
        return 0
    fi
    _sc_allow=0
    if [ "$_sc_mode" = before ]; then
        pm_own_hashes || return 1
        _sc_allow=1
    fi
    set --
    for _cs in $T_SCENES; do
        _cf="$T_DIR/$_cs"
        [ ! -L "$_cf" ] || return 1
        if [ -e "$_cf" ]; then
            [ -f "$_cf" ] || return 1
            set -- "$@" "$_cf"
        elif [ ! -f "$T_BACK/$_cs.absent" ]; then
            return 1
        fi
    done
    if [ "$#" -eq 0 ]; then
        awk '$2 !~ /\.absent$/ { bad=1 } END { exit bad ? 1 : 0 }' "$_sc_mf"
        return $?
    fi
    sha256sum "$@" 2>/dev/null | awk -v mf="$_sc_mf" -v allow_own="$_sc_allow" -v own="$PM_OWN_SHA" '
        BEGIN {
            while ((getline line < mf) > 0) {
                split(line, a)
                if (a[2] ~ /\.absent$/) {
                    sub(/\.absent$/, "", a[2])
                    absent[a[2]] = 1
                } else {
                    want[a[2]] = a[1]
                    need++
                }
            }
        }
        {
            name = $2
            sub(/^.*\//, "", name)
            if (name in absent) {
                if (allow_own && index(own, " " $1 " ") > 0) next
                bad = 1; next
            }
            if (!(name in want)) { bad = 1; next }
            if ($1 == want[name] || (allow_own && index(own, " " $1 " ") > 0)) { ok++; next }
            bad = 1
        }
        END { exit (bad || ok != need) ? 1 : 0 }'
}

pm_match_all() {
    _ma_src=$1
    [ -s "$_ma_src" ] || return 1
    _ma_exp=0
    set --
    for _check in $T_SCENES; do
        _ma_f="$T_DIR/$_check"
        [ ! -L "$_ma_f" ] && [ -f "$_ma_f" ] || return 1
        set -- "$@" "$_ma_f"
        _ma_exp=$((_ma_exp + 1))
    done
    [ "$_ma_exp" -gt 0 ] || return 1
    sha256sum "$_ma_src" "$@" 2>/dev/null | awk -v want_n="$_ma_exp" '
        NR == 1 { want = $1; next }
        { if ($1 != want) bad = 1; n++ }
        END { exit (bad || n != want_n) ? 1 : 0 }'
}

_PM_REV_NOOP=0
pm_thermal_revert_start() {
    _rev_mode=$1
    _PM_REV_NOOP=0
    pm_thermal_dir_check
    pm_resolve_scenes
    if [ ! -d "$T_BACK" ]; then
        [ ! -e "$T_BACK" ] && [ ! -L "$T_BACK" ] || return 1
        [ ! -e "$T_STAMP" ] && [ ! -e "$PM_DIR/.thermal_ts" ] || return 1
        set --
        for _s in $T_SCENES; do
            [ -e "$T_DIR/$_s" ] && set -- "$@" "$T_DIR/$_s"
        done
        if [ "$#" -gt 0 ] && pm_own_hashes; then
            if ! sha256sum "$@" 2>/dev/null | awk -v own="$PM_OWN_SHA" '
                { if (index(own, " " $1 " ") > 0) bad=1 }
                END { exit bad ? 1 : 0 }'; then
                PM_COMP=thermal pm_loge "revert: orphan module scene present"
                return 1
            fi
        fi
        if [ "$_rev_mode" = files-only ]; then _PM_REV_NOOP=1; return 0; fi
        _tw=0
        while [ "$(getprop init.svc.mi_thermald)" != running ] && [ "$_tw" -lt 30 ]; do
            _tst=$(getprop init.svc.mi_thermald)
            if [ "$_tst" != restarting ] && [ "$_tst" != starting ]; then
                start mi_thermald 2>/dev/null || true
            fi
            sleep 0.1 2>/dev/null || sleep 1
            _tw=$((_tw + 1))
        done
        [ "$(getprop init.svc.mi_thermald)" = running ] || return 1
        _PM_REV_NOOP=1
        return 0
    fi
    # Reject a partial/garbled scene list before using it for file operations.
    if [ -e "$T_BACK/scenes.list" ] || [ -L "$T_BACK/scenes.list" ]; then
        [ -f "$T_BACK/scenes.list" ] && [ ! -L "$T_BACK/scenes.list" ] &&
            awk '$0 !~ /^thermal-[A-Za-z0-9_.+-]+[.]conf$/ || seen[$0]++ {bad=1} END{exit(bad || !NR)}' "$T_BACK/scenes.list" || return 1
    fi
    pm_thermal_capture revert || return 1
    pm_scene_check before || { PM_COMP=thermal pm_loge "revert: scene conflict"; return 1; }
    pm_scenes_unlock
    # Collect absent orphans to remove and present scenes needing restore.
    _rev_rm=""
    _rev_check=""
    _rev_need=""
    for _s in $T_SCENES; do
        _dst="$T_DIR/$_s"
        if [ -f "$T_BACK/$_s.absent" ]; then
            [ -e "$_dst" ] && _rev_rm="$_rev_rm $_dst"
        elif [ -s "$T_BACK/$_s" ]; then
            if [ ! -f "$_dst" ]; then
                _rev_need="$_rev_need $_s"
            else
                _rev_check="$_rev_check $_dst"
            fi
        fi
    done
    if [ -n "$_rev_rm" ]; then
        pm_own_hashes || return 1
        if ! sha256sum $_rev_rm 2>/dev/null | awk -v own="$PM_OWN_SHA" '
            { if (index(own, " " $1 " ") == 0) bad=1; n++ }
            END { exit (bad || n==0) ? 1 : 0 }'; then
            PM_COMP=thermal pm_loge "revert: refused deleting non-module file"
            return 1
        fi
        rm -f $_rev_rm || return 1
    fi
    if [ -n "$_rev_check" ] && [ -s "$T_BACK/manifest.v2" ]; then
        _rev_diff=$(sha256sum $_rev_check 2>/dev/null | awk -v mf="$T_BACK/manifest.v2" '
            BEGIN { while ((getline line < mf) > 0) { split(line, a); if (a[2] !~ /\.absent$/) want[a[2]] = a[1] } }
            { name=$2; sub(/^.*\//, "", name); if (!(name in want) || $1 != want[name]) printf " %s", name }')
        _rev_need="$_rev_need $_rev_diff"
    elif [ -n "$_rev_check" ]; then
        for _dst in $_rev_check; do
            _s=${_dst##*/}
            cmp -s "$T_BACK/$_s" "$_dst" || _rev_need="$_rev_need $_s"
        done
    fi
    if [ -n "${_rev_need# }" ]; then
        _rstage="$T_DIR/.pm_r.$$"
        rm -rf "$_rstage"
        mkdir -p "$_rstage" || return 1
        _rev_srcs=""
        _rev_dsts=""
        for _s in $_rev_need; do
            _rev_srcs="$_rev_srcs $T_BACK/$_s"
            _rev_dsts="$_rev_dsts $T_DIR/$_s"
        done
        if ! { cp -p $_rev_srcs "$_rstage/" && mv -f "$_rstage"/* "$T_DIR/"; }; then
            rm -rf "$_rstage"
            return 1
        fi
        rmdir "$_rstage" 2>/dev/null || rm -rf "$_rstage"
        restorecon $_rev_dsts >/dev/null 2>&1 || true
    fi
    pm_scene_check after || { PM_COMP=thermal pm_loge "revert: post-restore verification failed"; return 1; }
    [ "$_rev_mode" = files-only ] && return 0
    pm_table_reload_begin revert
}
pm_thermal_revert_finish() {
    [ "$_PM_REV_NOOP" = 1 ] && return 0
    pm_table_reload_wait || return 1
    pm_scene_check after && [ "$(getprop init.svc.mi_thermald)" = running ] || return 1
    pm_retire_verified_backup
}
pm_retire_verified_backup() {
    rm -f "$T_STAMP" "$PM_DIR/.thermal_ts" "$PM_DIR/.thermal_captured" || return 1
    _retired="$T_BACK.retired.$$"
    [ ! -e "$_retired" ] && mv "$T_BACK" "$_retired" || return 1
    rm -rf "$_retired" || PM_COMP=thermal pm_logw "cleanup: retired snapshot retained"
    PM_COMP=thermal pm_logn "revert: stock tables restored"
}
pm_thermal_revert() {
    pm_thermal_revert_start && pm_thermal_revert_finish
}

_PM_SW_FAST=0
_PM_SW_MODE=""
_PM_SW_SRC=""
pm_thermal_swap_start() {
    _PM_SW_FAST=0
    _PM_SW_MODE=$(pm_thermal_table_key "$1")
    _PM_SW_SRC=$T_SRC/$_PM_SW_MODE/thermal-normal.conf
    _mode=$_PM_SW_MODE
    _source=$_PM_SW_SRC
    pm_thermal_dir_check
    pm_resolve_scenes
    pm_rom_supported && [ -s "$_source" ] && [ -d "$T_DIR" ] || return 1
    if [ "$(pm_cat "$T_STAMP")" = "$_mode" ] && [ -s "$T_ROOT/decrypt.txt" ] &&
       pm_backup_complete && pm_match_all "$_source"; then
        _PM_SW_FAST=1
        return 0
    fi
    pm_thermal_capture swap || return 1
    if [ "$_PM_JUST_CAPTURED" != 1 ]; then
        pm_backup_complete && pm_scene_check before || return 1
    fi
    pm_scenes_unlock
    _sstage="$T_DIR/.pm_s.$$"
    rm -rf "$_sstage" "$T_DIR"/.pm_s.$$.*
    mkdir -p "$_sstage" || return 1
    _sw_exp=0
    _dsts=""
    set --
    for _s in $T_SCENES; do
        set -- "$@" "$_sstage/$_s"
        _dsts="$_dsts $T_DIR/$_s"
        _sw_exp=$((_sw_exp + 1))
    done
    if [ "$_sw_exp" -gt 0 ] &&
       rm -f "$T_STAMP" &&
       tee "$@" < "$_source" >/dev/null &&
       chown root:system "$@" &&
       chmod 0444 "$@" &&
       sha256sum "$_source" "$@" 2>/dev/null | awk -v want_n="$_sw_exp" '
           NR == 1 { want = $1; next }
           { if ($1 != want) bad = 1; n++ }
           END { exit (bad || n != want_n) ? 1 : 0 }' &&
       mv -f "$_sstage"/* "$T_DIR/"; then
        rmdir "$_sstage" 2>/dev/null || rm -rf "$_sstage"
        restorecon "$T_DIR" $_dsts >/dev/null 2>&1 || true
        pm_scenes_lock
        if pm_atomic "$PM_DIR/.thermal_ts" "$(date +%s)"; then
            pm_table_reload_begin swap
            return 0
        fi
    fi
    rm -rf "$_sstage" "$T_DIR/.pianomax.$$"
    PM_COMP=thermal pm_loge "swap: failed, reverting"
    pm_thermal_revert || PM_COMP=thermal pm_loge "revert: retry required"
    return 1
}
pm_thermal_swap_finish() {
    [ "$_PM_SW_FAST" = 1 ] && return 0
    if pm_table_reload_wait &&
       pm_match_all "$_PM_SW_SRC" &&
       pm_atomic "$T_STAMP" "$_PM_SW_MODE"; then
        set -- $T_SCENES
        PM_COMP=thermal pm_logn "swap: deployed mode=$_PM_SW_MODE scenes=$#"
        return 0
    fi
    PM_COMP=thermal pm_loge "swap: verify failed, reverting"
    pm_thermal_revert || PM_COMP=thermal pm_loge "revert: retry required"
    return 1
}
pm_thermal_swap() {
    pm_thermal_swap_start "$1" && pm_thermal_swap_finish
}
