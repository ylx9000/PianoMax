#!/system/bin/sh
# PianoMax - read-only 10-section diagnostic sweep
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.

[ -n "${PM_DIR:-}" ] || PM_DIR=$(cd "$(dirname "$0")" 2>/dev/null && pwd)
OK=0; WARN=0; FAIL=0

say_info() { echo "[INFO] $1"; }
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
        pm_resolve_scenes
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
    pm_nolimit_on && say_ok "no step-down; absolute overdrive (nolimit=1)" || say_ok "nolimit mode off"
    _sc=$(pm_cat "$TM/sconfig")
    _ts=$(pm_cat "$TM/temp_state")
    _cnl=$(pm_cat "$TM/cpu_nolimit_temp")
    echo "  thermal_message: sconfig=${_sc:-na} temp_state=${_ts:-na} cpu_nolimit_temp=${_cnl:-na}"
    echo "  gpu thermal_pwrlevel=$(pm_cat "$GPU/thermal_pwrlevel") max_pwrlevel=$(pm_cat "$GPU/max_pwrlevel") min_pwrlevel=$(pm_cat "$GPU/min_pwrlevel")"
    _mpk=$(pm_cat /sys/kernel/msm_performance/parameters/cpu_max_freq)
    _mpm=$(pm_cat /sys/module/msm_performance/parameters/cpu_max_freq)
    [ -n "$_mpk" ] && echo "  msm_perf(kernel) cpu_max_freq=$_mpk"
    [ -n "$_mpm" ] && echo "  msm_perf(module) cpu_max_freq=$_mpm"
    _qlpm=$(pm_cat /sys/devices/system/cpu/qcom_lpm/parameters/sleep_disabled)
    [ -n "$_qlpm" ] && echo "  qcom_lpm sleep_disabled=$_qlpm"
    echo "  hal_svcs: perf2=$(getprop init.svc.perf2-hal-1-0) miperf2=$(getprop init.svc.miperf2-hal) poweropt=$(getprop init.svc.poweropt-service)"
    _pcpus=""
    for _pc in /sys/class/thermal/cooling_device*; do
        [ -d "$_pc" ] || continue
        _pct=$(pm_cat "$_pc/type")
        case "$_pct" in pause-cpu*)
            _pcs=$(pm_cat "$_pc/cur_state")
            [ "${_pcs:-0}" != "0" ] && _pcpus="$_pcpus ${_pct}=${_pcs}" ;;
        esac
    done
    [ -n "$_pcpus" ] && say_warn "active pause-cpu cdevs:$_pcpus" || say_ok "no active pause-cpu throttling"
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

