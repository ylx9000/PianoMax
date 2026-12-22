#!/system/bin/sh
# PianoMax - read-only 10-section diagnostic sweep
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.

[ -n "${PM_DIR:-}" ] || PM_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd)
OK=0; WARN=0; FAIL=0

say_ok()   { echo "[ OK ] $1"; OK=$((OK+1)); }
say_warn() { echo "[WARN] $1"; WARN=$((WARN+1)); }
say_fail() { echo "[FAIL] $1"; FAIL=$((FAIL+1)); }
hdr()      { echo ""; echo "==== $1 ===="; }

hdr "1. module presence"
if [ -d "$PM_DIR" ]; then
    say_ok "module dir present: $PM_DIR"
    if [ -f "$PM_DIR/disable" ]; then say_warn "module is DISABLED (disable file present)"; else say_ok "module enabled"; fi
else
    say_fail "module dir missing -- install first"
    echo ""; echo "summary: ok=$OK warn=$WARN fail=$FAIL"; exit 1
fi

. "$PM_DIR/lib/common.sh" 2>/dev/null
: "${PM_COMP:=diag}"

hdr "2. guard instance & lock"
# Verify /proc/<pid>/cmdline directly and skip our own process tree.
GPIDS=""
MYSELF=$$
for c in $(pgrep -f "$PM_DIR/guard.sh" 2>/dev/null); do
    [ "$c" = "$MYSELF" ] && continue
    ppid=$(awk '/^PPid:/{print $2}' "/proc/$c/status" 2>/dev/null)
    case " $MYSELF $c " in *" $ppid "*) continue ;; esac
    _cmd=$(tr '\000' ' ' 2>/dev/null < "/proc/$c/cmdline")
    case "$_cmd" in
        sh*"$PM_DIR/guard.sh"*|/system/bin/sh*"$PM_DIR/guard.sh"*|/system/bin/mksh*"$PM_DIR/guard.sh"*|"$PM_DIR/guard.sh"*)
            GPIDS="$GPIDS $c" ;;
    esac
done
GPIDS=$(echo $GPIDS)
LOCKPID=$(cat "$PM_DIR/.guard_lock/pid" 2>/dev/null)
N=$(echo $GPIDS | wc -w)
[ -z "$GPIDS" ] && N=0
if [ -f "$PM_OFF" ] || [ -f "$PM_DIR/disable" ]; then
    say_ok "guard not required while disabled"
elif [ "$N" -eq 0 ]; then
    say_fail "no guard running (lock pid: ${LOCKPID:-none})"
elif [ "$N" -eq 1 ]; then
    if [ "$GPIDS" = "$LOCKPID" ]; then
        say_ok "single guard, pid $GPIDS, holds the lock"
    else
        say_fail "single guard pid $GPIDS but lock records $LOCKPID -- lock mismatch"
    fi
else
    say_fail "MULTIPLE guard instances: $(echo $GPIDS | tr '\n' ' ') (lock: ${LOCKPID:-none})"
fi

hdr "3. thermal table ownership"
[ ! -f "$PM_DIR/.restore_pending" ] || say_fail "restore pending, retry restore"
. "$PM_DIR/lib/thermal.sh"
[ ! -e "$T_STAMP" ] || say_warn "legacy table marker present; restore before enabling"
legacy=0
for scene in $T_SCENES; do
    if pm_is_own_table "$T_DIR/$scene"; then
        say_fail "legacy module table: $scene; keep module off and verify the original backup"
        legacy=$((legacy+1))
    fi
done
[ "$legacy" -ne 0 ] || say_ok "no known PianoMax tables detected in vendor scenes"
if [ -d "$T_BACK" ]; then
    pm_backup_complete && say_warn "previous thermal backup still present" ||
        say_warn "legacy or incomplete thermal backup; preserve for recovery"
fi
echo "  gpu thermal_pwrlevel=$(pm_cat "$GPU/thermal_pwrlevel") max_pwrlevel=$(pm_cat "$GPU/max_pwrlevel") min_pwrlevel=$(pm_cat "$GPU/min_pwrlevel")"
THERM=$(getprop init.svc.mi_thermald)
THERM_PID=$(pidof mi_thermald 2>/dev/null | awk '{print $1}')
[ "$THERM" = "running" ] && say_ok "mi_thermald running (pid=${THERM_PID:-unknown})" || say_fail "mi_thermald state: $THERM (pid=${THERM_PID:-none})"
if [ -f /data/vendor/thermal/decrypt.txt ]; then
    _dsz=$(stat -c %s /data/vendor/thermal/decrypt.txt 2>/dev/null || echo unknown)
    echo "  decrypt.txt: present (${_dsz} bytes)"
else
    echo "  decrypt.txt: missing"
fi

