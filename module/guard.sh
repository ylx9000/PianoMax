#!/system/bin/sh
# PianoMax - supervisor daemon
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.
#
# Holds frequency ceilings against mi_thermald / msm-adreno-tz and applies
# staged thermal back-off with automatic recovery.

. "$(dirname "$0")/lib/common.sh"
PM_COMP=guard
. "$(dirname "$0")/lib/apply.sh"

T_ROOT=/data/vendor/thermal

held_reset() {
    rm -f "$PM_STAGE"
    STAGE=0
    RECOVER=0
    STAGE_HOLD=0
}

[ -f "$PM_DIR/disable" ] && exit 0
[ -f "$PM_OFF" ] && exit 0

# ---- single instance ----
if ! mkdir "$PM_DIR/.guard_lock" 2>/dev/null; then
    old=$(cat "$PM_DIR/.guard_lock/pid" 2>/dev/null)
    c_old=""
    [ -n "$old" ] && c_old=$(timeout 1 tr '\000' ' ' < "/proc/$old/cmdline" 2>/dev/null)
    case "$c_old" in
        sh*$PM_DIR/guard.sh*|*"sh "$PM_DIR/guard.sh*|$PM_DIR/guard.sh*) alive_old=1 ;;
        *) alive_old=0 ;;
    esac
    if [ -n "$old" ] && [ -d "/proc/$old" ] && [ "$alive_old" = "1" ]; then
        pm_logw "refused: lock held by pid $old (single-instance contract)"
        exit 0
    fi
    if [ -z "$old" ]; then
        # Wait once in case a concurrent starter has not written its pid yet.
        sleep 2
        old=$(cat "$PM_DIR/.guard_lock/pid" 2>/dev/null)
        c_old=""
        [ -n "$old" ] && c_old=$(timeout 1 tr '\000' ' ' < "/proc/$old/cmdline" 2>/dev/null)
        alive_old=0
        case "$c_old" in
            sh*$PM_DIR/guard.sh*|*"sh "$PM_DIR/guard.sh*|$PM_DIR/guard.sh*) alive_old=1 ;;
        esac
        if [ -n "$old" ] && [ -d "/proc/$old" ] && [ "$alive_old" = "1" ]; then
            pm_logw "refused: pid $old took the lock late (benign race lost)"
            exit 0
        fi
    fi
    pm_logn "stale_lock: breaking (old pid $old gone)"
    rm -rf "$PM_DIR/.guard_lock"
    mkdir "$PM_DIR/.guard_lock" || { pm_loge "refused: lock mkdir failed, still held"; exit 1; }
fi
echo $$ > "$PM_DIR/.guard_lock/pid"

cleanup() {
    [ "$(cat "$PM_DIR/.guard_lock/pid" 2>/dev/null)" = "$$" ] && \
        rm -rf "$PM_DIR/.guard_lock"
    exit 0
}
trap cleanup INT TERM
trap cleanup EXIT

# ---- takeover sweep ----
# Clean up lockless guard instances left behind after an in-place module update.
for p in /proc/[0-9]*; do
    [ "${p##*/}" = "$$" ] && continue
    c=$(timeout 1 tr '\000' ' ' < "$p/cmdline" 2>/dev/null) || continue
    case "$c" in
        sh*$PM_DIR/guard.sh*|*"sh "$PM_DIR/guard.sh*|$PM_DIR/guard.sh*) kill "${p##*/}" 2>/dev/null ;;
    esac
done
sleep 1
for p in /proc/[0-9]*; do
    [ "${p##*/}" = "$$" ] && continue
    c=$(timeout 1 tr '\000' ' ' < "$p/cmdline" 2>/dev/null) || continue
    case "$c" in
        *$PM_DIR/guard.sh*)
            pre=" ${c%%$PM_DIR/guard.sh*} "
            case "$pre" in
                *" sh "|*" /system/bin/sh "|*" /system/bin/mksh ") ;;
                *) continue ;;
            esac
            kill -9 "${p##*/}" 2>/dev/null
            pm_logn "takeover: killed stale instance ${p##*/}"
            ;;
    esac
