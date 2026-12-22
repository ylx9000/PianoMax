#!/system/bin/sh
# PianoMax • Copyright (C) 2026 ylx9000 • PolyForm Noncommercial 1.0.0
. "$(dirname "$0")/lib/common.sh"
. "$PM_DIR/lib/apply.sh"
PM_COMP=guard
unset PM_WRITER
[ "$(getprop ro.product.device)" = piano ] && pm_guard_up || exit 1
lock="$PM_DIR/.guard_lock"
if ! mkdir "$lock" 2>/dev/null; then
    pm_guard_pid >/dev/null && exit 0
    sleep 1
    pm_guard_pid >/dev/null && exit 0
    rm -f "$lock/pid"
    rmdir "$lock" && mkdir "$lock" || exit 1
fi
pm_now && echo "$PM_NOW" > "$PM_DIR/.heartbeat" && echo $$ > "$lock/pid" || exit 1
cleanup() {
    pm_unlock
    if [ "$(pm_cat "$lock/pid")" = "$$" ]; then
        rm -f "$lock/pid" "$PM_DIR/.heartbeat"
        rmdir "$lock"
    fi
}
trap cleanup EXIT
trap 'exit 0' INT TERM
while IFS= read -r group; do
    case "$group" in 0::/) ;; 0::*) echo $$ > /sys/fs/cgroup/cgroup.procs 2>/dev/null ;; esac
done < "/proc/$$/cgroup"

# Read back target drift without clearing thermal caps. Update an existing
# performance floor only if the stock ceiling permits it. No repeated full apply.
pm_sync_floor() {
    pm_get _live "$1" && pm_num "$_live" && pm_num "$2" || return 0
    [ "$_live" != "$2" ] || return 0
    pm_get _cap "$3" && pm_num "$_cap" || return 0
    if [ "$4" = gpu ]; then
        [ "$_cap" -le "$2" ] || return 0
        [ "$(pm_cat "$GPU/thermal_pwrlevel")" = 0 ] || return 0
    else
        [ "$_cap" -ge "$2" ] || return 0
    fi
    pm_wr_opt "$1" "$2"
    pm_get _got "$1"
    pm_logd "floor: $1 target=$2 readback=${_got:-unknown}"
}
pm_sync_peak() {
    pm_get _prof "$PM_PROFILE" && [ "$_prof" = 狂暴 ] || return 0
    read -r _ma _mb < "$PM_MIN_TARGET" && read -r _ca _cb < "$PM_TARGET" &&
        pm_range "$_ma" 556800 "$_ca" && pm_range "$_mb" 1017600 "$_cb" || return 0
    # Do not reassert any domain while a GPU thermal limit is active.
    if pm_get _tp "$GPU/thermal_pwrlevel" && [ "$_tp" != 0 ]; then return 0; fi
    if [ -e "$PM_SAVED/gpu_deferred" ] && [ "$_tp" = 0 ]; then
        pin_gpu || { trip apply_failed; return 1; }
    fi
    pm_sync_floor "$CFG/policy0/scaling_min_freq" "$_ma" "$CFG/policy0/scaling_max_freq"
    pm_sync_floor "$CFG/policy6/scaling_min_freq" "$_mb" "$CFG/policy6/scaling_max_freq"
    if pm_get _g "$PM_GPU_MINP" && pm_range "$_g" 0 13; then
        pm_sync_floor "$GPU/min_pwrlevel" "$_g" "$GPU/max_pwrlevel" gpu
    fi
    if read -r _ddr _llcc < "$PM_BUS"; then
        for _domain in DDR LLCC; do
            _floor=$_ddr
            [ "$_domain" = DDR ] || _floor=$_llcc
            for _node in "$BUS/$_domain"/*memlat*/min_freq "$BUS/$_domain"/*bwmon*/min_freq; do
                [ -f "$_node" ] || continue
                pm_sync_floor "$_node" "$_floor" "${_node%/*}/max_freq"
            done
        done
    fi
}

trip() {
    STAGE=3
    COOL_SINCE=""
    REASON=$1
    pm_atomic "$PM_DIR/.tripped" "$REASON" || touch "$PM_DIR/.tripped"
    pm_logw "trip: reason=$REASON tc=$TC cpu_peak=$PM_CPU_PEAK gpu_peak=$PM_GPU_PEAK ddr_peak=$PM_DDR_PEAK ts=$TS tz=$PM_TMAX_ZONE"
    sh "$PM_DIR/restore.sh" >/dev/null || touch "$PM_DIR/.restore_pending"
    rm -f "$PM_STAGE" "$PM_DIR/.level"
}

STAGE=0
COOL_SINCE=""
REASON=""
TICK=0
PREV=0
RESTORE_TRIES=0
RESTORE_NEXT=30
RESTORE_EXHAUSTED=0
pm_build_zone_cache
pm_now || exit 1
# Wait for the parent apply to finish before taking over.
while ! pm_lock; do sleep 1; done
if ! pm_guard_up; then
    [ -f "$PM_OFF" ] || sh "$PM_DIR/restore.sh" >/dev/null
    exit $?
