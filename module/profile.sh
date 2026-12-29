#!/system/bin/sh
# PianoMax - preset switcher
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.
#
#   sh profile.sh                  print active preset
#   sh profile.sh list             list all five presets
#   sh profile.sh <name>           powersave | balanced | performance | extreme | overdrive

. "$(dirname "$0")/lib/common.sh"
PM_COMP=profile

snap_var() {
    dir=$1; want=$2
    best=""; bestd=999999999
    _sf_list=""
    pm_ladder_var "$dir"
    _sf_list=$PM_LADDER_VAL
    for f in $_sf_list; do
        pm_num "$f" || continue
        d=$((f > want ? f - want : want - f))
        if [ "$d" -lt "$bestd" ]; then bestd=$d; best=$f; fi
    done
    if [ -n "$best" ]; then PM_SNAP_VAL=$best; else PM_SNAP_VAL=$want; fi
}
snap() { snap_var "$1" "$2"; echo "$PM_SNAP_VAL"; }

snap_bus_var() {
    dir=$1; want=$2
    best=""; bestd=999999999
    _sb_list=""
    pm_get _sb_list "$dir/available_frequencies"
    for f in $_sb_list; do
        pm_num "$f" || continue
        d=$((f > want ? f - want : want - f))
        if [ "$d" -lt "$bestd" ]; then bestd=$d; best=$f; fi
    done
    if [ -n "$best" ]; then PM_SNAP_VAL=$best; else PM_SNAP_VAL=$want; fi
}
snap_bus() { snap_bus_var "$1" "$2"; echo "$PM_SNAP_VAL"; }

preset_line_vars() {
    while IFS='	' read -r _pk _p2 _p3 _p4 _p5 _p6 _p7 _p8 _p9 _p10; do
        [ "$_pk" = "$1" ] || continue
        PL_NAME=$_p2; PL_C0=$_p3; PL_C6=$_p4; PL_GL=$_p5; PL_DDR=$_p6; PL_LLCC=$_p7; PL_TC=$_p8; PL_TS=$_p9; PL_ZN=$_p10
        return 0
    done < "$PM_DIR/presets.txt"
    return 1
}
preset_line() {
    preset_line_vars "$1" || return 1
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$PL_NAME" "$PL_C0" "$PL_C6" "$PL_GL" "$PL_DDR" "$PL_LLCC" "$PL_TC" "$PL_TS" "$PL_ZN"
}

canon_key() {
    case "$1" in
        powersave)   echo powersave ;;
        balanced)    echo balanced ;;
        performance) echo performance ;;
        extreme)     echo extreme ;;
        overdrive)   echo overdrive ;;
        *)           return 1 ;;
    esac
}

show() {
    n=$(pm_profile_name)
    case "$n" in
        省电) k=powersave ;; 均衡) k=balanced ;; 性能) k=performance ;; 极限) k=extreme ;; 狂暴) k=overdrive ;;
        *) k=balanced ;;
    esac
    set -- $(preset_line "$k")
    printf '%s|%s|%s|%s|%s|%s|%s|%s|%s\n' "$1" "$2" "$3" "$4" "$5" "$6" "$7" "$8" "$9"
}

[ "$(getprop ro.product.device)" = "piano" ] || { echo "unsupported device: $(getprop ro.product.device)"; exit 1; }

case "$1" in
    powersave|balanced|performance|extreme|overdrive)
        if [ -x "$PM_DIR/bin/pm-fast" ]; then
            exec "$PM_DIR/bin/pm-fast" profile "$1"
        fi ;;
esac

