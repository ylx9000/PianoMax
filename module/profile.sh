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

snap() {
    dir=$1; want=$2
    best=""; bestd=999999999
    for f in $(cat "$dir/scaling_available_frequencies" 2>/dev/null); do
        d=$((f > want ? f - want : want - f))
        if [ "$d" -lt "$bestd" ]; then bestd=$d; best=$f; fi
    done
    [ -n "$best" ] && echo "$best" || echo "$want"
}

snap_bus() {
    dir=$1; want=$2
    best=""; bestd=999999999
    for f in $(cat "$dir/available_frequencies" 2>/dev/null); do
        d=$((f > want ? f - want : want - f))
        if [ "$d" -lt "$bestd" ]; then bestd=$d; best=$f; fi
    done
    [ -n "$best" ] && echo "$best" || echo "$want"
}

preset_line() {
    line=$(grep "^$1	" "$PM_DIR/presets.txt" | head -n 1)
    [ -n "$line" ] || return 1
    echo "$line" | cut -f2-10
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
        *) k=overdrive ;;
    esac
    set -- $(preset_line "$k")
    printf '%s|%s|%s|%s|%s|%s|%s|%s|%s\n' "$1" "$2" "$3" "$4" "$5" "$6" "$7" "$8" "$9"
}

[ "$(getprop ro.product.device)" = "piano" ] || { echo "unsupported device: $(getprop ro.product.device)"; exit 1; }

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
        k=$(canon_key "$1") || { echo "usage: profile.sh [list|powersave|balanced|performance|extreme|overdrive]"; exit 1; }
        set -- $(preset_line "$k")
        name=$1; c0=$2; c6=$3; gl=$4; ddr=$5; llcc=$6; tc=$7; ts=$8; zn=$9

        c0=$(snap "$CFG/policy0" "$c0")
        c6=$(snap "$CFG/policy6" "$c6")
        ddr=$(snap_bus "$BUS/DDR" "$ddr")
        llcc=$(snap_bus "$BUS/LLCC" "$llcc")

        pm_enter profile
        # Undo preset-specific pins and tweaks when moving down to a lower-control tier.
        _cur_k=$(pm_preset_key)
        pm_logn "switch: from=$_cur_k to=$k target=$c0/$c6 gpu=$gl zones=$zn"
        if [ ! -f "$PM_OFF" ] && {
            { [ "$zn" = kernel ] && { [ "$(pm_zones_kernel)" = no ] || [ -f "$PM_DIR/.module_tweaks" ]; }; } ||
            { [ "$_cur_k" = overdrive ] && [ "$k" != overdrive ]; } ||
            { [ "$_cur_k" = extreme ] && [ "$k" = performance ]; }
        }; then
            sh "$PM_DIR/restore.sh" >/dev/null || { echo err:restore_failed; exit 1; }
        fi
        pm_save_profile "$name" "$c0" "$c6" "$gl" "$ddr" "$llcc" "$tc" "$ts" "$zn" ||
            { echo err:config; exit 1; }
        if [ "$k" = overdrive ]; then
            pm_atomic "$PM_NOLIMIT" 1
            pm_atomic "$PM_CPUIDLE" 1
            pm_atomic "$PM_JOYOSE" 1
            pm_atomic "$PM_MIN_TARGET" "$c0 $c6"
            pm_atomic "$PM_GPU_MINP" 0
        elif [ "$k" = extreme ]; then
            rm -f "$PM_NOLIMIT" "$PM_CPUIDLE" "$PM_JOYOSE"
            pm_atomic "$PM_MIN_TARGET" "2400000 2841600"
            pm_atomic "$PM_GPU_MINP" 3
        elif [ "$k" = performance ]; then
            rm -f "$PM_NOLIMIT" "$PM_CPUIDLE" "$PM_JOYOSE"
            pm_atomic "$PM_MIN_TARGET" "1555200 1958400"
            pm_atomic "$PM_GPU_MINP" 6
        else
            rm -f "$PM_NOLIMIT" "$PM_CPUIDLE" "$PM_JOYOSE" "$PM_MIN_TARGET" "$PM_GPU_MINP"
        fi
        rm -f "$PM_DIR/.gov"
        if [ -f "$PM_OFF" ]; then echo "ok:$name (switched_off)"; exit 0; fi
        sh "$PM_DIR/tune.sh" apply ;;
esac
