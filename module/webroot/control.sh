#!/system/bin/sh
# PianoMax - WebUI control surface
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.
#
#   control.sh snapshot [full|snapshot] -> key=value status lines
#   control.sh set <key> <value>        -> ok:<val> | warn:clamped:<val> | err:<reason>
#   control.sh toggle                   -> ok:on | ok:off
#   control.sh apply | restore          -> full pass
#   control.sh presets                  -> tab-parsed preset list

PM_DIR=$(cd "${0%/*}/.." 2>/dev/null && pwd)
MODDIR=$PM_DIR
. "$MODDIR/lib/common.sh"
PM_COMP=ui

pm_device_gate() {
    case "$1" in
        snapshot | presets) return 0 ;;
    esac
    [ "$(getprop ro.product.device)" = "piano" ] || { echo "err:unsupported_device"; exit 2; }
}
pm_device_gate "${1:-}"

node_of() {
    case "$1" in
        min_free)      echo /proc/sys/vm/min_free_kbytes ;;
        extfrag)       echo /proc/sys/vm/extfrag_threshold ;;
        proact)        echo /proc/sys/vm/compaction_proactiveness ;;
        min_ttl)       echo /sys/kernel/mm/lru_gen/min_ttl_ms ;;
        slice)         echo /sys/kernel/debug/sched/base_slice_ns ;;
        mig)           echo /sys/kernel/debug/sched/migration_cost_ns ;;
        uclamp_min)    echo /dev/cpuctl/top-app/cpu.uclamp.min ;;
        bg_max)        echo /dev/cpuctl/background/cpu.uclamp.max ;;
        rtdef)         echo /proc/sys/kernel/sched_util_clamp_min_rt_default ;;
        boost_ms)      echo /proc/sys/walt/input_boost/input_boost_ms ;;
        edboost)       echo /proc/sys/walt/sched_ed_boost ;;
        gpu_idle)      echo "$GPU/idle_timer" ;;
        gpu_ifpc)      echo "$GPU/ifpc" ;;
        gpu_minp)      echo "$GPU/min_pwrlevel" ;;
        gpu_lvl)       echo "$GPU/max_pwrlevel" ;;
        ddr)           echo "$BUS/DDR/soc:qcom,memlat:ddr:prime/min_freq" ;;
        llcc)          echo "$BUS/LLCC/soc:qcom,memlat:llcc:prime/min_freq" ;;
        *)             return 1 ;;
    esac
}

bounds() {
    case "$1" in
        min_free)   echo "8192 131072" ;;
        extfrag)    echo "0 1000" ;;
        proact)     echo "0 100" ;;
        min_ttl)    echo "0 5000" ;;
        slice)      echo "500000 10000000" ;;
        mig)        echo "50000 2000000" ;;
        uclamp_min) echo "0 100" ;;
        bg_max)     echo "0 100" ;;
        rtdef)      echo "0 1024" ;;
        boost_ms)   echo "0 2000" ;;
        edboost)    echo "0 100" ;;
        gpu_idle)   echo "80 10000000" ;;
        gpu_ifpc)   echo "0 1" ;;
        gpu_minp)   echo "0 13" ;;   # kgsl-3d0 num_pwrlevels=14 (0..13, 1100..160 MHz)
        gpu_lvl)    echo "0 12" ;;   # bounded by default min_pwrlevel=12
        ddr)        echo "547000 4761000" ;;
        llcc)       echo "350000 1211000" ;;
        *)          echo "0 0" ;;
    esac
}

# Source status.sh directly in-process to skip an extra sh fork per poll.
cmd_snapshot() { . "$MODDIR/status.sh" "$1"; }

