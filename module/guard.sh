#!/system/bin/sh
# PianoMax • Copyright (C) 2026 ylx9000 • PolyForm Noncommercial 1.0.0
. "$(dirname "$0")/lib/common.sh"
. "$PM_DIR/lib/apply.sh"
PM_COMP=guard
unset PM_WRITER
# Only the immutable device name is cached. Directory and daemon checks stay live.
PM_BOOT_DEVICE=$(getprop ro.product.device) || exit 1
readonly PM_BOOT_DEVICE
pm_device_matches() { [ "$PM_BOOT_DEVICE" = piano ]; }
pm_device_matches && pm_guard_up || exit 1
lock="$PM_DIR/.guard_lock"
if ! mkdir -m 700 "$lock" 2>/dev/null; then
    pm_guard_pid >/dev/null && exit 0
    sleep 1
    pm_guard_pid >/dev/null && exit 0
    rm -f "$lock/pid"
    rmdir "$lock" && mkdir -m 700 "$lock" || exit 1
fi
chmod 700 "$lock" 2>/dev/null || true
pm_now && echo "$PM_NOW" > "$PM_HEARTBEAT" && echo $$ > "$lock/pid" || exit 1
cleanup() {
    [ -n "${_pm_slp:-}" ] && kill "$_pm_slp" 2>/dev/null || true
    pm_unlock
    if [ "$(pm_cat "$lock/pid")" = "$$" ]; then
        rm -f "$lock/pid" "$PM_HEARTBEAT" "$PM_DIR/.heartbeat"
        rmdir "$lock"
    fi
}
trap cleanup EXIT
trap '[ -n "${_pm_slp:-}" ] && kill "$_pm_slp" 2>/dev/null || true; exit 0' INT TERM
while IFS= read -r group; do
    case "$group" in 0::/) ;; 0::*) echo $$ > /sys/fs/cgroup/cgroup.procs 2>/dev/null ;; esac
done < "/proc/$$/cgroup"
renice -n 10 $$ 2>/dev/null || true
[ -w /dev/cpuset/background/cgroup.procs ] && echo $$ > /dev/cpuset/background/cgroup.procs 2>/dev/null || true