# Match the most recent decision for EACH cluster, only from this boot.
# A value in a policy table alone is not evidence of a live cap.
pm_match_system_caps() {
    [ "$THERM" = running ] && [ ! -f "$PM_DIR/.thermal_mode" ] &&
        [ ! -f "$PM_STAGE" ] && [ "$(pm_cat "$PM_DIR/.zones")" = kernel ] || return 1
    [ "$A0" -le "$TG0" ] && [ "$A6" -le "$TG6" ] || return 1
    [ -r /data/vendor/thermal/thermal.dump ] || return 1
    _events=$(tail -n 512 /data/vendor/thermal/thermal.dump 2>/dev/null | awk -v a="$A0" -v b="$A6" '
        /\[SS-CPU0\]/ { t0=substr($0,1,14); m0=index($0,"[cpu0 " a "]") }
        /\[SS-CPU6\]/ { t6=substr($0,1,14); m6=index($0,"[cpu6 " b "]") }
        END { if (m0 && m6) print t0 "," t6 }')
    [ -n "$_events" ] || return 1
    read -r _up _idle < /proc/uptime || return 1
    _now=$(date +%s); _year=$(date +%Y)
    for _when in "${_events%,*}" "${_events#*,}"; do
        _ts=$(date -d "$_year-$_when" +%s 2>/dev/null) || return 1
        pm_num "$_ts" && [ "$_ts" -le "$_now" ] && [ "$((_now-_ts))" -le "${_up%%.*}" ] || return 1
    done
}

hdr "4. ceiling effectiveness"
CFG=/sys/devices/system/cpu/cpufreq
A0=$(cat "$CFG/policy0/scaling_max_freq" 2>/dev/null)
A6=$(cat "$CFG/policy6/scaling_max_freq" 2>/dev/null)
C0=$(cat "$CFG/policy0/scaling_cur_freq" 2>/dev/null)
C6=$(cat "$CFG/policy6/scaling_cur_freq" 2>/dev/null)
TG0=$(pm_base0); TG6=$(pm_base6)
STV=$(pm_cat "$PM_STAGE")
echo "  kHz (policy0/policy6): base=$TG0/$TG6 max=$A0/$A6 cur=$C0/$C6"
echo "  hw tops: $(pm_cat "$CFG/policy0/cpuinfo_max_freq") / $(pm_cat "$CFG/policy6/cpuinfo_max_freq")"
_valid=1
pm_range "$A0" 1 10000000 || { say_fail "policy0 scaling_max unreadable"; _valid=0; }
pm_range "$A6" 1 10000000 || { say_fail "policy6 scaling_max unreadable"; _valid=0; }
if [ -f "$PM_OFF" ] || [ -f "$PM_DIR/disable" ]; then
    say_info "module off, skipping CPU target comparison"
elif [ -f "$PM_DIR/.applying" ] || [ -f "$PM_DIR/.restore_pending" ]; then
    say_info "apply/restore pending, recheck CPU limits afterwards"
elif [ "$_valid" = 1 ]; then
    _goal0=$TG0; _goal6=$TG6; _owner="configured target"
    if [ -f "$PM_STAGE" ]; then
        _goal0=${STV%% *}; _goal6=${STV#* }; _owner="module back-off"
        [ "$STV" = "$_goal0 $_goal6" ] || _goal6=""
    fi
    if ! pm_range "$_goal0" 1 10000000 || ! pm_range "$_goal6" 1 10000000; then
        say_warn "invalid CPU target ($_owner), comparison skipped"
    elif [ "$A0/$A6" = "$_goal0/$_goal6" ]; then
        say_ok "CPU ceiling matches $_owner ($A0/$A6 kHz)"
    elif pm_match_system_caps; then
        say_info "CPU caps match HyperOS thermal.dump SS-CPU0/SS-CPU6 this boot: $A0/$A6 kHz ($_events)"
    else
        say_warn "CPU ceiling mismatch: $_owner=$_goal0/$_goal6 max=$A0/$A6 kHz; source unconfirmed"
    fi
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
ORPHAN=0
POLL=0
PROTECTED_TOT=0
for z in /sys/class/thermal/thermal_zone*; do
    [ -d "$z" ] || continue
    zn=${z##*/}; zn=${zn#thermal_zone}
    zt=""; IFS= read -r zt 2>/dev/null < "$z/type"
    prot=0
    pm_zone_spoofable "$zn" "$zt" || {
        if pm_nolimit_on && pm_zone_is_od_extra "$zn" "$zt" && [ "$zt" != "ddr" ] && [ "$zt" != "socd" ]; then
            :
        else
            prot=1; PROTECTED_TOT=$((PROTECTED_TOT + 1))
        fi
    }
    v=$(cat "$z/temp" 2>/dev/null)
    if [ "$v" = "25000" ] && [ -f "$PM_SAVED/emulated/$zn" ]; then
        EMU=$((EMU+1))
        if [ "$prot" = "1" ]; then
            POLL=$((POLL+1))
            echo "  PROTECTED zone emulated: $z ($zt)"
        fi
    elif [ "$v" = "25000" ] && [ -f "$PM_SAVED/override" ] && [ ! -f "$PM_SAVED/emulated/$zn" ]; then
        ORPHAN=$((ORPHAN+1))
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
    lock)
        [ "$EMU" -eq 0 ] && say_ok "framework override active without zone emulation" \
            || say_fail "$EMU zone(s) unexpectedly emulated in lock tier" ;;
    *)
        [ "$EMU" -eq 0 ] && say_ok "no temperature emulation residue" \
            || say_fail "$EMU zone(s) still emulated with the switch off"
        if timeout 2 dumpsys thermalservice 2>/dev/null | grep -q 'IsStatusOverride: *true'; then
            say_fail "thermalservice status override still active with spoof off"
        fi ;;
esac
[ "$ORPHAN" -eq 0 ] || say_warn "$ORPHAN zone(s) read exactly 25 C without snapshot while override active"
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
        *)
            if pm_nolimit_on; then
                case "$PM_OD_EXTRA_ZONES" in
                    *" $zn "*) continue ;;
                esac
            fi
            UNGOV="$UNGOV $zn"; UNGOVN=$((UNGOVN + 1)) ;;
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
    if [ "$NE" = "0" ]; then
        say_ok "no error-level lines"
    else
        # Report prior errors separately once superseded by a verified apply_done failures=0 or restore_done.
        _pending_errors=$(awk '
            $3=="E" {
                if ($4=="profile" && $5=="apply_abort" && $0 ~ /precheck temp\/sensors/) next;
                e++
            }
            $3=="N" && $4=="ui" && $5=="apply_done" && $6=="failures=0" { e=0 }
            $3=="N" && $4=="restore" && $5=="restore_done" { e=0 }
            END { print e+0 }' "$LOGF")
        if [ "$_pending_errors" = 0 ] && [ ! -f "$PM_DIR/.restore_pending" ] &&
           { [ "$(pm_cat "$PM_DIR/.failures")" = 0 ] || [ -f "$PM_OFF" ]; }; then
            say_info "$NE historical error(s) superseded by a later verified apply/restore. Review below."
        else
            say_fail "$NE error lines in module log, $_pending_errors not superseded"
        fi
        awk '$3 == "E"' "$LOGF" | tail -3 | sed 's/^/    last E: /'
    fi
    if [ "$NW" = 0 ]; then
        say_ok "no warning-level lines"
    else
        _clamps=$(awk '$3=="W" && $5=="apply_cpu" && $6=="transient_clamp" {n++} END {print n+0}' "$LOGF")
        [ "$_clamps" = 0 ] || say_info "transient_clamp history: $_clamps (see section 4 for live ceilings)"
        _other=$((NW - _clamps))
        [ "$_other" -le 0 ] || say_warn "$_other other warning line(s) in log; review timestamps"
        awk '$3 == "W"' "$LOGF" | tail -3 | sed 's/^/    last W: /'
    fi
    _pr444=$(grep -c 'policy_retry.*restored_mode=444' "$LOGF" 2>/dev/null) || _pr444=0
    if [ "$_pr444" -gt 0 ]; then
        say_info "historical 0444 policy retries: $_pr444 (see section 9 for live modes)"
    fi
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
[ -z "$STV" ] || say_info "back-off checkpoint: $STV"

hdr "9. conflict module scan"
_cf_out=$(pm_scan_conflicts 2>/dev/null)
if [ -z "$_cf_out" ]; then
    say_ok "no tuning candidates found"
else
    while IFS='|' read -r _cid _creason; do
        [ -n "$_cid" ] && say_info "tuning candidate: $_cid ($_creason)"
    done <<PM_ITEMS
$_cf_out
PM_ITEMS
fi

# Script signatures and process presence do not identify the current writer.
_core_fixed=""; _ro=""
for _cpu in 0 6; do
    _ctl="/sys/devices/system/cpu/cpu$_cpu/core_ctl"
    if [ -d "$_ctl" ]; then
        _en=$(pm_cat "$_ctl/enable")
        _min=$(pm_cat "$_ctl/min_cpus"); _max=$(pm_cat "$_ctl/max_cpus")
        _active=$(pm_cat "$_ctl/active_cpus")
        _mode=$(stat -c %a "$_ctl/min_cpus" 2>/dev/null)
        echo "  cpu$_cpu min=$_min max=$_max active=$_active enable=$_en min_mode=$_mode"
        if [ "$_en" = 1 ] && pm_range "$_min" 1 8 && [ "$_min" = "$_max" ] && [ "$_mode" = 444 ]; then
            _core_fixed="$_core_fixed cpu$_cpu"
        fi
    fi
    for _node in scaling_min_freq scaling_max_freq; do
        _mode=$(stat -c %a "$CFG/policy$_cpu/$_node" 2>/dev/null)
        [ "$_mode" != 444 ] || _ro="$_ro policy$_cpu/$_node"
    done
done
if [ -n "$_core_fixed" ]; then
    _src="writer unknown"
    _net=/data/adb/modules/NETIF_CPUS
    if [ -f "$_net/service.sh" ] && [ ! -e "$_net/disable" ] && [ ! -e "$_net/remove" ] &&
       pidof netif_cpus >/dev/null 2>&1 && grep -q 'core_ctl/max_cpus' "$_net/service.sh" &&
       grep -q 'chmod a-w .*min_cpus' "$_net/service.sh"; then
        _src="matches active NETIF_CPUS service.sh (core count, not frequency)"
    fi
    say_warn "core_ctl min=max with read-only min_cpus (0444):$_core_fixed; $_src"
fi
[ -z "$_ro" ] || say_warn "read-only CPU policy (0444):$_ro; writer unknown"

hdr "10. storage & zram health"
pm_storage_values
case "$_ulife:$_ueol" in
    -:-) echo "  ufs: unavailable" ;;
    :*|*:|*'|'*) say_fail "ufs: malformed health fields" ;;
    *) echo "  ufs: life_used=$_ulife eol_reserved=$_ueol" ;;
