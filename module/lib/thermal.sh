#!/system/bin/sh
# PianoMax - thermal policy table manager
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.

[ -n "${PM_DIR:-}" ] || . "$(dirname "$0")/common.sh"
: "${PM_COMP:=thermal}"

T_DIR=/data/vendor/thermal/config
PM_CHATTR=""
if command -v chattr >/dev/null 2>&1; then PM_CHATTR=1; fi
export PM_CHATTR
T_ROOT=/data/vendor/thermal
T_SRC="$PM_DIR/thermal"
T_STAMP="$PM_DIR/.thermal_mode"
T_VENDOR=/odm/etc

pm_is_own_table() {
    _pio=$1
    [ -f "$_pio" ] || return 1
    _pioh=$(md5sum "$_pio" 2>/dev/null | cut -d' ' -f1)
    [ -n "$_pioh" ] || return 1
    for _piot in "$T_SRC"/*/*.conf; do
        [ -f "$_piot" ] || continue
        [ "$(md5sum "$_piot" 2>/dev/null | cut -d' ' -f1)" = "$_pioh" ] && return 0
    done
    return 1
}

# Include nanoseconds and byte size so same-second daemon reloads register.
pm_stat_sig() {
    stat -c "%y:%s" "$1" 2>/dev/null
}

pm_thermal_capture() {
    [ -d "$T_DIR" ] || { pm_logw "table_swap: no config dir $T_DIR, unavailable"; return 1; }
    if [ -f "$PM_DIR/.thermal_captured" ]; then
        [ -d "$PM_DIR/.thermal_orig" ] && [ -n "$(ls "$PM_DIR/.thermal_orig" 2>/dev/null)" ] && return 0
        rm -f "$PM_DIR/.thermal_captured"
    fi
    mkdir -p "$PM_DIR/.thermal_orig" || return 1
    n=0
    # Snapshot immutable vendor tables from /odm/etc first, then any extras in T_DIR.
    for f in "$T_VENDOR"/thermal*.conf; do
        [ -f "$f" ] || continue
        b=$(basename "$f")
        cp "$f" "$PM_DIR/.thermal_orig/$b" 2>/dev/null && n=$((n + 1))
    done
    for f in "$T_DIR"/*; do
        [ -f "$f" ] || continue
        b=$(basename "$f")
        [ -f "$PM_DIR/.thermal_orig/$b" ] && continue
        if pm_is_own_table "$f"; then
            pm_logd "capture: skipped our own table in $b"
            continue
        fi
        cp "$f" "$PM_DIR/.thermal_orig/$b" 2>/dev/null && n=$((n + 1))
    done
    chown -R root:system "$PM_DIR/.thermal_orig" 2>/dev/null
    chmod -R 660 "$PM_DIR/.thermal_orig" 2>/dev/null
    [ "$n" -gt 0 ] || { pm_logd "capture: nothing to capture yet, will retry"; return 1; }
    echo "$n" > "$PM_DIR/.thermal_captured"
    pm_logn "capture: vendor tables n=$n"
    return 0
}

pm_thermal_swap() {
    mode=$1
    [ -d "$T_SRC/$mode" ] || { pm_loge "swap: no table variant for $mode"; return 1; }
    for rival in /data/adb/modules/*/[Ss]ystem/vendor/thermal/config/*.conf \
                 /data/adb/modules/*/[Ss]ystem/vendor/etc/thermal*.conf; do
        [ -f "$rival" ] || continue
        case "$rival" in *"/pianomax/"*) continue ;; esac
        pm_logw "swap: rival table in $rival may shadow ours (mount order)"
    done
    pm_thermal_capture || return 1
    chattr -R -i "$T_DIR" 2>/dev/null
    cp_ok=1
    for f in "$T_SRC/$mode"/*.conf; do
        [ -f "$f" ] || continue
        cp "$f" "$T_DIR/$(basename "$f")" || { cp_ok=0; break; }
        [ "$(wc -c < "$T_DIR/$(basename "$f")" 2>/dev/null)" = "$(wc -c < "$f")" ] || { cp_ok=0; break; }
        chmod 444 "$T_DIR/$(basename "$f")" 2>/dev/null
        chown root:system "$T_DIR/$(basename "$f")" 2>/dev/null
    done
    if [ "$cp_ok" != "1" ]; then
        rm -f "$T_STAMP" "$PM_DIR/.thermal_ts"
        pm_loge "swap: copy FAILED for $mode, stamp cleared (guard keeps re-pinning)"
        return 1
    fi
    restorecon -DFR "$T_DIR" 2>/dev/null
    t_before=$(pm_stat_sig "$T_ROOT/decrypt.txt")
    # Record restart epoch before bouncing mi_thermald so guard can verify decrypt.txt >= .thermal_ts.
    date +%s > "$PM_DIR/.thermal_ts" 2>/dev/null
    setprop ctl.restart mi_thermald 2>/dev/null || { stop mi_thermald 2>/dev/null; start mi_thermald 2>/dev/null; }
    if pm_thermal_verify "$mode" "$t_before"; then
        echo "$mode" > "$T_STAMP"
    else
        rm -f "$T_STAMP"
        pm_loge "swap: verify FAILED, stamp withheld (guard keeps re-pinning)"
    fi
    # Pin immutable to prevent cloud/powerkeeper overwrites.
    chattr -R +i "$T_DIR" 2>/dev/null
}

pm_thermal_revert() {
    _polls=${1:-2}
    chattr -R -i "$T_DIR" 2>/dev/null
    if [ ! -f "$PM_DIR/.thermal_captured" ]; then
        _has_ours=0
        for f in "$T_DIR"/*.conf; do
            [ -f "$f" ] || continue
            if pm_is_own_table "$f"; then _has_ours=1; break; fi
        done
        if [ "$_has_ours" = "0" ]; then
            rm -f "$T_STAMP" "$PM_DIR/.thermal_ts"
            return 0
        fi
        _rec=0
        for f in "$T_VENDOR"/thermal*.conf; do
            [ -f "$f" ] || continue
            b=$(basename "$f")
            cp "$f" "$T_DIR/$b" 2>/dev/null || continue
            chmod 444 "$T_DIR/$b" 2>/dev/null
            chown root:system "$T_DIR/$b" 2>/dev/null
            _rec=$((_rec + 1))
        done
        for f in "$T_DIR"/*.conf; do
            [ -f "$f" ] || continue
            if pm_is_own_table "$f"; then
                rm -f "$f"
                pm_logn "revert: removed orphan module table $(basename "$f")"
            fi
        done
        rm -f "$T_STAMP" "$PM_DIR/.thermal_ts"
        restorecon -DFR "$T_DIR" 2>/dev/null
        tb=$(pm_stat_sig "$T_ROOT/decrypt.txt")
        setprop ctl.restart mi_thermald 2>/dev/null || { stop mi_thermald 2>/dev/null; start mi_thermald 2>/dev/null; }
        pm_thermal_verify vendor "$tb" "$_polls" || true
        pm_logn "revert: recovered without snapshot (vendor=$_rec)"
        return 0
    fi
    if [ ! -d "$PM_DIR/.thermal_orig" ] || [ -z "$(ls "$PM_DIR/.thermal_orig" 2>/dev/null)" ]; then
        chattr -R -i "$T_DIR" 2>/dev/null
        for f in "$T_DIR"/*.conf; do
            [ -f "$f" ] || continue
            if pm_is_own_table "$f"; then
                rm -f "$f"
                pm_logn "revert: removed our pinned table $(basename "$f")"
            fi
        done
        pm_loge "revert: REFUSED, vendor snapshot missing or empty"
        return 1
    fi
    chattr -R -i "$T_DIR" 2>/dev/null
    _restored=0
    for f in "$PM_DIR/.thermal_orig"/*; do
        [ -f "$f" ] || continue
        b=$(basename "$f")
        if pm_is_own_table "$f"; then
            pm_logw "snapshot: dropping contaminated entry $b"
            rm -f "$f"
            continue
        fi
        cp "$f" "$T_DIR/$b"
        chmod 444 "$T_DIR/$b" 2>/dev/null
        chown root:system "$T_DIR/$b" 2>/dev/null
        _restored=$((_restored + 1))
    done
    if [ "$_restored" -eq 0 ]; then
        for f in "$T_VENDOR"/thermal*.conf; do
            [ -f "$f" ] || continue
            b=$(basename "$f")
            cp "$f" "$T_DIR/$b" 2>/dev/null || continue
            cp "$f" "$PM_DIR/.thermal_orig/$b" 2>/dev/null || true
            chmod 444 "$T_DIR/$b" 2>/dev/null
            chown root:system "$T_DIR/$b" 2>/dev/null
            _restored=$((_restored + 1))
        done
        [ "$_restored" -gt 0 ] && pm_logn "snapshot: recovered n=$_restored table(s) from $T_VENDOR"
    fi
    for f in "$T_DIR"/*.conf; do
        [ -f "$f" ] || continue
        [ -f "$PM_DIR/.thermal_orig/$(basename "$f")" ] || {
            rm -f "$f"
            pm_logn "revert: removed non-vendor table $(basename "$f")"
        }
    done
    rm -f "$T_STAMP" "$PM_DIR/.thermal_ts"
    restorecon -DFR "$T_DIR" 2>/dev/null
    tb=$(pm_stat_sig "$T_ROOT/decrypt.txt")
    setprop ctl.restart mi_thermald 2>/dev/null || { stop mi_thermald 2>/dev/null; start mi_thermald 2>/dev/null; }
    rm -f "$PM_DIR/.thermal_captured"
    pm_thermal_verify vendor "$tb" "$_polls" || true
    pm_logn "revert: vendor tables restored"
}

pm_thermal_verify() {
    mode=$1; before=$2; polls=${3:-10}
    [ -f "$T_ROOT/decrypt.txt" ] || { pm_logd "verify: no decrypt.txt, swap accepted unverified"; return 0; }
    i=0
    while [ "$i" -lt $((polls * 4)) ]; do
        sleep 0.25
        after=$(pm_stat_sig "$T_ROOT/decrypt.txt")
        if [ -n "$after" ] && [ "$after" != "$before" ]; then
            pm_logn "verify: daemon reloaded table=$mode polls=$((i + 1))"
            return 0
        fi
        i=$((i + 1))
    done
    pm_logw "verify: no reload detected after restart table=$mode waited_s=$polls"
    return 1
}

# Only scenario names (e.g. thermal-normal.conf) belong in T_DIR; placing
# thermal-map.conf there causes mi_thermald to reject loading.