done
mkdir -p "$PM_DIR/.guard_lock" 2>/dev/null
echo $$ > "$PM_DIR/.guard_lock/pid"

pm_logn "up: tick loop entered (pid $$, pmax v1.0.0-beta.7)"

# Skip initial apply when tune.sh / action.sh already ran pm_apply_all before spawning us.
if [ "${PM_GUARD_APPLIED:-0}" != "1" ]; then
    pm_apply_all >/dev/null 2>&1
    sleep 3
fi
pm_zone_cache_ok || pm_build_zone_cache

_s0=""; IFS= read -r _s0 < "$CFG/policy0/scaling_max_freq" 2>/dev/null
_s6=""; IFS= read -r _s6 < "$CFG/policy6/scaling_max_freq" 2>/dev/null
_sg=""; IFS= read -r _sg < "$CFG/policy0/scaling_governor" 2>/dev/null
echo "on|${_s0}|${_s6}|0|0|0|0|0|${_sg}" > "$PM_STATE.tmp" 2>/dev/null
mv "$PM_STATE.tmp" "$PM_STATE" 2>/dev/null
OV=$(dumpsys thermalservice 2>/dev/null | grep -m1 IsStatusOverride | tr -d ' ')
if [ -n "$OV" ]; then
    echo "$OV" > "$PM_DIR/.override.tmp" 2>/dev/null
    mv "$PM_DIR/.override.tmp" "$PM_DIR/.override" 2>/dev/null
fi

# HELD=1: module owns the ceiling (at STAGE 0..2); HELD=0: restored while cooling.
HELD=1
COOL=0
SAVED_FAILS=0
GPULOST=0
ST_TBL_OK=""
STREAK=0
STAGE=0
RECOVER=0
STAGE_HOLD=0
DEAD=0
DEAD_C=0
DEAD_S=0
PM_REAL=99
PEAK_C=0
PEAK_AGE=0
OV_LOSS=0
[ -f "$PM_STAGE" ] && STAGE=1

SEEN_PROFILE=$(pm_profile_name)
GRACE=0
SPOOF_MODE=$(cat "$PM_DIR/.spoof" 2>/dev/null)

