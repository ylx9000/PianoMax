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
if [ -f "$PM_DIR/.thermal_mode" ]; then
    MODE=$(cat "$PM_DIR/.thermal_mode")
    say_ok "thermal stamp present: $MODE"
    if [ -f /data/vendor/thermal/decrypt.txt ]; then
        SZ=$(stat -c %s /data/vendor/thermal/decrypt.txt 2>/dev/null)
        say_ok "decrypt.txt live, $SZ bytes"
        if [ -f "$PM_DIR/.thermal_ts" ]; then
            TS_M=$(stat -c %Y "$PM_DIR/.thermal_ts" 2>/dev/null)
            DT_M=$(stat -c %Y /data/vendor/thermal/decrypt.txt 2>/dev/null)
            if [ -n "$TS_M" ] && [ -n "$DT_M" ]; then
                if [ "$DT_M" -ge "$TS_M" ]; then
                    say_ok "reload timestamp consistent ($MODE), active scene unconfirmed"
                else
                    say_warn "table installed but daemon did not re-read -- check current policy"
                fi
            else
                say_warn "install-time reference unreadable -- check current policy"
            fi
        else
            say_warn "no .thermal_ts reference -- check current policy"
        fi
    else
        say_warn "decrypt.txt unavailable -- verify reload in the module log (PID confirmation is supported)"
    fi
    if [ -f "$PM_DIR/thermal/$MODE/thermal-normal.conf" ]; then
        . "$PM_DIR/lib/thermal.sh"
        ENC=$(md5sum "$PM_DIR/thermal/$MODE/thermal-normal.conf" | cut -d' ' -f1)
        _okn=0; _totn=0; _badn=0
        for _s in $T_SCENES; do
            _totn=$((_totn + 1))
            LIVE=$(md5sum "/data/vendor/thermal/config/$_s" 2>/dev/null | cut -d' ' -f1)
            if [ "$LIVE" = "$ENC" ]; then
                _okn=$((_okn + 1))
            else
                _badn=$((_badn + 1))
            fi
        done
        if [ "$_badn" -eq 0 ]; then
            say_ok "all $_okn/$_totn scene thermal tables match ($MODE, md5 $ENC)"
        else
            say_fail "$_badn/$_totn scene tables differ from $MODE (ok=$_okn)"
        fi
        if command -v lsattr >/dev/null 2>&1; then
            _imm=$(lsattr /data/vendor/thermal/config/thermal-normal.conf 2>/dev/null | awk '{print $1}')
            case "$_imm" in *i*) say_ok "thermal-normal.conf immutable lock active" ;; *) say_warn "thermal-normal.conf immutable flag absent ($_imm)" ;; esac
        fi
    fi
    pm_nolimit_on && say_ok "nolimit mode active (no backoff/trip)" || say_ok "nolimit mode off"
    _sc=$(pm_cat "$TM/sconfig")
    [ -n "$_sc" ] && echo "  sconfig=$_sc"
    echo "  gpu thermal_pwrlevel=$(pm_cat "$GPU/thermal_pwrlevel") max_pwrlevel=$(pm_cat "$GPU/max_pwrlevel") min_pwrlevel=$(pm_cat "$GPU/min_pwrlevel")"
else
    _deployed=$(md5sum /data/vendor/thermal/config/thermal-normal.conf 2>/dev/null | cut -d' ' -f1)
    _ours=no
    if [ -n "$_deployed" ]; then
        for _cand in "$PM_DIR"/thermal/*/*.conf; do
            [ -f "$_cand" ] || continue
            if [ "$(md5sum "$_cand" 2>/dev/null | cut -d' ' -f1)" = "$_deployed" ]; then _ours=yes; break; fi
        done
    fi
    if [ "$_ours" = "yes" ]; then
        say_warn "no stamp but OUR table is deployed -- swap failed after the copy; check live state. Re-select the preset to repair"
    else
        say_ok "no table deployed -- system policy"
    fi
fi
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
# emul_temp is write-only (mode 0200), so emulation residue is detected via temp == 25000.
EMU=0
POLL=0
PROTECTED_TOT=0
for z in /sys/class/thermal/thermal_zone*; do
    [ -d "$z" ] || continue
    zn=${z##*/}; zn=${zn#thermal_zone}
    zt=""; IFS= read -r zt 2>/dev/null < "$z/type"
    prot=0
    pm_zone_spoofable "$zn" "$zt" || { prot=1; PROTECTED_TOT=$((PROTECTED_TOT + 1)); }
    v=$(cat "$z/temp" 2>/dev/null)
    [ "$v" = "25000" ] && [ -f "$PM_SAVED/emulated/$zn" ] || continue
    EMU=$((EMU+1))
    if [ "$prot" = "1" ]; then
        POLL=$((POLL+1))
        echo "  PROTECTED zone emulated: $z ($zt)"
    fi
done
case "$(cat "$PM_DIR/.spoof" 2>/dev/null)" in
    on|max|normal)
        if [ "$(pm_zones_kernel)" = "yes" ]; then
            [ "$EMU" -eq 0 ] && say_ok "temp spoof degraded to framework lock (kernel-governed preset, 0 zones at 25 C)" \
                || say_fail "$EMU zone(s) emulated on kernel-governed preset"
        elif [ "$EMU" -gt 0 ]; then
            say_ok "temp spoof active: $EMU zone(s) at 25 C"
        else
            say_warn "spoof tier is emul but no zone reads 25 C (between refreshes)"
        fi ;;
    *)
        [ "$EMU" -eq 0 ] && say_ok "no temperature emulation residue" \
            || say_fail "$EMU zone(s) still emulated with the switch off" ;;
esac
[ "$POLL" -eq 0 ] && say_ok "protection family clean (0 of $PROTECTED_TOT zones emulated)" \
    || say_fail "$POLL protection zone(s) emulated -- spoof escaped its set"
[ -d "$PM_PERSIST/thermal" ] && echo "  note: $PM_PERSIST/thermal backup exists (revert data available)"
[ -d "$PM_DIR/.thermal_orig" ] && echo "  note: .thermal_orig snapshot exists (revert data available)"

hdr "6. tripwire coverage"
pm_zone_cache_ok || pm_build_zone_cache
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
UNGOV=""; UNGOVN=0
for zn in $OFFLIST; do
    case "$PM_SILICON_ZONES" in
        *" $zn "*) ;;
        *) UNGOV="$UNGOV $zn"; UNGOVN=$((UNGOVN + 1)) ;;
    esac
done
if [ "$UNGOVN" -eq 0 ]; then
    say_ok "tripwire covers every module-disabled zone ($OFFN/$OFFN)"
else
    say_warn "$UNGOVN module-disabled zone(s) no tripwire reads:$UNGOV -- governor off, module blind; update PM_SILICON_ZONES"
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
[ -f "$PM_DIR/.stage" ] && say_warn ".stage present: $(cat "$PM_DIR/.stage") (active back-off)"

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
