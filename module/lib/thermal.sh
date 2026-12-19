#!/system/bin/sh
# PianoMax • Copyright (C) 2026 ylx9000 • PolyForm Noncommercial 1.0.0
# Only thermal-normal.conf belongs to this module. Never mirror an ODM tree.
T_ROOT=/data/vendor/thermal
T_DIR=$T_ROOT/config
T_FILE=$T_DIR/thermal-normal.conf
T_SRC=$PM_DIR/thermal
T_STAMP=$PM_DIR/.thermal_mode
T_BACK=$PM_PERSIST/thermal

pm_is_own_table() {
    [ -s "$1" ] || return 1
    for _variant in "$T_SRC"/*/thermal-normal.conf; do
        cmp -s "$1" "$_variant" && return 0
    done
    return 1
}

pm_thermal_capture() {
    [ -f "$T_BACK/absent" ] && return 0
    if [ -s "$T_BACK/original" ]; then
        (cd "$T_BACK" && sha256sum -c checksum >/dev/null) || return 1
        return 0
    fi
    [ ! -e "$T_BACK" ] || return 1
    _tempdir=$T_BACK.tmp.$$
    mkdir -p "$PM_PERSIST" && mkdir -m 700 "$_tempdir" || return 1
    if [ -e "$T_FILE" ] && ! pm_is_own_table "$T_FILE"; then
        [ -s "$T_FILE" ] && cp -p "$T_FILE" "$_tempdir/original" &&
            cmp -s "$T_FILE" "$_tempdir/original" &&
            (cd "$_tempdir" && sha256sum original > checksum) || return 1
    else
        # Removing our own legacy override lets the vendor choose its baseline.
        touch "$_tempdir/absent" || return 1
    fi
    mv "$_tempdir" "$T_BACK"
}

pm_table_copy() {
    _tmp=$T_DIR/.pianomax.$$
    cp -p "$1" "$_tmp" && cmp -s "$1" "$_tmp" || return 1
    if [ "$2" = module ]; then
        chown root:system "$_tmp" && chmod 0444 "$_tmp" || return 1
    fi
    mv -f "$_tmp" "$T_FILE" && restorecon "$T_FILE" && cmp -s "$1" "$T_FILE"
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
    # Earlier releases pinned the entire directory. Only migrate identifiable
    # legacy installations, and never delete any unrelated configuration.
    if [ -f "$PM_DIR/.thermal_captured" ] || { [ ! -d "$T_BACK" ] && pm_is_own_table "$T_FILE"; }; then
        chattr -i "$T_DIR" "$T_FILE" 2>/dev/null || true
    fi
}

pm_thermal_revert() {
    if [ ! -d "$T_BACK" ]; then
        if ! pm_is_own_table "$T_FILE"; then
            rm -f "$T_STAMP" "$PM_DIR/.thermal_ts"
            return 0
        fi
        pm_legacy_unlock
        pm_thermal_capture || return 1
    fi
    pm_thermal_capture || return 1
    if pm_is_own_table "$T_FILE"; then
        if [ -f "$T_BACK/absent" ]; then
            rm -f "$T_FILE" || return 1
        else
            pm_table_copy "$T_BACK/original" original || return 1
        fi
    elif [ ! -e "$T_FILE" ] && [ -s "$T_BACK/original" ]; then
        pm_table_copy "$T_BACK/original" original || return 1
    elif [ -e "$T_FILE" ] && ! cmp -s "$T_FILE" "$T_BACK/original"; then
        PM_COMP=thermal pm_logw "revert: external file changed, keeping it"
    fi
    rm -f "$T_STAMP" "$PM_DIR/.thermal_ts"
    pm_table_reload || return 1
    rm -f "$PM_DIR/.thermal_captured" "$T_BACK/absent" "$T_BACK/original" "$T_BACK/checksum"
    rmdir "$T_BACK"
}

pm_thermal_swap() {
    _mode=$1
    _source=$T_SRC/$_mode/thermal-normal.conf
    pm_rom_supported && [ -s "$_source" ] && [ -d "$T_DIR" ] || return 1
    pm_legacy_unlock
    pm_thermal_capture || return 1
    if [ "$(pm_cat "$T_STAMP")" = "$_mode" ] &&
       [ -s "$T_ROOT/decrypt.txt" ] && cmp -s "$_source" "$T_FILE"; then
        return 0
    fi
    # A previous apply may have been followed by an external policy update.
    if ! pm_is_own_table "$T_FILE" && ! cmp -s "$T_FILE" "$T_BACK/original"; then
        if [ ! -f "$T_BACK/absent" ] || [ -e "$T_FILE" ]; then
            PM_COMP=thermal pm_loge "swap: external change, refusing to overwrite"
            return 1
        fi
    fi
    rm -f "$T_STAMP"
    if pm_atomic "$PM_DIR/.thermal_ts" "$(date +%s)" &&
       pm_table_copy "$_source" module && pm_table_reload &&
       cmp -s "$_source" "$T_FILE" && pm_atomic "$T_STAMP" "$_mode"; then
        return 0
    fi
    rm -f "$T_DIR/.pianomax.$$"
    PM_COMP=thermal pm_loge "swap: failed, reverting"
    pm_thermal_revert || PM_COMP=thermal pm_loge "revert: retry required"
    return 1
}