hdr "4. ceiling effectiveness"
CFG=/sys/devices/system/cpu/cpufreq
A0=$(cat "$CFG/policy0/scaling_max_freq" 2>/dev/null)
A6=$(cat "$CFG/policy6/scaling_max_freq" 2>/dev/null)
C0=$(cat "$CFG/policy0/scaling_cur_freq" 2>/dev/null)
C6=$(cat "$CFG/policy6/scaling_cur_freq" 2>/dev/null)
echo "  policy0 max=$A0 cur=$C0 / policy6 max=$A6 cur=$C6"
pm_range "$A0" 1 10000000 || say_fail "policy0 scaling_max unreadable"
pm_range "$A6" 1 10000000 || say_fail "policy6 scaling_max unreadable"
HW0=$(cat "$CFG/policy0/cpuinfo_max_freq" 2>/dev/null)
HW6=$(cat "$CFG/policy6/cpuinfo_max_freq" 2>/dev/null)
echo "  hw tops: $HW0 / $HW6"
if [ -n "$A0" ] && [ -n "$HW0" ] && [ "$A0" -lt "$HW0" ] && [ ! -f "$PM_DIR/.thermal_mode" ]; then
    TG0=$(cat "$PM_DIR/.target" 2>/dev/null | cut -d' ' -f1)
    if [ "$A0" = "$TG0" ]; then
        say_ok "little matches configured target $A0 kHz (preset/slider)"
    else
        say_warn "ceiling below hw top without an owned table -- daemon or someone else is clamping"
    fi
fi
if [ -n "$A6" ] && [ -n "$HW6" ] && [ "$A6" -lt "$HW6" ]; then
    STV=$(cat "$PM_DIR/.stage" 2>/dev/null)
    ST6=$(echo $STV | cut -d' ' -f2)
    TG6=$(cat "$PM_DIR/.target" 2>/dev/null | cut -d' ' -f2)
    case "$A6" in
        "$ST6") say_warn "prime clamped to $A6 kHz by OUR back-off (stage: $STV) -- not a fault, cools down automatically" ;;
        "$TG6") say_ok "prime matches configured target $A6 kHz (preset/slider)" ;;
        *)      say_warn "prime clamped to $A6 kHz (target=${TG6:-none}, stage=${STV:-none}) -- mi_thermald or cloud control is enforcing" ;;
    esac
fi
DIAGPID=${LOCKPID:-$(echo $GPIDS | cut -d' ' -f1)}
CG=""
[ -n "$DIAGPID" ] && CG=$(grep '^0::' /proc/$DIAGPID/cgroup 2>/dev/null | cut -d: -f3)
if [ -z "$DIAGPID" ]; then
    say_warn "guard cgroup: skipped (no guard pid)"
elif [ "$CG" != "/" ]; then
    say_warn "guard cgroup: $CG (not root -- Android freezer may freeze it)"
else
    say_ok "guard in root cgroup (freezer-safe)"
fi
FRZ=$(cat /sys/fs/cgroup/uid_0/cgroup.freeze 2>/dev/null)
[ -n "$FRZ" ] && echo "  uid_0 cgroup.freeze=$FRZ"

hdr "5. residue checks"
# A real 25 C reading alone is not evidence of emulation.
EMU=0
for mark in "$PM_SAVED"/emulated/*; do
    [ -f "$mark" ] || continue
    EMU=$((EMU+1))
    say_fail "legacy temperature override marker: zone ${mark##*/}"
done
[ "$EMU" -gt 0 ] || say_ok "no legacy temperature override markers"
[ -d "$PM_PERSIST/thermal" ] && echo "  note: $PM_PERSIST/thermal backup exists (revert data available)"
[ -d "$PM_DIR/.thermal_orig" ] && echo "  note: .thermal_orig snapshot exists (revert data available)"

hdr "6. tripwire coverage"
pm_build_zone_cache
pm_thresholds
if pm_sample; then
    say_ok "sensor peaks (mC): CPU=$PM_CPU_PEAK GPU=$PM_GPU_PEAK DDR=$PM_DDR_PEAK aux=$PM_TSKIN"
    pm_below_limits || say_warn "at or above threshold: $(pm_heat_reason)"
else
    say_fail "check CPU, GPU, DDR and auxiliary sensors before enabling"