# Commit protection before writing the ceilings. A crash with a partial
# checkpoint is handled as a full trip on restart.
stage_to() {
    case "$1" in 2) percent=84 ;; 1) percent=92 ;; 0) percent=100 ;; *) return 1 ;; esac
    a=$(pm_step_down "$CFG/policy0" "$(pm_base0)" "$percent") || return 1
    b=$(pm_step_down "$CFG/policy6" "$(pm_base6)" "$percent") || return 1
    if [ "$1" -gt 0 ]; then
        pm_atomic "$PM_STAGE" "$a $b" && pm_atomic "$PM_DIR/.level" "$1" || return 1
    fi
    [ "$(pm_zones_kernel)" = no ] && pm_cpu_limits_wr "$a" "$b"
    # Lower scaling_min_freq first when backing off below a pinned floor so max >= min holds.
    _cm0=$(pm_cat "$CFG/policy0/scaling_min_freq")
    _cm6=$(pm_cat "$CFG/policy6/scaling_min_freq")
    if pm_num "$_cm0" && [ "$_cm0" -gt "$a" ]; then pm_wr_opt "$CFG/policy0/scaling_min_freq" "$a"; fi
    if pm_num "$_cm6" && [ "$_cm6" -gt "$b" ]; then pm_wr_opt "$CFG/policy6/scaling_min_freq" "$b"; fi
    pm_write_cap "$CFG/policy0/scaling_max_freq" "$a" &&
        pm_write_cap "$CFG/policy6/scaling_max_freq" "$b" || return 1
    pm_get r0 "$CFG/policy0/scaling_max_freq" && pm_range "$r0" 1 "$a" &&
        pm_get r6 "$CFG/policy6/scaling_max_freq" && pm_range "$r6" 1 "$b" || return 1
    if [ "$1" -eq 0 ]; then
        _m0=$(pm_min0); _m6=$(pm_min6)
        if pm_num "$_m0"; then
            [ "$_m0" -le "$a" ] || _m0=$a
            pm_wr_opt "$CFG/policy0/scaling_min_freq" "$_m0"
        fi
        if pm_num "$_m6"; then
            [ "$_m6" -le "$b" ] || _m6=$b
            pm_wr_opt "$CFG/policy6/scaling_min_freq" "$_m6"
        fi
        rm -f "$PM_STAGE" "$PM_DIR/.level"
    fi
    STAGE=$1
    LAST_CHANGE=$PM_NOW
    COOL_SINCE=""
    pm_logn "stage: level=$STAGE ceiling=$a/$b tc=$TC ts=$TS"
}
# Zero-fork policy check and single-pass repair across overdrive domains.
# Re-reads every target under the writer lock before writing any node.
pm_od_sync_node() {
    pm_get _od_cur "$1" || return 0
    [ "$_od_cur" != "$2" ] || return 0
    if [ "$3" = floor ] && [ "${_od_lock:-0}" != 1 ] && pm_num "$_od_cur" && pm_num "$2" && [ "$_od_cur" -ge "$2" ]; then
        return 0
    fi
    OD_DIRTY=1
    [ "$OD_WRITE" = 1 ] || return 0
    case "$3" in
        cap) pm_write_cap "$1" "$2" ;;
        *) pm_wr_opt "$1" "$2" ;;
    esac
}
pm_od_sync() {
    OD_DIRTY=0
    OD_WRITE=$1
    pm_get _od_name "$PM_PROFILE" && [ "$_od_name" = 狂暴 ] || return 1
    read -r _od_a _od_b < "$PM_TARGET" && pm_num "$_od_a" && pm_num "$_od_b" &&
        read -r _od_ddr _od_llcc < "$PM_BUS" && pm_num "$_od_ddr" && pm_num "$_od_llcc" &&
        pm_get _od_max "$PM_GPU" && pm_range "$_od_max" 0 12 || return 1
    _od_lock=0
    pm_cooler_lock_on && _od_lock=1
    if ! read -r _od_min_a _od_min_b 2>/dev/null < "$PM_MIN_TARGET" ||
       ! pm_num "$_od_min_a" || ! pm_num "$_od_min_b"; then
        if [ "$_od_lock" = 1 ]; then
            _od_min_a=$_od_a
            _od_min_b=$_od_b
        else
            _od_min_a=1152000
            _od_min_b=1401600
        fi
    fi
    # Clamp user-adjusted floors to ceilings instead of self-tripping on slider edits.
    [ "$_od_min_a" -le "$_od_a" ] || _od_min_a=$_od_a
    [ "$_od_min_b" -le "$_od_b" ] || _od_min_b=$_od_b
    if ! pm_get _od_min "$PM_GPU_MINP" || ! pm_range "$_od_min" 0 13; then
        if [ "$_od_lock" = 1 ]; then _od_min=$_od_max; else _od_min=12; fi
    fi
    [ "$_od_min" -ge "$_od_max" ] || _od_min=$_od_max
    if ! pm_get _od_gov "$PM_DIR/.gov"; then
        if [ "$_od_lock" = 1 ]; then _od_gov=performance; else _od_gov=walt; fi
    fi
    case "$_od_gov" in performance|schedutil|walt|powersave) ;; *) return 1 ;; esac
    if [ "$OD_WRITE" = 1 ]; then
        if pm_get _od_c0 "$CFG/policy0/scaling_max_freq" &&
           pm_get _od_c6 "$CFG/policy6/scaling_max_freq" &&
           { [ "$_od_c0" != "$_od_a" ] || [ "$_od_c6" != "$_od_b" ]; }; then
            pm_cpu_limits_wr "$_od_a" "$_od_b"
        fi
        if pm_get _od_level "$GPU/thermal_pwrlevel" && [ "$_od_level" != 0 ]; then
            pm_gpu_clear_latch
        fi
        if pm_get _od_sc "$TM/sconfig" && [ "$_od_sc" != -1 ]; then
            [ -f "$PM_SAVED/od_modes/${TM#/}/sconfig" ] && chmod 644 "$TM/sconfig" 2>/dev/null || true
            pm_wr_opt "$TM/sconfig" -1
        fi
        pm_od_seal_thermal
    fi
    if [ "$OD_WRITE" = 1 ]; then
        pm_od_sync_node "$CFG/policy0/scaling_max_freq" "$_od_a" cap
        pm_od_sync_node "$CFG/policy6/scaling_max_freq" "$_od_b" cap
    elif [ "$c0" != "$_od_a" ] || [ "$c6" != "$_od_b" ]; then
        OD_DIRTY=1
    fi
    pm_od_sync_node "$CFG/policy0/scaling_min_freq" "$_od_min_a" floor
    pm_od_sync_node "$CFG/policy6/scaling_min_freq" "$_od_min_b" floor
    pm_od_sync_node "$CFG/policy0/scaling_governor" "$_od_gov"
    pm_od_sync_node "$CFG/policy6/scaling_governor" "$_od_gov"
    if [ "$OD_WRITE" = 1 ] && pm_get _od_g "$GPU/min_pwrlevel" && pm_num "$_od_g" && [ "$_od_g" -lt "$_od_max" ]; then
        pm_od_sync_node "$GPU/min_pwrlevel" "$_od_min"
    fi
    pm_od_sync_node "$GPU/max_pwrlevel" "$_od_max"
    pm_od_sync_node "$GPU/min_pwrlevel" "$_od_min"
    if [ "$_od_lock" = 1 ]; then
        for _od_v in prime prime-latfloor gold gold-compute; do
            pm_od_sync_node "$BUS/DDR/soc:qcom,memlat:ddr:$_od_v/min_freq" "$_od_ddr"
            pm_od_sync_node "$BUS/LLCC/soc:qcom,memlat:llcc:$_od_v/min_freq" "$_od_llcc"
        done
    fi
    return 0
}

