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

# Commit protection before writing the ceilings. A crash with a partial
# checkpoint is handled as a full trip on restart.
stage_to() {
    case "$1" in 2) percent=78 ;; 1) percent=88 ;; 0) percent=100 ;; *) return 1 ;; esac
    a=$(pm_step_down "$CFG/policy0" "$(pm_base0)" "$percent") || return 1
    b=$(pm_step_down "$CFG/policy6" "$(pm_base6)" "$percent") || return 1
    # Back-off must never raise an already lower system limit.
    if [ "$1" -gt "$STAGE" ]; then
        pm_get _c0 "$CFG/policy0/scaling_max_freq" && pm_get _c6 "$CFG/policy6/scaling_max_freq" || return 1
        [ "$_c0" -lt "$a" ] && a=$_c0
        [ "$_c6" -lt "$b" ] && b=$_c6
    elif [ "$1" -lt "$STAGE" ]; then
        # A tighter ceiling introduced during cooling belongs to another policy.
        read -r _old0 _old6 < "$PM_STAGE" || return 1
        pm_get _c0 "$CFG/policy0/scaling_max_freq" && pm_get _c6 "$CFG/policy6/scaling_max_freq" || return 1
        pm_num "$_old0" && pm_num "$_old6" && pm_range "$_c0" 1 "$_old0" && pm_range "$_c6" 1 "$_old6" || return 1
        [ "$_c0" -lt "$_old0" ] && [ "$_c0" -lt "$a" ] && a=$_c0
        [ "$_c6" -lt "$_old6" ] && [ "$_c6" -lt "$b" ] && b=$_c6
    fi
    if [ "$1" -gt 0 ]; then
        pm_atomic "$PM_STAGE" "$a $b" && pm_atomic "$PM_DIR/.level" "$1" || return 1
    fi
    pm_write_cap "$CFG/policy0/scaling_max_freq" "$a" &&
        pm_write_cap "$CFG/policy6/scaling_max_freq" "$b" || return 1
    pm_get r0 "$CFG/policy0/scaling_max_freq" && pm_range "$r0" 1 "$a" &&
        pm_get r6 "$CFG/policy6/scaling_max_freq" && pm_range "$r6" 1 "$b" || return 1
    [ "$1" -gt 0 ] || rm -f "$PM_STAGE" "$PM_DIR/.level"
    STAGE=$1
    LAST_CHANGE=$PM_NOW
    COOL_SINCE=""
    pm_logn "stage: level=$STAGE ceiling=$a/$b tc=$TC ts=$TS"
}
trip() {
    STAGE=3
    COOL_SINCE=""
    REASON=$1
    pm_atomic "$PM_DIR/.tripped" "$REASON" || touch "$PM_DIR/.tripped"
    pm_logw "trip: reason=$REASON tc=$TC ts=$TS"
    sh "$PM_DIR/restore.sh" >/dev/null || touch "$PM_DIR/.restore_pending"
    rm -f "$PM_STAGE" "$PM_DIR/.level"
}

STAGE=0
COOL_SINCE=""
REASON=""
TICK=0
PREV=0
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
    TICK=$((TICK+1))
    pm_now || exit 1
    if [ $((PM_NOW-PREV)) -gt 3 ]; then COOL_SINCE=""; fi
    PREV=$PM_NOW
    [ $((TICK % 30)) -ne 1 ] || pm_build_zone_cache
    pm_thresholds
    TRIPC=$PM_TRIPC
    TRIPS=$PM_TRIPS
    VALID=1
    pm_sample || VALID=0
    TC=$PM_TMAX
    TS=$PM_TSKIN
    if [ "$(getprop init.svc.mi_thermald)" != running ]; then
        VALID=0
        start mi_thermald 2>/dev/null
    fi
    if [ -f "$PM_DIR/.config_pending" ] || ! pm_config_valid; then VALID=0; fi
    if [ -f "$PM_DIR/.tripped" ] && [ "$STAGE" -ne 3 ]; then
        STAGE=3; COOL_SINCE=""; REASON=apply_failed
    fi
    pm_decide
    if [ "$STAGE" = 3 ] && [ -f "$PM_DIR/.restore_pending" ]; then
        COOL_SINCE=""
        if [ $((TICK % 30)) -eq 0 ]; then DECISION=restore; else DECISION=hold; fi
    fi

    # Never push through lower system limits during cooling or kernel control.
    if [ "$DECISION" = hold ] && [ "$STAGE" -lt 3 ]; then
        pm_get c0 "$CFG/policy0/scaling_max_freq"
        pm_get c6 "$CFG/policy6/scaling_max_freq"
        if [ "$STAGE" -gt 0 ]; then
            read -r a b < "$PM_STAGE" || DECISION=restore
            pm_range "$c0" 1 "$a" && pm_range "$c6" 1 "$b" || DECISION=restore
        elif [ "$ZONES_KERNEL" = module ] && [ ! -s "$PM_DIR/.thermal_mode" ]; then
            DECISION=restore
        elif read -r a b < "$PM_TARGET" && pm_num "$c0" && pm_num "$c6" &&
             { [ "$c0" -gt "$a" ] || [ "$c6" -gt "$b" ]; }; then
            DECISION=cap
        fi
    fi
    if [ "$DECISION" != hold ] && pm_lock; then
        pm_guard_up || break
        case "$DECISION" in
            cap)
                if [ "$c0" -gt "$a" ]; then pm_write_cap "$CFG/policy0/scaling_max_freq" "$a" || trip cap_failed; fi
                if [ "$STAGE" = 0 ] && [ "$c6" -gt "$b" ]; then pm_write_cap "$CFG/policy6/scaling_max_freq" "$b" || trip cap_failed; fi ;;
            down) stage_to $((STAGE+1)) || trip write_failed ;;
            restore)
                if [ "$VALID" != 1 ]; then trip sensors
                elif [ "$TS" -ge "$TRIPS" ]; then trip skin
                elif [ "$TC" -ge "$TRIPC" ]; then trip silicon
                else trip unconfirmed; fi ;;
            recover)
                if ! pm_sample || [ "$PM_TMAX" -gt $((TRIPC-_dc)) ] || [ "$PM_TSKIN" -gt $((TRIPS-_ds)) ]; then
                    COOL_SINCE=""
                elif [ "$STAGE" = 3 ]; then
                    if pm_apply_all; then
                        rm -f "$PM_DIR/.tripped"
                        STAGE=0
                        LAST_CHANGE=$PM_NOW
                        pm_logn "rearm: valid cooldown"
                    else trip apply_failed; fi
                else
                    stage_to $((STAGE-1)) || trip write_failed
                fi ;;
        esac
        pm_unlock
    fi
    case "$STAGE" in
        3) state="tripped $REASON" ;;
        0) state=on ;;
        *) state="backoff $STAGE" ;;
    esac
    pm_atomic "$PM_STATE" "$state|$TC|$TS|$VALID|$PM_NOW"
    echo "$PM_NOW" > "$PM_DIR/.heartbeat"
    if [ $((TICK % 30)) -eq 0 ]; then
        pm_logd "alive stage=$STAGE tc=$TC ts=$TS valid=$VALID real=$PM_REAL"
        pm_log_trim
    fi
    sleep 1
done
if { [ -f "$PM_DIR/disable" ] || [ -f "$PM_DIR/remove" ]; } && [ ! -f "$PM_OFF" ]; then
    while ! pm_lock; do sleep 1; done
    [ -f "$PM_OFF" ] || sh "$PM_DIR/restore.sh" >/dev/null
fi