case "$1" in
    "")
        show
        ;;
    list)
        for k in powersave balanced performance extreme overdrive; do
            set -- $(preset_line "$k")
            a=$(snap "$CFG/policy0" "$2")
            b=$(snap "$CFG/policy6" "$3")
            d=$(snap_bus "$BUS/DDR" "$5")
            l=$(snap_bus "$BUS/LLCC" "$6")
            echo "$k|$1|$a|$b|$4|$d|$l|$7|$8|$9"
        done
        ;;
    *)
        case "$1" in
            powersave|balanced|performance|extreme|overdrive) k=$1 ;;
            *) echo "usage: profile.sh [list|powersave|balanced|performance|extreme|overdrive]"; exit 1 ;;
        esac
        preset_line_vars "$k" || { echo err:config; exit 1; }
        name=$PL_NAME; c0=$PL_C0; c6=$PL_C6; gl=$PL_GL; ddr=$PL_DDR; llcc=$PL_LLCC; tc=$PL_TC; ts=$PL_TS; zn=$PL_ZN

        snap_var "$CFG/policy0" "$c0"; c0=$PM_SNAP_VAL
        snap_var "$CFG/policy6" "$c6"; c6=$PM_SNAP_VAL
        snap_bus_var "$BUS/DDR" "$ddr"; ddr=$PM_SNAP_VAL
        snap_bus_var "$BUS/LLCC" "$llcc"; llcc=$PM_SNAP_VAL

        pm_enter profile "$k"
        if [ "$(pm_cat "$PM_PROFILE")" = "$name" ] &&
           { [ "$k" = overdrive ] || [ "$(pm_cat "$PM_ZONES")" != "$zn" ]; } &&
           [ ! -f "$PM_STAGE" ] && [ ! -f "$PM_DIR/.tripped" ] &&
           [ ! -f "$PM_OFF" ] && pm_config_valid && pm_guard_healthy; then
            echo ok:unchanged
            exit 0
        fi
        if [ "$k" = overdrive ] && [ ! -f "$PM_OFF" ]; then
            pm_build_zone_cache
            PM_TRIPC=$tc; PM_TRIPS=$ts; ZONES_KERNEL=module
            if [ -f "$PM_DIR/.nolimit_optout" ]; then
                pm_thermal_ready || { echo err:cooling; exit 2; }
            else
                pm_sample || { echo err:cooling; exit 2; }
            fi
        fi
        pm_policy_batch_begin
        # Undo preset-specific pins and tweaks when moving down to a lower-control tier.
        pm_preset_key_var; _cur_k=$PM_CTX_KEY
        pm_zones_kernel_var; _cur_zk=$PM_CTX_ZONES_KERNEL
        pm_logn "switch: from=$_cur_k to=$k target=$c0/$c6 gpu=$gl zones=$zn"
        if [ ! -f "$PM_OFF" ]; then
            if [ "$zn" = kernel ] && { [ "$_cur_zk" = no ] || [ -f "$PM_DIR/.module_tweaks" ]; }; then
                PM_KEEP_TARGET_SNAPS=1 PM_POLICY_BATCH_INHERIT=1 sh "$PM_DIR/restore.sh" >/dev/null || { echo err:restore_failed; exit 1; }
            elif [ "$zn" = module ] && {
                { [ "$_cur_k" = overdrive ] && [ "$k" != overdrive ]; } ||
                { [ "$_cur_k" = extreme ] && [ "$k" = performance ]; }
            }; then
                . "$PM_DIR/lib/apply.sh"
                if ! pm_downgrade_tier "$_cur_k" "$k"; then
                    pm_logw "downgrade_fallback: full restore from=$_cur_k to=$k"
                    PM_POLICY_BATCH_INHERIT=1 sh "$PM_DIR/restore.sh" >/dev/null || { echo err:restore_failed; exit 1; }
                fi
            fi
        fi
        pm_save_profile "$name" "$c0" "$c6" "$gl" "$ddr" "$llcc" "$tc" "$ts" "$zn" ||
            { echo err:config; exit 1; }
        if [ "$k" = overdrive ]; then
            _nl_default=1
            if [ -f "$PM_DIR/.nolimit_optout" ] || [ "$(pm_cat "$PM_NOLIMIT")" = 0 ]; then _nl_default=0; fi
            pm_atomic "$PM_NOLIMIT" "$_nl_default" || { echo err:config; exit 1; }
            pm_atomic "$PM_JOYOSE" 1
            if [ -f "$PM_DIR/.cooler_optout" ]; then
                rm -f "$PM_COOLER_LOCK" "$PM_CPUIDLE"
                pm_atomic "$PM_MIN_TARGET" "1152000 1401600"
                pm_atomic "$PM_GPU_MINP" 12
            else
                pm_atomic "$PM_COOLER_LOCK" 1 || { echo err:config; exit 1; }
                pm_atomic "$PM_CPUIDLE" 1
                pm_atomic "$PM_MIN_TARGET" "$c0 $c6"
                pm_atomic "$PM_GPU_MINP" 0
            fi
        elif [ "$k" = extreme ]; then
            rm -f "$PM_NOLIMIT" "$PM_COOLER_LOCK" "$PM_CPUIDLE" "$PM_JOYOSE"
            pm_atomic "$PM_MIN_TARGET" "1152000 1401600"
            pm_atomic "$PM_GPU_MINP" 12
        elif [ "$k" = performance ]; then
            rm -f "$PM_NOLIMIT" "$PM_COOLER_LOCK" "$PM_CPUIDLE" "$PM_JOYOSE"
            pm_atomic "$PM_MIN_TARGET" "748800 1017600"
            pm_atomic "$PM_GPU_MINP" 12
        else
            rm -f "$PM_NOLIMIT" "$PM_COOLER_LOCK" "$PM_CPUIDLE" "$PM_JOYOSE" "$PM_MIN_TARGET" "$PM_GPU_MINP"
        fi
        rm -f "$PM_DIR/.gov"
        if [ -f "$PM_OFF" ]; then echo "ok:$name (switched_off)"; exit 0; fi
        # Inline tune.sh apply to avoid spawning an extra shell and re-sourcing libs.
        PM_COMP=ui
        . "$PM_DIR/lib/apply.sh"
        if [ -f "$PM_DIR/.restore_pending" ] || [ -f "$PM_DIR/.ota_detected" ] || [ -f "$PM_DIR/.applying" ]; then
            touch "$PM_OFF" || exit 1
            pm_guard_stop && sh "$PM_DIR/restore.sh" >/dev/null || { echo err:restore_failed; exit 1; }
            rm -f "$PM_DIR/.applying"
            echo ok:off
            exit 0
        fi
        if [ -f "$PM_STAGE" ] || [ -f "$PM_DIR/.tripped" ]; then
            pm_guard_start || { echo err:guard; exit 1; }
            echo err:cooling
            exit 2
        fi
        if ! touch "$PM_DIR/.applying" || ! pm_apply_all || ! pm_guard_start || ! rm -f "$PM_DIR/.applying"; then
            pm_loge "apply_fail: fails=$PM_FAILS"
            pm_atomic "$PM_DIR/.tripped" "${PM_REJECT:-apply_failed}"
            PM_POLICY_BATCH_INHERIT=1 sh "$PM_DIR/restore.sh" >/dev/null || { echo err:restore_failed; exit 1; }
            rm -f "$PM_DIR/.applying"
            pm_guard_start >/dev/null
            case "$PM_REJECT" in
                silicon|gpu|ddr|skin|sensors) echo err:cooling; exit 2 ;;
            esac
            echo err:apply_failed
            exit 1
        fi
        pm_policy_batch_end || true
        if [ "$PM_FAILS" -gt 0 ]; then echo "warn:partial:$PM_FAILS"; exit 0; fi
        echo ok:on ;;
esac