while true; do
    STREAK=$((STREAK + 1))

    # ---- shutdown paths ----
    if [ -f "$PM_DIR/disable" ]; then
        pm_logn "ksu: disabled, restoring"
        sh "$PM_DIR/restore.sh" >/dev/null 2>&1
        exit 0
    fi
    if [ -f "$PM_OFF" ]; then
        echo "off|0|0|0|0|0|0|0|off" > "$PM_STATE.tmp" 2>/dev/null
        mv "$PM_STATE.tmp" "$PM_STATE" 2>/dev/null
        sleep 3
        continue
    fi

    # ---- escape app freezer cgroup ----
    # Guard instances launched from adb or WebUI can land in an app cgroup;
    # line 0::<path> identifies the unified v2 cgroup.
    CG=""
    while IFS= read -r _cg_line_; do
        case "$_cg_line_" in
            0::*) CG=${_cg_line_#0::} ;;
        esac
    done < "/proc/$$/cgroup" 2>/dev/null
    if [ -n "$CG" ] && [ "$CG" != "/" ]; then
        echo $$ > /sys/fs/cgroup/cgroup.procs 2>/dev/null \
            && pm_logw "cgroup: left frozen cgroup $CG (Android freezer may suspend the tick loop)"
    fi

    # ---- keep mi_thermald running ----
    if [ "$(getprop init.svc.mi_thermald)" != "running" ]; then
        start mi_thermald 2>/dev/null
        [ "$THERMALD_WAS" = "down" ] || pm_logn "thermald: restarted"
        THERMALD_WAS=down
    else
        THERMALD_WAS=""
    fi

    STAGE_HOLD=$((STAGE_HOLD + 1))

    if [ "$STAGE" != "0" ] && [ ! -f "$PM_STAGE" ]; then
        STAGE=0
        RECOVER=0
        pm_logw "stage_reset: stage file cleared externally, back-off state reset"
    fi

    if [ "$HELD" = "0" ] && [ ! -f "$PM_DIR/.tripped" ]; then
        held_reset
        HELD=1
        COOL=0
        pm_logn "rearm: external apply cleared tripped state"
    fi

    now_profile=""
    IFS= read -r now_profile < "$PM_PROFILE" 2>/dev/null
    [ -n "$now_profile" ] || now_profile=极限
    if [ "$now_profile" != "$SEEN_PROFILE" ]; then
        SEEN_PROFILE=$now_profile
        HELD=1
        STAGE=0
        COOL=0
        RECOVER=0
        STAGE_HOLD=0
        GRACE=15
        ST_TBL_OK=""
        rm -f "$PM_STAGE" "$PM_DIR/.tripped"
        pm_logn "profile: switched to $now_profile, thermal state reset (grace 15)"
    fi

    # ---- temperature sampling & tripwires ----
    pm_trip_pair_vars
    TRIPC=$PM_TRIPC
    TRIPS=$PM_TRIPS
    SPOOF_MODE=""; IFS= read -r SPOOF_MODE < "$PM_DIR/.spoof" 2>/dev/null
    ZONES_KERNEL=""; IFS= read -r ZONES_KERNEL < "$PM_ZONES" 2>/dev/null
    # Tighten the chassis tripwire by 3 C when kernel sensor emulation is active.
    case "$SPOOF_MODE" in
        normal|max|on)
            [ "$ZONES_KERNEL" != "kernel" ] && TRIPS=$((TRIPS - 3000)) ;;
    esac

    # Sliding 4-tick peak window over rotating quarter-family reads.
    pm_temp_compute_rot
    TC=$PM_TROT
    if [ "$TC" -ge "$PEAK_C" ]; then
        PEAK_C=$TC
        PEAK_AGE=0
    else
        PEAK_AGE=$((PEAK_AGE + 1))
        [ "$PEAK_AGE" -ge 5 ] && { PEAK_C=$TC; PEAK_AGE=0; }
    fi
    pm_temp_skin_var; TS=$PM_TSKIN
    if [ "$TC" -ge "$TRIPC" ] || [ "$PEAK_C" -ge "$TRIPC" ] || [ "$TS" -ge "$TRIPS" ]; then
        # Confirm against a full-family sweep before triggering back-off.
        pm_temp_compute
        TC=$PM_TMAX
        PEAK_C=$TC
        PEAK_AGE=0
        pm_temp_skin_var; TS=$PM_TSKIN
    fi

    # Dead-sensor backstop: force stage-1 back-off if sensors go dark for 30+ ticks.
    if [ "$TC" -eq 0 ] || [ "$PM_REAL" -lt 1 ]; then
        DEAD_C=$((DEAD_C + 1))
    else
        [ "$DEAD_C" -ge 30 ] && pm_logn "sensors_back: silicon after $DEAD_C dead ticks"
        DEAD_C=0
    fi
    if [ "$TS" -eq 0 ]; then DEAD_S=$((DEAD_S + 1)); else
        [ "$DEAD_S" -ge 30 ] && pm_logn "sensors_back: skin after $DEAD_S dead ticks"
        DEAD_S=0
    fi
    if [ "$DEAD_C" -eq 0 ] && [ "$DEAD_S" -eq 0 ]; then
        DEAD=0
    fi
    if [ "$DEAD_C" -ge 30 ] || [ "$DEAD_S" -ge 30 ]; then
        DEAD=$((DEAD + 1))
        if [ "$DEAD" -ge 30 ]; then
            if [ "$STAGE" -lt 1 ]; then
                STAGE=1
                NA=$(pm_step_down "$CFG/policy0" "$(pm_base0)" 88)
                NB=$(pm_step_down "$CFG/policy6" "$(pm_base6)" 88)
                echo "$NA $NB" > "$PM_STAGE"
                for i in 0 1 2 3 4 5; do echo "cpu$i $NA" > "$TM/cpu_limits" 2>/dev/null; done
                for i in 6 7; do echo "cpu$i $NB" > "$TM/cpu_limits" 2>/dev/null; done
                echo "$NA" > "$CFG/policy0/scaling_max_freq" 2>/dev/null
                echo "$NB" > "$CFG/policy6/scaling_max_freq" 2>/dev/null
                echo "backoff $STAGE" > "$PM_STATE.tmp" 2>/dev/null; mv "$PM_STATE.tmp" "$PM_STATE" 2>/dev/null
                pm_loge "outage: sensors dead 30+30 ticks, forcing stage 1 silicon_dead=$DEAD_C skin_dead=$DEAD_S ceiling=$NA/$NB"
            elif [ $((DEAD % 300)) -eq 0 ]; then
                pm_logw "outage: sensors dead $DEAD ticks, holding back-off"
            fi
        fi
    fi

    if [ "$GRACE" -gt "0" ]; then
        GRACE=$((GRACE - 1))
    elif [ "$TC" -ge "$TRIPC" ] || [ "$TS" -ge "$TRIPS" ]; then
        if [ "$HELD" = "1" ]; then
            WHICH=silicon; LIM="$TC"
            [ "$TS" -ge "$TRIPS" ] && { WHICH=skin; LIM="$TS"; }
            if [ "$STAGE" -ge "2" ]; then
                pm_loge "trip: $WHICH limit exceeded, restoring everything lim=$LIM tc=$TC ts=$TS stage=$STAGE ceiling=$(pm_base0)/$(pm_base6)"
                sh "$PM_DIR/restore.sh" >/dev/null 2>&1
                echo "1" > "$PM_DIR/.tripped" 2>/dev/null
                HELD=0; COOL=0
                echo "tripped $WHICH" > "$PM_STATE.tmp" 2>/dev/null; mv "$PM_STATE.tmp" "$PM_STATE" 2>/dev/null
            elif [ "$STAGE_HOLD" -ge 15 ]; then
                STAGE=$((STAGE + 1))
                case "$STAGE" in
                    1) PCT=88 ;;
                    *) PCT=78 ;;
                esac
                _was0=""; _was6=""
                IFS= read -r _was0 < "$CFG/policy0/scaling_max_freq" 2>/dev/null
                IFS= read -r _was6 < "$CFG/policy6/scaling_max_freq" 2>/dev/null
                NA=$(pm_step_down "$CFG/policy0" "$(pm_base0)" "$PCT")
                NB=$(pm_step_down "$CFG/policy6" "$(pm_base6)" "$PCT")
                echo "$NA $NB" > "$PM_STAGE"
                a=$NA; b=$NB
                for i in 0 1 2 3 4 5; do echo "cpu$i $a" > "$TM/cpu_limits" 2>/dev/null; done
                for i in 6 7; do echo "cpu$i $b" > "$TM/cpu_limits" 2>/dev/null; done
                echo "$a" > "$CFG/policy0/scaling_max_freq" 2>/dev/null
                echo "$b" > "$CFG/policy6/scaling_max_freq" 2>/dev/null
                echo "backoff $STAGE" > "$PM_STATE.tmp" 2>/dev/null; mv "$PM_STATE.tmp" "$PM_STATE" 2>/dev/null
                pm_logw "trip: $WHICH limit exceeded, backing off lim=$LIM tc=$TC ts=$TS stage=$STAGE ceiling=$a/$b was=${_was0:-?}/${_was6:-?}"
                COOL=0
                STAGE_HOLD=0
            else
                [ $((STREAK % 30)) -eq 0 ] && pm_logd "trip_hold: inside hold window $STAGE_HOLD/15, ignored sensor=$WHICH"
            fi
        fi
    else
        if [ "$HELD" = "1" ] && [ "$STAGE" != "0" ]; then
            if [ "$TC" -le $((TRIPC - 8000)) ] && [ "$TS" -le $((TRIPS - 5000)) ] && [ "$DEAD_C" -eq 0 ] && [ "$DEAD_S" -eq 0 ]; then
                RECOVER=$((RECOVER + 1))
                if [ "$RECOVER" -ge 120 ]; then
                    STAGE=$((STAGE - 1))
                    case "$STAGE" in
                        0)
                            rm -f "$PM_STAGE"
                            na=$(pm_base0); nb=$(pm_base6) ;;
                        1)
                            na=$(pm_step_down "$CFG/policy0" "$(pm_base0)" 88)
                            nb=$(pm_step_down "$CFG/policy6" "$(pm_base6)" 88)
                            echo "$na $nb" > "$PM_STAGE" ;;
                    esac
                    for i in 0 1 2 3 4 5; do echo "cpu$i $na" > "$TM/cpu_limits" 2>/dev/null; done
                    for i in 6 7; do echo "cpu$i $nb" > "$TM/cpu_limits" 2>/dev/null; done
                    echo "$na" > "$CFG/policy0/scaling_max_freq" 2>/dev/null
                    echo "$nb" > "$CFG/policy6/scaling_max_freq" 2>/dev/null
                    pm_logn "recover: to stage $STAGE tc=$TC ts=$TS ceiling=$na/$nb"
                    RECOVER=0
                fi
            else
                RECOVER=0
            fi
        fi
        if [ "$HELD" = "0" ]; then
            if [ "$TC" -le $((TRIPC - 15000)) ] && [ "$TS" -le $((TRIPS - 8000)) ]; then
                COOL=$((COOL + 1))
            else
                COOL=0
            fi
            if [ "$COOL" -ge 30 ]; then
                case "$now_profile" in
                    省电) PK=powersave ;;
                    均衡) PK=balanced ;;
                    性能) PK=performance ;;
                    *)    PK=extreme ;;
                esac
                pm_logn "rearm: temp back under limits, swapping table for $PK tc=$TC ts=$TS stage=$STAGE"
                pm_apply_all >/dev/null 2>&1
                PKZ=""; IFS= read -r PKZ < "$PM_ZONES" 2>/dev/null
                if [ "$PKZ" = "module" ] && [ -d "$PM_DIR/thermal/$PK" ]; then
                    . "$PM_DIR/lib/thermal.sh"
                    pm_thermal_swap "$PK" >/dev/null 2>&1 || pm_loge "rearm: thermal swap FAILED for $PK (thermald keeps old table)"
                fi
                rm -f "$PM_DIR/.tripped"
                held_reset
                HELD=1; COOL=0
                echo "held" > "$PM_STATE.tmp" 2>/dev/null; mv "$PM_STATE.tmp" "$PM_STATE" 2>/dev/null
            fi
        fi
    fi

    # ---- hold the ceiling ----
    c0=""; IFS= read -r c0 < "$CFG/policy0/scaling_max_freq" 2>/dev/null
    c6=""; IFS= read -r c6 < "$CFG/policy6/scaling_max_freq" 2>/dev/null
    if [ "$HELD" = "1" ]; then
        pm_hold_pair_vars
        a=$PM_HOLD0; b=$PM_HOLD6
        TABLE_IN_CHARGE=0
        # Only cede repin at stage 0 when the swapped table is active and .target matches its preset.
        if [ "$STAGE" -eq 0 ]; then
            _t_now=""; IFS= read -r _t_now < "$PM_TARGET" 2>/dev/null
            if [ -n "${_tbl_target:-}" ] && [ "$_t_now" != "$_tbl_target" ]; then
                ST_TBL_OK=""
            fi
            if [ -z "$ST_TBL_OK" ] || [ $((STREAK % 5)) -eq 0 ]; then
                ST_TBL_OK=0; _tbl_target=""
                _tm=""; IFS= read -r _tm < "$PM_DIR/.thermal_mode" 2>/dev/null
                if [ -n "$_tm" ] && [ -s "$T_ROOT/decrypt.txt" ] && [ -f "$PM_DIR/.thermal_ts" ]; then
                    TS_M=$(_pm_mtime "$PM_DIR/.thermal_ts")
                    DT_M=$(_pm_mtime "$T_ROOT/decrypt.txt")
                    if [ -n "$TS_M" ] && [ -n "$DT_M" ] && [ "$DT_M" -ge "$TS_M" ]; then
                        _p_row=$(grep "^$_tm	" "$PM_DIR/presets.txt" 2>/dev/null | head -n 1)
                        if [ -n "$_p_row" ]; then
                            set -- $_p_row
                            if [ "$_t_now" = "$3 $4" ]; then
                                ST_TBL_OK=1
                                _tbl_target="$3 $4"
                            fi
                        fi
                    fi
                fi
            fi
            [ "$ST_TBL_OK" = "1" ] && TABLE_IN_CHARGE=1
        fi
        if { [ "$c0" != "$a" ] || [ "$c6" != "$b" ]; } && [ "$TABLE_IN_CHARGE" = "0" ]; then
            for i in 0 1 2 3 4 5; do echo "cpu$i $a" > "$TM/cpu_limits" 2>/dev/null; done
            for i in 6 7; do echo "cpu$i $b" > "$TM/cpu_limits" 2>/dev/null; done
            echo "$a" > "$CFG/policy0/scaling_max_freq" 2>/dev/null
            echo "$b" > "$CFG/policy6/scaling_max_freq" 2>/dev/null
            SAVED_FAILS=$((SAVED_FAILS + 1))
            if [ "$SAVED_FAILS" -le 3 ] || [ $((SAVED_FAILS % 60)) -eq 0 ]; then
                pm_logd "repin: ceiling re-applied target=$a/$b was=$c0/$c6 fixups=$SAVED_FAILS"
            fi
        fi
        # Release the GPU thermal cooling latch whenever msm-adreno-tz re-arms it.
        g=""; IFS= read -r g < "$GPU/thermal_pwrlevel" 2>/dev/null
        if [ "$g" != "0" ]; then
            CDEV=$(cat "$PM_DIR/.gpu_cdev" 2>/dev/null)
            ct=""
            [ -n "$CDEV" ] && IFS= read -r ct < "$CDEV/type" 2>/dev/null
            if [ -n "$CDEV" ] && [ "$ct" = "gpu" ]; then
                echo 0 > "$CDEV/cur_state" 2>/dev/null
            else
                for c in /sys/class/thermal/cooling_device*; do
                    t=""; IFS= read -r t < "$c/type" 2>/dev/null
                    [ "$t" = "gpu" ] || continue
                    echo "$c" > "$PM_DIR/.gpu_cdev" 2>/dev/null
                    echo 0 > "$c/cur_state" 2>/dev/null
                done
            fi
            echo 1100000000 > "$GPU/devfreq/max_freq" 2>/dev/null
            echo 0 > "$GPU/thermal_pwrlevel" 2>/dev/null
            g2=""; IFS= read -r g2 < "$GPU/thermal_pwrlevel" 2>/dev/null
            if [ "$g2" = "0" ]; then
                _glvl=""; IFS= read -r _glvl < "$PM_GPU" 2>/dev/null
                pm_num "$_glvl" || _glvl=0
                _gmin=""; IFS= read -r _gmin < "$GPU/min_pwrlevel" 2>/dev/null
                if pm_num "$_gmin" && [ "$_gmin" -lt "$_glvl" ]; then
                    echo 12 > "$GPU/min_pwrlevel" 2>/dev/null
                fi
                pm_wr "$GPU/max_pwrlevel" "$_glvl"
                pm_logd "gpu_latch: released (was pwrlevel $g)"
            else
                GPULOST=$((GPULOST + 1))
                if [ "$GPULOST" -le 3 ] || [ $((GPULOST % 60)) -eq 0 ]; then
                    pm_logw "gpu_latch: STUCK at pwrlevel $g2 lost=$GPULOST (thermald keeps re-clamping)"
                fi
            fi
        fi
    fi

    # ---- snapshot for WebUI ----
    p0=""; IFS= read -r p0 < "$CFG/policy0/scaling_cur_freq" 2>/dev/null
    p6=""; IFS= read -r p6 < "$CFG/policy6/scaling_cur_freq" 2>/dev/null
    gclk=""; IFS= read -r gclk < "$GPU/clock_mhz" 2>/dev/null
    ddr=""; IFS= read -r ddr < "$BUS/DDR/cur_freq" 2>/dev/null
    llc=""; IFS= read -r llc < "$BUS/LLCC/cur_freq" 2>/dev/null
    gov=""; IFS= read -r gov < "$CFG/policy0/scaling_governor" 2>/dev/null
    if [ "$HELD" = "1" ]; then
        if [ "$STAGE" -gt "0" ]; then st="backoff $STAGE"; else st=on; fi
    elif [ "$TC" -ge "$TRIPC" ] || [ "$TS" -ge "$TRIPS" ]; then st="tripped silicon"
    else st="tripped waiting"
    fi
    echo "$st|$p0|$p6|$gclk|$ddr|$llc|$((TS / 1000))|$((TC / 1000))|$gov" > "$PM_STATE.tmp" 2>/dev/null
    mv "$PM_STATE.tmp" "$PM_STATE" 2>/dev/null

    if [ $((STREAK % 30)) -eq 0 ]; then
        mem=""; while IFS= read -r _mi_; do
            case "$_mi_" in MemAvailable:*) set -- $_mi_; mem=$2 ;; esac
        done < /proc/meminfo 2>/dev/null
        pm_logd "alive held=$HELD stage=$STAGE tc=${TC:-?} ts=${TS:-?} gov=${gov:-?} c0_max=${c0:-?} c6_max=${c6:-?} c0_cur=${p0:-?} c6_cur=${p6:-?} gpu=${gclk:-?} ddr=${ddr:-?} llcc=${llc:-?} mem_kb=${mem:-?} real=${PM_REAL:-99} spoof=$SPOOF_MODE ov=${OV##*IsStatusOverride:}"
    fi

    # ---- spoof freshness ----
    case "$SPOOF_MODE" in
        lock|normal|max|on) SPOOF_ACTIVE=yes ;;
        *)                  SPOOF_ACTIVE=no ;;
    esac
    if [ "$SPOOF_ACTIVE" = "yes" ] && [ $((STREAK % 5)) -eq 0 ]; then
        if cmd thermalservice override-status 0 >/dev/null 2>&1; then
            :
        else
            pm_logw "spoof: override-status write rc=1 (framework unreachable?)"
        fi
    fi
    if [ $((STREAK % 5)) -eq 0 ]; then
        OV=$(dumpsys thermalservice 2>/dev/null | grep -m1 IsStatusOverride | tr -d ' ')
        if [ -n "$OV" ]; then
            echo "$OV" > "$PM_DIR/.override.tmp" 2>/dev/null
            mv "$PM_DIR/.override.tmp" "$PM_DIR/.override" 2>/dev/null
        fi
        case "$OV" in
            *Override:false*)
                OV_LOSS=$((OV_LOSS + 1))
                if [ "$OV_LOSS" -eq 1 ]; then
                    pm_logw "spoof: framework override LOST, re-asserting (1st of this outage)"
                elif [ $((OV_LOSS % 60)) -eq 0 ]; then
                    pm_logw "spoof: framework override still lost lost_samples=$OV_LOSS approx_s=$((OV_LOSS * 5))"
                fi ;;
            *Override:true*)
                if [ "$OV_LOSS" -gt 0 ]; then
                    pm_logn "spoof: framework override recovered lost_samples=$OV_LOSS"
                fi
                OV_LOSS=0 ;;
        esac
    fi
    case "$SPOOF_MODE" in
        normal|max|on)
            [ $((STREAK % 30)) -eq 0 ] && apply_temp_spoof ;;
    esac
    if [ $((STREAK % 30)) -eq 0 ]; then
        pm_temp_compute
    fi
    if [ $((STREAK % 60)) -eq 0 ]; then
        pm_log_trim
    fi

    sleep 1
done