cmd_set() {
    k=$1; v=$2
    [ -n "$k" ] && [ -n "$v" ] || { echo "err:missing"; exit 2; }
    [ -f "$PM_OFF" ] && { echo "err:switched_off"; exit 2; }

    case "$k" in
        cpu_max0|cpu_max6)
            pm_num "$v" || { echo "err:not_a_number"; exit 2; }
            # Keep exact ladder hits untouched; only snap off-ladder requests.
            if [ "$k" = "cpu_max0" ]; then
                [ "$v" -ge 556800 ] && [ "$v" -le 3532800 ] || { echo "err:out_of_range"; exit 2; }
                case " $(pm_ladder "$CFG/policy0" 2>/dev/null) " in
                    *" $v "*) ;;
                    *) v=$(pm_step_down "$CFG/policy0" "$v" 100) ;;
                esac
                b6=$(pm_base6); echo "$v $b6" > "$PM_TARGET"
            else
                [ "$v" -ge 1017600 ] && [ "$v" -le 4320000 ] || { echo "err:out_of_range"; exit 2; }
                case " $(pm_ladder "$CFG/policy6" 2>/dev/null) " in
                    *" $v "*) ;;
                    *) v=$(pm_step_down "$CFG/policy6" "$v" 100) ;;
                esac
                b0=$(pm_base0); echo "$b0 $v" > "$PM_TARGET"
            fi
            rm -f "$PM_STAGE"
            a=$(pm_hold0); b=$(pm_hold6)
            for i in 0 1 2 3 4 5; do echo "cpu$i $a" > "$TM/cpu_limits" 2>/dev/null; done
            for i in 6 7; do echo "cpu$i $b" > "$TM/cpu_limits" 2>/dev/null; done
            echo "$a" > "$CFG/policy0/scaling_max_freq" 2>/dev/null
            echo "$b" > "$CFG/policy6/scaling_max_freq" 2>/dev/null
            r0=""; IFS= read -r r0 < "$CFG/policy0/scaling_max_freq" 2>/dev/null
            r6=""; IFS= read -r r6 < "$CFG/policy6/scaling_max_freq" 2>/dev/null
            pm_logn "target_set: c0=$a c6=$b readback=$r0/$r6"
            echo "ok:$a $b"; exit 0 ;;
        gov)
            case "$v" in
                performance|walt|schedutil|powersave)
                    echo "$v" > "$PM_DIR/.gov"
                    echo "$v" > "$CFG/policy0/scaling_governor" 2>/dev/null
                    echo "$v" > "$CFG/policy6/scaling_governor" 2>/dev/null
                    g0=""; g6=""
                    IFS= read -r g0 < "$CFG/policy0/scaling_governor" 2>/dev/null
                    IFS= read -r g6 < "$CFG/policy6/scaling_governor" 2>/dev/null
                    if [ "$g0" != "$v" ] || [ "$g6" != "$v" ]; then
                        pm_loge "governor_set: REJECTED v=$v kernel_kept=$g0/$g6"
                        echo "err:gov_rejected"
                        exit 2
                    fi
                    pm_logn "governor_set: v=$v"
                    echo "ok:$v"; exit 0 ;;
                *) echo "err:bad_governor"; exit 2 ;;
            esac ;;
        trip|trip_skin)
            pm_num "$v" || { echo "err:not_a_number"; exit 2; }
            cur=$(cat "$PM_TRIP" 2>/dev/null || echo "105000 60000")
            a=$(echo "$cur" | cut -d' ' -f1); b=$(echo "$cur" | cut -d' ' -f2)
            pm_num "$a" || a=105000; pm_num "$b" || b=60000
            if [ "$k" = "trip" ]; then
                [ "$v" -ge 85000 ] && [ "$v" -le 110000 ] || { echo "err:out_of_range"; exit 2; }
                a=$v
            else
                [ "$v" -ge 45000 ] && [ "$v" -le 75000 ] || { echo "err:out_of_range"; exit 2; }
                b=$v
            fi
            echo "$a $b" > "$PM_TRIP"; echo "ok:$a $b"; exit 0 ;;
        watchdog)
            pm_num "$v" || { echo "err:not_a_number"; exit 2; }
            [ "$v" -ge 60000 ] && [ "$v" -le 600000 ] || { echo "err:out_of_range"; exit 2; }
            settings put global watchdog_timeout_millis "$v" 2>/dev/null
            got=$(settings get global watchdog_timeout_millis 2>/dev/null)
            [ "$got" = "$v" ] || { echo "err:readback_$got"; exit 3; }
            echo "ok:$v"; exit 0 ;;
        refresh)
            pm_num "$v" || { echo "err:not_a_number"; exit 2; }
            [ "$v" -ge 60 ] && [ "$v" -le 144 ] || { echo "err:out_of_range"; exit 2; }
            settings put secure user_refresh_rate "$v" 2>/dev/null
            settings put secure miui_refresh_rate "$v" 2>/dev/null
            got=$(settings get secure user_refresh_rate 2>/dev/null)
            [ "$got" = "$v" ] || { echo "err:readback_$got"; exit 3; }
            echo "$v" > "$PM_DIR/.refresh_cache" 2>/dev/null
            echo "ok:$v"; exit 0 ;;
        zones)
            . "$MODDIR/lib/apply.sh"
            . "$MODDIR/lib/thermal.sh"
            _had_z=0; _prev_z=""
            [ -f "$PM_ZONES" ] && { _had_z=1; IFS= read -r _prev_z < "$PM_ZONES" 2>/dev/null; }
            case "$v" in
                on)
                    echo "module" > "$PM_ZONES"
                    disable_compute_zones >/dev/null 2>&1
                    case "$(pm_profile_name)" in
                        省电) _pk=powersave ;; 均衡) _pk=balanced ;; 性能) _pk=performance ;; *) _pk=extreme ;;
                    esac
                    [ -d "$PM_DIR/thermal/$_pk" ] && pm_thermal_swap "$_pk" >/dev/null 2>&1 || true
                    ;;
                off)
                    echo "kernel" > "$PM_ZONES"
                    disable_compute_zones >/dev/null 2>&1
                    [ -f "$PM_DIR/.thermal_mode" ] && pm_thermal_revert 2 >/dev/null 2>&1 || true
                    ;;
                *)   echo "err:bad_value"; exit 2 ;;
            esac
            PM_SPOOF_STATE="$PM_DIR/.spoof"
            if ! apply_temp_spoof >/dev/null 2>&1; then
                if [ "$_had_z" = "1" ]; then echo "$_prev_z" > "$PM_ZONES"; else rm -f "$PM_ZONES"; fi
                disable_compute_zones >/dev/null 2>&1
                echo "err:spoof_apply"; exit 2
            fi
            echo "ok:$v" ; exit 0 ;;
        spoof)
            . "$MODDIR/lib/apply.sh"
            PM_SPOOF_STATE="$PM_DIR/.spoof"
            _had_sp=0; _prev_sp=""
            [ -f "$PM_DIR/.spoof" ] && { _had_sp=1; IFS= read -r _prev_sp < "$PM_DIR/.spoof" 2>/dev/null; }
            case "$v" in
                off)    rm -f "$PM_DIR/.spoof" ;;
                lock)   echo "lock"   > "$PM_DIR/.spoof" ;;
                normal) echo "normal" > "$PM_DIR/.spoof" ;;
                max|on) echo "max"    > "$PM_DIR/.spoof" ;;
                *)      echo "err:bad_value"; exit 2 ;;
            esac
            if ! apply_temp_spoof >/dev/null 2>&1; then
                if [ "$_had_sp" = "1" ]; then echo "$_prev_sp" > "$PM_DIR/.spoof"; else rm -f "$PM_DIR/.spoof"; fi
                echo "err:spoof_apply"; exit 2
            fi
            echo "ok:$v"
            exit 0 ;;
    esac

    if [ "$k" = "gpu_lvl" ]; then
        pm_num "$v" || { echo "err:not_a_number"; exit 2; }
        [ "$v" -ge 0 ] && [ "$v" -le 12 ] || { echo "err:out_of_range"; exit 2; }
        lvl=$(node_of gpu_lvl)
        echo 12 > "$GPU/min_pwrlevel" 2>/dev/null
        pm_wr "$lvl" "$v" || { echo "err:write"; exit 3; }
        echo "$v" > "$PM_GPU"
        got=$(cat "$lvl" 2>/dev/null)
        [ "$got" = "$v" ] || { echo "warn:clamped:$got"; exit 0; }
        echo "ok:$v"; exit 0
    fi
    node=$(node_of "$k") || { echo "err:unknown_key"; exit 2; }
    pm_num "$v" || { echo "err:not_a_number"; exit 2; }
    set -- $(bounds "$k")
    lo=$1; hi=$2
    [ "$v" -ge "$lo" ] && [ "$v" -le "$hi" ] || { echo "err:out_of_range"; exit 2; }

    if echo "$v" > "$node" 2>/dev/null; then
        back=$(cat "$node" 2>/dev/null)
        # Strip trailing ".00" from uclamp readbacks before comparing.
        set -- $back; back=${1%%.*}
        set -- $v;    v=${1%%.*}
        if [ "$back" = "$v" ]; then echo "ok:$back"; else echo "warn:clamped:$back"; fi
    else
        echo "err:write_failed"; exit 3
    fi
}