esac
if [ -d /sys/block/zram0 ]; then
    echo "  zram0: algo=$_zalgo disk=$_zdisk MB orig=$_zorig MB compr=$_zcompr MB ratio=$_zr backing_dev=$_zbd"
    if ! pm_num "$_zdisk" || { [ "$_zdisk" = 0 ] && [ "$(awk -v d="$_zds" 'BEGIN {print (d >= 1048576)}')" = 1 ]; }; then
        say_fail "zram0: invalid size conversion"
    fi
else
    echo "  zram0: absent"
fi
if [ -s "$PM_UPMIG" ]; then echo "  custom upmigrate=$(pm_cat "$PM_UPMIG")"; fi
if [ -s "$PM_DIR/.skips" ]; then
    _n_skip=$(pm_cat "$PM_DIR/.skips")
    echo "  optional skips (last apply): $_n_skip"
    if [ "$_n_skip" != 0 ] && [ -s "$PM_DIR/.skip_details" ]; then
        echo "  count / reason / node (first 128 records)"
        awk 'NF>=3 && NR<=128 {print "    " $0}' "$PM_DIR/.skip_details"
    fi
fi
if [ -d "$PM_SAVED/relock" ] && [ -n "$(find "$PM_SAVED/relock" -type f | head -n 1)" ]; then
    say_fail "policy mode rollback pending"
fi

echo ""
echo "==== summary: ok=$OK warn=$WARN fail=$FAIL ===="
[ "$FAIL" -gt 0 ] && exit 1
exit 0