fi
echo "  limits (mC): CPU/GPU=$PM_TRIPC DDR=$PM_TRIPDDR aux=$PM_TRIPS"
OFFLIST=""; OFFN=0
STOCKLIST=""; STOCKN=0
for z in /sys/class/thermal/thermal_zone*; do
    m=""; IFS= read -r m 2>/dev/null < "$z/mode"
    [ "$m" = "disabled" ] || continue
    zn=${z##*/}; zn=${zn#thermal_zone}
    if [ -f "$PM_SAVED/sys/class/thermal/thermal_zone$zn/mode" ]; then
        OFFLIST="$OFFLIST $zn"; OFFN=$((OFFN + 1))
    else
        STOCKLIST="$STOCKLIST $zn"; STOCKN=$((STOCKN + 1))
    fi
done
if [ "$OFFN" -eq 0 ]; then
    say_ok "no module-disabled thermal zones"
else
    say_fail "legacy disabled zones still tracked:$OFFLIST"
fi
[ "$STOCKN" -gt 0 ] && echo "  stock-disabled zone(s) untouched by module:$STOCKLIST"

hdr "7. log summary"
LOGF="$PM_DIR/pianomax.log"
if [ -f "$LOGF" ]; then
    NE=$(awk '$3 == "E"' "$LOGF" 2>/dev/null | wc -l)
    NW=$(awk '$3 == "W"' "$LOGF" 2>/dev/null | wc -l)
    ND=$(awk '$3 == "D"' "$LOGF" 2>/dev/null | wc -l)
    echo "  lines: E=$NE W=$NW D=$ND (info/notice not counted)"
    [ "$NE" = "0" ] && say_ok "no error-level lines" || { say_fail "$NE error lines"; awk '$3 == "E"' "$LOGF" | tail -3 | sed 's/^/    last E: /'; }
    [ "$NW" = "0" ] && say_ok "no warning-level lines" || { say_warn "$NW warning lines"; awk '$3 == "W"' "$LOGF" | tail -3 | sed 's/^/    last W: /'; }
else
    say_warn "no log file yet (fresh install?)"
fi
echo "  --- last 5 lines ---"
tail -5 "$LOGF" 2>/dev/null | sed 's/^/  /'

hdr "8. state drift"
CUR=$(cat "$PM_DIR/.profile" 2>/dev/null)
case "$CUR" in
    省电) PK=powersave ;; 均衡) PK=balanced ;; 性能) PK=performance ;;
    极限) PK=extreme ;; 狂暴) PK=overdrive ;; *) PK=balanced ;;
esac
LINE=$(grep "^$PK	" "$PM_DIR/presets.txt" 2>/dev/null | head -n 1)
if [ -n "$LINE" ] && [ -f "$PM_DIR/.target" ]; then
    P0=$(echo "$LINE" | cut -f3); P6=$(echo "$LINE" | cut -f4)
    T=$(cat "$PM_DIR/.target")
    T0=$(echo "$T" | cut -d' ' -f1); T6=$(echo "$T" | cut -d' ' -f2)
    if [ "$T0" = "$P0" ] && [ "$T6" = "$P6" ]; then
        say_ok ".target matches preset $PK ($T0/$T6)"
    else
        say_warn ".target $T0/$T6 differs from preset $PK row $P0/$P6 (slider override or stale state)"
    fi
else
    say_warn ".profile or .target missing (fresh install?)"
fi
[ -f "$PM_DIR/.stage" ] && say_warn ".stage present: $(cat "$PM_DIR/.stage") (legacy protection marker)"

hdr "9. conflict module scan"
_cf_out=$(pm_scan_conflicts 2>/dev/null)
if [ -z "$_cf_out" ]; then
    say_ok "no conflicting active modules detected"
else
    while IFS='|' read -r _cid _creason; do
        [ -n "$_cid" ] && say_warn "potential conflict: $_cid ($_creason)"
    done <<PM_ITEMS
$_cf_out
PM_ITEMS
fi

hdr "10. storage & zram health"
_ufs=$(pm_ufs_health 2>/dev/null)
_ulife=${_ufs%%|*}; _ueol=${_ufs#*|}
if [ "$_ulife" = "-" ] && [ "$_ueol" = "-" ]; then
    echo "  ufs: unavailable"
else
    echo "  ufs: life_used=${_ulife} eol_reserved=${_ueol}"
fi
if [ -d /sys/block/zram0 ]; then
    _za=$(cat /sys/block/zram0/comp_algorithm 2>/dev/null | sed -n 's/.*\[\([^]]*\)\].*/\1/p')
    _zds=$(cat /sys/block/zram0/disksize 2>/dev/null)
    _zmm=$(cat /sys/block/zram0/mm_stat 2>/dev/null)
    _zbd=$(cat /sys/block/zram0/backing_dev 2>/dev/null | tr -d ' \t\r\n')
    _zd_mb=0; pm_num "$_zds" && _zd_mb=$((_zds / 1048576))
    set -- $_zmm
    _zo_b=${1:-0}; _zc_b=${2:-0}
    _zo_mb=0; _zc_mb=0; _zr="-"
    pm_num "$_zo_b" && _zo_mb=$((_zo_b / 1048576))
    pm_num "$_zc_b" && _zc_mb=$((_zc_b / 1048576))
    if pm_num "$_zo_b" && pm_num "$_zc_b" && [ "$_zc_b" -gt 0 ]; then
        _zr="$(awk -v o="$_zo_b" -v c="$_zc_b" 'BEGIN{printf "%.2fx", o/c}' 2>/dev/null || echo '-')"
    fi
    echo "  zram0: algo=${_za:-unknown} disk=${_zd_mb}MB orig=${_zo_mb}MB compr=${_zc_mb}MB ratio=${_zr} backing_dev=${_zbd:-none}"
else
    echo "  zram0: absent"
fi

echo ""
echo "==== summary: ok=$OK warn=$WARN fail=$FAIL ===="
[ "$FAIL" -gt 0 ] && exit 1
exit 0