cmd_toggle() {
    if [ -f "$PM_OFF" ]; then
        rm -f "$PM_OFF"
        r=$(sh "$MODDIR/tune.sh" apply 2>&1)
        pm_guard_pid >/dev/null 2>&1 || PM_GUARD_APPLIED=1 pm_guard_start >/dev/null 2>&1
        echo "ok:on|$r"
    else
        touch "$PM_OFF"
        pm_guard_stop
        r=$(sh "$MODDIR/restore.sh" 2>&1)
        echo "ok:off|$r"
    fi
}

cmd_presets() {
    [ -f "$MODDIR/presets.txt" ] || { echo "err:no-table"; return 1; }
    grep -v '^#' "$MODDIR/presets.txt" | while IFS="$(printf '\t')" read -r k name c0 c6 gpu ddr rest; do
        echo "$k|$name|$c0|$c6|$gpu|$ddr"
    done
}

audit() { pm_logn "ui_action: $1 (from $2)"; }
caller_surface="webui"
case "$1" in
    presets)  cmd_presets ;;
    snapshot) cmd_snapshot "${2:-full}" ;;
    full)     cmd_snapshot "full" ;;
    set)      audit "set $2=$3" "$caller_surface"; cmd_set "$2" "$3" ;;
    toggle)   audit "toggle" "$caller_surface"; cmd_toggle ;;
    apply)    audit "apply" "$caller_surface";
        r=$(sh "$MODDIR/tune.sh" apply 2>&1)
        case "$r" in
            "switched off") echo "err:switched_off" ;;
            *) echo "ok:$r" ;;
        esac ;;
    restore)  audit "restore" "$caller_surface";
        touch "$PM_OFF"
        pm_guard_stop
        sh "$MODDIR/restore.sh" ;;
    *)        echo "usage: control.sh {snapshot|set <k> <v>|toggle|apply|restore}"; exit 1 ;;
esac