trip() {
    STAGE=3
    COOL_SINCE=""
    REASON=$1
    pm_atomic "$PM_DIR/.tripped" "$REASON" || touch "$PM_DIR/.tripped"
    pm_logw "trip: reason=$REASON tc=$TC cpu_peak=${PM_CPU_PEAK:-0} gpu_peak=${PM_GPU_PEAK:-0} ddr_peak=${PM_DDR_PEAK:-0} ts=$TS tz=${PM_TMAX_ZONE:-?}"
    sh "$PM_DIR/restore.sh" >/dev/null || touch "$PM_DIR/.restore_pending"
    rm -f "$PM_STAGE" "$PM_DIR/.level"
}

STAGE=0
COOL_SINCE=""
REASON=""
TICK=0
PREV=0
BAD_SAMP=0
SVC_DOWN_CNT=0
OOM_PREV=""
OOM_WIN_START=0
OOM_WIN_BASE=""
RESTORE_TRIES=0
RESTORE_NEXT=30
RESTORE_EXHAUSTED=0
pm_build_zone_cache
pm_now || exit 1
LAST_CHANGE=$PM_NOW
# Wait for the parent apply to finish before taking over.
while ! pm_lock; do sleep 1; done
if ! pm_guard_up; then
    [ -f "$PM_OFF" ] || sh "$PM_DIR/restore.sh" >/dev/null
    exit $?
fi
if [ -f "$PM_DIR/.tripped" ] || [ -f "$PM_DIR/.restore_pending" ]; then
    trip "$(pm_cat "$PM_DIR/.tripped")"
elif [ -f "$PM_STAGE" ]; then
    case "$(pm_cat "$PM_DIR/.level")" in
        1|2) STAGE=$(pm_cat "$PM_DIR/.level") ;;
        *) trip interrupted ;;
    esac
elif ! pm_config_valid; then
    trip config
fi
pm_unlock
pm_logn "up: pid=$$ stage=$STAGE"