fi
if [ -f "$PM_DIR/.tripped" ] || [ -f "$PM_DIR/.restore_pending" ]; then
    trip "$(pm_cat "$PM_DIR/.tripped")"
elif [ -f "$PM_STAGE" ] || [ -f "$PM_DIR/.applying" ]; then
    trip interrupted
elif ! pm_config_valid; then
    trip config
fi
pm_unlock
pm_logn "up: pid=$$ stage=$STAGE"

while pm_guard_up; do
    TICK=$((TICK+1))
    pm_now || exit 1
    if [ $((PM_NOW-PREV)) -gt 3 ]; then COOL_SINCE=""; fi
    PREV=$PM_NOW
    [ $((TICK % 30)) -ne 1 ] || pm_build_zone_cache
    pm_thresholds
    VALID=1
    pm_sample || VALID=0
    TC=$PM_TMAX
    TS=$PM_TSKIN
    if [ "$(getprop init.svc.mi_thermald)" != running ]; then
        VALID=0
        start mi_thermald 2>/dev/null
    fi
    if [ -f "$PM_DIR/.config_pending" ] || ! pm_config_valid; then VALID=0; fi
    if [ "$STAGE" != 3 ] && { [ -f "$PM_DIR/.tripped" ] || [ -f "$PM_DIR/.restore_pending" ]; }; then
        STAGE=3; COOL_SINCE=""; REASON=$(pm_cat "$PM_DIR/.tripped")
    fi
    pm_decide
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

    if [ "$DECISION" = hold ] && [ "$STAGE" = 0 ] && [ "$VALID" = 1 ] &&
       [ $((TICK % 3)) -eq 0 ] && pm_get _prof "$PM_PROFILE" && [ "$_prof" = 狂暴 ]; then
        DECISION=sync
    fi
    if [ "$DECISION" != hold ] && pm_lock; then
        pm_guard_up || break
        if [ -f "$PM_DIR/.restore_pending" ] && [ "$DECISION" != retry_restore ]; then DECISION=hold; fi
        case "$DECISION" in
            sync)
                if [ ! -f "$PM_DIR/.applying" ] && [ ! -f "$PM_DIR/.tripped" ] &&
                   [ ! -f "$PM_DIR/.config_pending" ] && pm_check_live sync; then pm_sync_peak; fi ;;
            retry_restore)
                sh "$PM_DIR/restore.sh" >/dev/null || touch "$PM_DIR/.restore_pending" ;;
            restore)
                if [ "$VALID" != 1 ]; then trip sensors
                else trip "$(pm_heat_reason)"; fi ;;
            recover)
                if ! pm_check_live recovery || ! pm_cooled; then
                    COOL_SINCE=""
                elif touch "$PM_DIR/.applying" && pm_apply_all &&
                     rm -f "$PM_DIR/.applying" "$PM_DIR/.tripped"; then
                    STAGE=0; COOL_SINCE=""; REASON=""
                    pm_logn "rearm: valid cooldown"
                else
                    trip "${PM_REJECT:-apply_failed}"
                    rm -f "$PM_DIR/.applying"
                fi ;;
        esac
        pm_unlock
    fi
    if [ "$STAGE" = 3 ]; then state="tripped $REASON"; else state=on; fi
    pm_atomic "$PM_STATE" "$state|$TC|$TS|$VALID|$PM_NOW"
    echo "$PM_NOW" > "$PM_DIR/.heartbeat"
    if [ $((TICK % 30)) -eq 0 ]; then
        _ac0=$(pm_cat "$CFG/policy0/scaling_max_freq")
        _ac6=$(pm_cat "$CFG/policy6/scaling_max_freq")
        _ag=$(pm_cat "$GPU/clock_mhz")
        _atp=$(pm_cat "$GPU/thermal_pwrlevel")
        pm_logd "alive stage=$STAGE nolimit=$NOLIMIT tc=$TC cpu_peak=$PM_CPU_PEAK gpu_peak=$PM_GPU_PEAK ddr_peak=$PM_DDR_PEAK ts=$TS tz=${PM_TMAX_ZONE:-?} valid=$VALID real=$PM_REAL max=${_ac0:-?}/${_ac6:-?} gpu=${_ag:-?}M/tp=${_atp:-?}"
        pm_log_trim
    fi
    sleep 1
done
if { [ -f "$PM_DIR/disable" ] || [ -f "$PM_DIR/remove" ]; } && [ ! -f "$PM_OFF" ]; then
    while ! pm_lock; do sleep 1; done
    [ -f "$PM_OFF" ] || sh "$PM_DIR/restore.sh" >/dev/null
fi