while pm_guard_up; do
    [ -n "$(getprop sys.shutdown.requested 2>/dev/null)" ] && { rm -f "$PM_DIR/.boot_probe"; pm_logn "shutdown: exiting cleanly"; exit 0; }
    # Skip sampling while a profile switch or restore holds the writer lock so
    # half-written config files never trigger a false sensors trip.
    if pm_writer_active || [ -f "$PM_DIR/.applying" ]; then
        sleep 1
        continue
    fi
    TICK=$((TICK+1))
    pm_now || exit 1
    if [ $((PM_NOW-PREV)) -gt 3 ]; then COOL_SINCE=""; fi
    PREV=$PM_NOW
    [ $((TICK % 30)) -ne 1 ] || pm_build_zone_cache
    pm_thresholds
    TRIPC=$PM_TRIPC
    TRIPS=$PM_TRIPS
    RAW_VALID=1
    pm_sample || RAW_VALID=0
    TC=$PM_TMAX
    TS=$PM_TSKIN
    TD=${PM_DDR_PEAK:-0}
    if [ "$(getprop init.svc.mi_thermald)" != running ]; then
        if [ -n "$(getprop sys.shutdown.requested 2>/dev/null)" ]; then
            rm -f "$PM_DIR/.boot_probe"
            pm_logn "shutdown: mi_thermald stopped during shutdown, exiting cleanly"
            exit 0
        fi
        SVC_DOWN_CNT=$((SVC_DOWN_CNT + 1))
        if [ "$SVC_DOWN_CNT" -ge 3 ]; then
            RAW_VALID=0
            start mi_thermald 2>/dev/null
        fi
    else
        SVC_DOWN_CNT=0
    fi
    if [ -f "$PM_DIR/.config_pending" ]; then
        RAW_VALID=0
        BAD_SAMP=5
    elif ! pm_config_valid; then
        RAW_VALID=0
        BAD_SAMP=$((BAD_SAMP + 1))
    elif [ "$RAW_VALID" = 1 ]; then
        BAD_SAMP=0
    else
        BAD_SAMP=$((BAD_SAMP + 1))
    fi
    if [ "$NOLIMIT" = "1" ]; then
        if [ "$BAD_SAMP" -ge 3 ]; then VALID=0; else VALID=1; fi
    elif [ "$BAD_SAMP" -ge 5 ]; then
        VALID=0
    else
        VALID=1
    fi
    if { [ -f "$PM_DIR/.tripped" ] || [ -f "$PM_DIR/.restore_pending" ]; } && [ "$STAGE" -ne 3 ]; then
        STAGE=3; COOL_SINCE=""
        REASON=$(pm_cat "$PM_DIR/.tripped")
        [ -n "$REASON" ] || { [ -f "$PM_DIR/.restore_pending" ] && REASON=restore_pending || REASON=apply_failed; }
    fi
    if [ "$STAGE" -gt 0 ] && [ ! -f "$PM_STAGE" ] && [ ! -f "$PM_DIR/.level" ] &&
       [ ! -f "$PM_DIR/.tripped" ] && [ ! -f "$PM_DIR/.restore_pending" ]; then
        STAGE=0; COOL_SINCE=""; REASON=""
    fi
    pm_decide
    # In kernel mode (powersave/balanced), never release ceilings upward on heat;
    # keep the cap active or step down instead. Only restore on sensor/service loss.
    if [ "$ZONES_KERNEL" = kernel ] && [ "$VALID" = 1 ] && [ "$SVC_DOWN_CNT" -lt 3 ]; then
        case "$DECISION" in
            restore)
                pm_logw "kernel_hold: high temp in kernel mode tc=$TC ts=$TS td=$TD; keeping ceiling"
                DECISION=hold ;;
        esac
    fi
    # OOM spike guard in non-overdrive module mode (>=5 kills within 10s triggers safe restore).
    OOM_TRIPPED=0
    if [ "$ZONES_KERNEL" = module ] && [ -r /proc/vmstat ]; then
        _oom_now=""
        while read -r _vk _vv; do
            if [ "$_vk" = oom_kill ]; then _oom_now=$_vv; break; fi
        done < /proc/vmstat
        if pm_num "$_oom_now"; then
            if [ -z "$OOM_WIN_BASE" ] || [ $((PM_NOW - OOM_WIN_START)) -ge 10 ]; then
                OOM_WIN_START=$PM_NOW
                OOM_WIN_BASE=$_oom_now
            elif [ "$STAGE" -lt 3 ] && [ $((_oom_now - OOM_WIN_BASE)) -ge 5 ]; then
                pm_logw "oom_spike: delta=$((_oom_now - OOM_WIN_BASE)) in $((PM_NOW - OOM_WIN_START))s nolimit=$NOLIMIT"
                OOM_WIN_BASE=$_oom_now
                OOM_WIN_START=$PM_NOW
                if [ "$NOLIMIT" != "1" ]; then
                    OOM_TRIPPED=1
                    DECISION=restore
                fi
            fi
        fi
    fi
    if [ "$RAW_VALID" != 1 ] && [ "$VALID" = 1 ]; then
        COOL_SINCE=""
        [ "$DECISION" != recover ] || DECISION=hold
    fi
    if [ "$STAGE" = 3 ] && [ -f "$PM_DIR/.restore_pending" ]; then
        COOL_SINCE=""
        if [ "$RESTORE_TRIES" -ge 3 ]; then
            DECISION=hold
            if [ "$RESTORE_EXHAUSTED" -eq 0 ]; then
                RESTORE_EXHAUSTED=1
                pm_logw "restore_retry_exhausted: manual restore required"
            fi
        elif [ "$TICK" -ge "$RESTORE_NEXT" ]; then
            DECISION=retry_restore
            RESTORE_TRIES=$((RESTORE_TRIES + 1))
            case "$RESTORE_TRIES" in
                1) RESTORE_NEXT=$((TICK + 60)) ;;
                2) RESTORE_NEXT=$((TICK + 120)) ;;
                *) RESTORE_NEXT=$((TICK + 120)) ;;
            esac
        else
            DECISION=hold
        fi
    elif [ ! -f "$PM_DIR/.restore_pending" ] && [ "$RESTORE_TRIES" -gt 0 ]; then
        RESTORE_TRIES=0
        RESTORE_NEXT=$((TICK + 30))
        RESTORE_EXHAUSTED=0
    fi

    # Active repin: hold both directions (up and down) under module control.
    if { [ "$RAW_VALID" = 1 ] || [ "$NOLIMIT" = 1 ]; } && [ "$DECISION" = hold ] && [ "$STAGE" -lt 3 ]; then
        pm_get c0 "$CFG/policy0/scaling_max_freq"
        pm_get c6 "$CFG/policy6/scaling_max_freq"
        if [ "$STAGE" -gt 0 ]; then
            if ! read -r a b < "$PM_STAGE"; then
                DECISION=restore
            elif ! pm_range "$c0" 1 "$a" || ! pm_range "$c6" 1 "$b"; then
                DECISION=cap
            fi
        elif [ "$ZONES_KERNEL" = module ] && [ ! -s "$PM_DIR/.thermal_mode" ]; then
            DECISION=restore
        elif read -r a b < "$PM_TARGET" && pm_num "$c0" && pm_num "$c6"; then
            if [ "$ZONES_KERNEL" = module ] && [ "$NOLIMIT" = 1 ]; then
                if ! pm_od_sync 0; then
                    DECISION=restore
                elif [ "$OD_DIRTY" = 1 ]; then
                    DECISION=sync_od
                elif pm_get _gtp "$GPU/thermal_pwrlevel" && [ "$_gtp" != 0 ]; then
                    DECISION=gpu_repin
                elif pm_get _sc "$TM/sconfig" && [ "$_sc" != -1 ]; then
                    DECISION=sconfig_repin
                fi
            elif [ "$ZONES_KERNEL" = module ]; then
                if [ "$c0" != "$a" ] || [ "$c6" != "$b" ]; then
                    DECISION=cap
                elif pm_get _guard_name "$PM_PROFILE" && [ "$_guard_name" = 狂暴 ]; then
                    if ! read -r _m0 _m6 _rest 2>/dev/null < "$PM_MIN_TARGET" ||
                       ! pm_num "$_m0" || ! pm_num "$_m6" || [ -n "$_rest" ]; then
                        _m0=$(pm_min0); _m6=$(pm_min6)
                    fi
                    pm_get _cm0 "$CFG/policy0/scaling_min_freq"
                    pm_get _cm6 "$CFG/policy6/scaling_min_freq"
                    pm_get _g0 "$CFG/policy0/scaling_governor"
                    pm_get _gwant "$PM_DIR/.gov"
                    if [ -z "$_gwant" ]; then
                        if pm_cooler_lock_on; then _gwant=performance; else _gwant=walt; fi
                    fi
                    if { pm_num "$_m0" && pm_num "$_cm0" && [ "$_cm0" -lt "$_m0" ]; } ||
                       { pm_num "$_m6" && pm_num "$_cm6" && [ "$_cm6" -lt "$_m6" ]; } ||
                       { [ -n "$_g0" ] && [ "$_g0" != "$_gwant" ]; }; then
                        DECISION=cap
                    fi
                fi
                if [ "$DECISION" = hold ] && [ -d "$GPU" ]; then
                    pm_get _gtp "$GPU/thermal_pwrlevel"
                    pm_get _gmax "$GPU/max_pwrlevel"
                    pm_get _gwant_l "$PM_GPU" && pm_range "$_gwant_l" 0 12 || _gwant_l=$(pm_gpu_level)
                    if { [ -n "$_gtp" ] && [ "$_gtp" != "0" ]; } ||
                       { [ -n "$_gmax" ] && [ "$_gmax" != "$_gwant_l" ]; }; then
                        DECISION=gpu_repin
                    fi
                fi
                if [ "$DECISION" = hold ] && [ -e "$TM/sconfig" ]; then
                    pm_get _sc "$TM/sconfig"
                    [ -n "$_sc" ] && [ "$_sc" != "-1" ] && DECISION=sconfig_repin
                fi
            else
                if [ -e "$PM_SAVED/gpu_deferred" ] && [ "$ZONES_KERNEL" = kernel ]; then
                    if pm_lock; then
                        if [ -e "$PM_SAVED/gpu_deferred" ] && [ "$(pm_zones_kernel)" = yes ] && pm_gpu_allowed "$(pm_gpu_level)"; then
                            pin_gpu || true
                        fi
                        pm_unlock
                    fi
                fi
                if [ "$c0" -gt "$a" ] || [ "$c6" -gt "$b" ]; then
                    DECISION=cap
                elif [ -d "$GPU" ]; then
                    pm_get _gmax "$GPU/max_pwrlevel"
                    pm_get _gwant_l "$PM_GPU" && pm_range "$_gwant_l" 0 12 || _gwant_l=$(pm_gpu_level)
                    if pm_num "$_gmax" && pm_num "$_gwant_l" && [ "$_gmax" -lt "$_gwant_l" ] && pm_gpu_allowed "$_gwant_l"; then
                        DECISION=gpu_repin
                    fi
                fi
            fi
        fi
    fi

    if [ "$DECISION" != hold ] && pm_lock; then
        # A UI write may have completed between sampling and lock acquisition.
        case "$DECISION" in
            cap|gpu_repin|sconfig_repin|recover|down)
                if [ -f "$PM_DIR/.config_pending" ] || [ -f "$PM_DIR/.applying" ] ||
                   [ "$(pm_cat "$PM_ZONES")" != "$ZONES_KERNEL" ] ||
                   { [ "$STAGE" -lt 3 ] && [ -f "$PM_DIR/.tripped" ]; } ||
                   { [ "$DECISION" = cap ] && [ "$STAGE" = 0 ] && [ "$(pm_cat "$PM_TARGET")" != "$a $b" ]; }; then
                    DECISION=hold
                fi ;;
        esac
        pm_guard_up || break
        if [ -f "$PM_DIR/.restore_pending" ]; then
            [ "$DECISION" = retry_restore ] || DECISION=hold
        elif [ "$DECISION" = retry_restore ]; then
            DECISION=hold
        fi
        case "$DECISION" in
            sync_od)
                if pm_nolimit_on && pm_config_valid && [ ! -f "$PM_DIR/.tripped" ] &&
                   [ ! -f "$PM_STAGE" ] && [ ! -f "$PM_DIR/.config_pending" ] &&
                   [ ! -f "$PM_DIR/.applying" ] && [ -s "$PM_DIR/.thermal_mode" ]; then
                    if pm_od_sync 1; then
                        pm_get c0 "$CFG/policy0/scaling_max_freq"
                        pm_get c6 "$CFG/policy6/scaling_max_freq"
                        if pm_od_sync 0 && [ "$OD_DIRTY" = 0 ]; then
                            pm_logd "od_sync: policy readback matched"
                        else
                            _od_now=$(date +%s 2>/dev/null || echo 0)
                            if [ "$((_od_now - ${OD_WARN_TS:-0}))" -ge 60 ]; then
                                pm_logw "od_sync: mismatch after write max=$c0/$c6 suppressed=${OD_WARN_SUPP:-0}"
                                OD_WARN_TS=$_od_now
                                OD_WARN_SUPP=0
                            else
                                OD_WARN_SUPP=$(( ${OD_WARN_SUPP:-0} + 1 ))
                            fi
                        fi
                    fi
                fi ;;
            retry_restore)
                sh "$PM_DIR/restore.sh" >/dev/null || touch "$PM_DIR/.restore_pending" ;;
            cap)
                if [ "$ZONES_KERNEL" = module ]; then
                    pm_cpu_limits_wr "$a" "$b"
                    [ "$c0" != "$a" ] && pm_write_cap "$CFG/policy0/scaling_max_freq" "$a"
                    [ "$c6" != "$b" ] && pm_write_cap "$CFG/policy6/scaling_max_freq" "$b"
                    if [ "$STAGE" = 0 ] && { [ "$NOLIMIT" = "1" ] || [ "$(pm_preset_key)" = overdrive ]; }; then
                        _m0=$(pm_min0); _m6=$(pm_min6)
                        pm_num "$_m0" && [ -e "$CFG/policy0/scaling_min_freq" ] && pm_wr_opt "$CFG/policy0/scaling_min_freq" "$_m0"
                        pm_num "$_m6" && [ -e "$CFG/policy6/scaling_min_freq" ] && pm_wr_opt "$CFG/policy6/scaling_min_freq" "$_m6"
                        _gwant=$(pm_cat "$PM_DIR/.gov")
                        if [ -z "$_gwant" ]; then
                            if pm_cooler_lock_on; then _gwant=performance; else _gwant=walt; fi
                        fi
                        pm_wr_opt "$CFG/policy0/scaling_governor" "$_gwant"
                        pm_wr_opt "$CFG/policy6/scaling_governor" "$_gwant"
                    fi
                else
                    _cm0=$(pm_cat "$CFG/policy0/scaling_min_freq")
                    _cm6=$(pm_cat "$CFG/policy6/scaling_min_freq")
                    if [ "$c0" -gt "$a" ]; then
                        if pm_num "$_cm0" && [ "$_cm0" -gt "$a" ]; then pm_wr_opt "$CFG/policy0/scaling_min_freq" "$a"; fi
                        pm_write_cap "$CFG/policy0/scaling_max_freq" "$a" || trip cap_failed
                    fi
                    if [ "$c6" -gt "$b" ]; then
                        if pm_num "$_cm6" && [ "$_cm6" -gt "$b" ]; then pm_wr_opt "$CFG/policy6/scaling_min_freq" "$b"; fi
                        pm_write_cap "$CFG/policy6/scaling_max_freq" "$b" || trip cap_failed
                    fi
                fi
                pm_logd "cpu_repin: mode=$ZONES_KERNEL max=${c0}/${c6}->${a}/${b} stage=$STAGE" ;;
            gpu_repin)
                pm_gpu_clear_latch
                _gwant_l=$(pm_gpu_level)
                _gwant_m=$(pm_gpu_minp)
                [ "$_gwant_m" -ge "$_gwant_l" ] || _gwant_m=$_gwant_l
                _gcur_m=$(pm_cat "$GPU/min_pwrlevel")
                if pm_num "$_gcur_m" && [ "$_gcur_m" -lt "$_gwant_l" ]; then
                    pm_write_node "$GPU/min_pwrlevel" "$_gwant_m" &&
                        pm_write_node "$GPU/max_pwrlevel" "$_gwant_l" || pm_logw "gpu_repin: rejected"
                else
                    pm_write_node "$GPU/max_pwrlevel" "$_gwant_l" &&
                        pm_write_node "$GPU/min_pwrlevel" "$_gwant_m" || pm_logw "gpu_repin: rejected"
                fi
                pm_logd "gpu_repin: tp=$(pm_cat $GPU/thermal_pwrlevel) max=$_gwant_l min=$_gwant_m" ;;
            sconfig_repin)
                [ -f "$PM_SAVED/od_modes/${TM#/}/sconfig" ] && chmod 644 "$TM/sconfig" 2>/dev/null || true
                pm_wr_opt "$TM/sconfig" -1
                [ -f "$PM_SAVED/od_modes/${TM#/}/sconfig" ] && chmod 444 "$TM/sconfig" 2>/dev/null || true
                pm_logd "sconfig_repin: forced -1" ;;
            down) stage_to $((STAGE+1)) || trip write_failed ;;
            restore)
                if [ -n "$(getprop sys.shutdown.requested 2>/dev/null)" ]; then exit 0; fi
                if [ "$VALID" != 1 ]; then
                    if pm_config_valid && pm_sample && [ "$(getprop init.svc.mi_thermald)" = running ]; then
                        pm_logn "guard: transient sensors cleared under lock, skipping trip"
                        BAD_SAMP=0
                    else
                        trip sensors
                    fi
                elif [ "$OOM_TRIPPED" = 1 ]; then trip oom_spike
                elif [ "$TD" -ge "$PM_TRIPDDR" ]; then trip ddr
                elif [ "$TS" -ge "$TRIPS" ]; then trip skin
                elif [ "$TC" -ge "$TRIPC" ]; then trip silicon
                else trip unconfirmed; fi ;;
            recover)
                if [ "$(getprop init.svc.mi_thermald)" != running ] || ! pm_config_valid || ! pm_sample || [ "$PM_TMAX" -gt $((TRIPC-_dc)) ] || [ "$PM_TSKIN" -gt $((TRIPS-_ds)) ] || [ "${PM_DDR_PEAK:-0}" -gt $((PM_TRIPDDR-_dc)) ]; then
                    COOL_SINCE=""
                elif [ "$STAGE" = 3 ]; then
                    if touch "$PM_DIR/.applying" && pm_apply_all && rm -f "$PM_DIR/.applying"; then
                        rm -f "$PM_DIR/.tripped"
                        STAGE=0
                        LAST_CHANGE=$PM_NOW
                        pm_logn "rearm: valid cooldown"
                    else
                        rm -f "$PM_DIR/.applying"
                        trip apply_failed
                    fi
                else
                    stage_to $((STAGE-1)) || trip write_failed
                fi ;;
        esac
        pm_unlock
    fi
    case "$STAGE" in
        3) state="tripped $REASON" ;;
        0) [ "$NOLIMIT" = "1" ] && state=nolimit || state=on ;;
        *) state="backoff $STAGE" ;;
    esac
    pm_atomic "$PM_STATE" "$state|$TC|$TS|$VALID|$PM_NOW"
    echo "$PM_NOW" > "$PM_HEARTBEAT"
    if [ $((TICK % 30)) -eq 0 ]; then
        _ac0=$(pm_cat "$CFG/policy0/scaling_max_freq")
        _ac6=$(pm_cat "$CFG/policy6/scaling_max_freq")
        _ag=$(pm_cat "$GPU/clock_mhz")
        _atp=$(pm_cat "$GPU/thermal_pwrlevel")
        pm_logd "alive stage=$STAGE nolimit=$NOLIMIT tc=$TC cpu_peak=${PM_CPU_PEAK:-0} gpu_peak=${PM_GPU_PEAK:-0} ddr_peak=${PM_DDR_PEAK:-0} ts=$TS tz=${PM_TMAX_ZONE:-?} valid=$VALID real=$PM_REAL max=${_ac0:-?}/${_ac6:-?} gpu=${_ag:-?}M/tp=${_atp:-?}"
        pm_log_trim
    fi
    _pm_slp=""
    if [ "$PM_DIR" = "/data/adb/modules/pianomax" ] && [ "$ZONES_KERNEL" = kernel ] &&
       [ "$STAGE" = 0 ] && [ "$RAW_VALID" = 1 ] && [ ! -f "$PM_DIR/.restore_pending" ] &&
       [ "$TC" -lt $((TRIPC - 10000)) ] && [ "$TS" -lt $((TRIPS - 8000)) ] && [ "${TD:-0}" -lt 80000 ]; then
        sleep 4 & _pm_slp=$!; wait "$_pm_slp" 2>/dev/null || true; _pm_slp=""
    else
        sleep 1 & _pm_slp=$!; wait "$_pm_slp" 2>/dev/null || true; _pm_slp=""
    fi
done
if { [ -f "$PM_DIR/disable" ] || [ -f "$PM_DIR/remove" ]; } && [ ! -f "$PM_OFF" ] && [ -z "$(getprop sys.shutdown.requested 2>/dev/null)" ]; then
    while ! pm_lock; do sleep 1; done
    [ -f "$PM_OFF" ] || sh "$PM_DIR/restore.sh" >/dev/null
fi
