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
        snapshot | full | presets | log | diag | export_log | export_summary) return 0 ;;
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

# Use pm-fast binary directly when available; fall back to status.sh.
cmd_snapshot() {
    if [ -x "$MODDIR/bin/pm-fast" ]; then
        "$MODDIR/bin/pm-fast" status "${1:-full}"
    else
        . "$MODDIR/status.sh"
    fi
}

cmd_clear_trip() {
    pm_enter start
    [ ! -e "$PM_DIR/.applying" ] && [ ! -f "$PM_DIR/.restore_pending" ] || { echo err:restore_failed; exit 2; }
    [ ! -f "$PM_OFF" ] || { echo err:switched_off; exit 2; }
    pm_config_valid || { echo err:config; exit 2; }
    pm_build_zone_cache
    pm_thresholds
    pm_thermal_ready &&
        [ "$(getprop init.svc.mi_thermald)" = running ] || { echo err:cooling; exit 2; }
    pm_guard_stop || { echo err:guard; exit 2; }
    rm -f "$PM_STAGE" "$PM_DIR/.level" "$PM_DIR/.tripped" "$PM_OFF"
    sh "$MODDIR/tune.sh" on
}

cmd_compact() {
    pm_enter compact
    _before=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo 2>/dev/null)
    pm_num "$_before" || _before=0
    _wb=0
    if [ -e /sys/block/zram0/writeback ] && [ -r /sys/block/zram0/backing_dev ]; then
        _bd=$(pm_cat /sys/block/zram0/backing_dev | tr -d ' \t\r\n')
        if [ -n "$_bd" ] && [ "$_bd" != "none" ] && [ "$_bd" != "chp" ]; then
            _lim=/sys/block/zram0/writeback_limit
            _en=/sys/block/zram0/writeback_limit_enable
            if pm_get _le "$_en" && pm_get _lv "$_lim" && pm_num "$_lv" &&
               { [ "$_le" = 1 ] || [ "$_le" = 0 ]; }; then
                _quota=131072
                if [ "$_le" = 1 ] && [ "$_lv" -lt "$_quota" ]; then _quota=$_lv; fi
                _touched=0
                if [ "$_quota" -gt 0 ] && echo 1 2>/dev/null > "$_en"; then
                    if ! echo "$_quota" 2>/dev/null > "$_lim"; then
                        echo "$_le" 2>/dev/null > "$_en"
                        echo err:write
                        exit 3
                    fi
                    _touched=1
                    if [ "$(pm_cat "$_en")" = 1 ] && [ "$(pm_cat "$_lim")" = "$_quota" ] &&
                       echo all 2>/dev/null > /sys/block/zram0/idle; then
                        for _wt in incompressible idle; do
                            echo "$_wt" 2>/dev/null > /sys/block/zram0/writeback && _wb=1
                        done
                    fi
                fi
                if [ "$_touched" = 1 ]; then
                    if [ "$_le" = 0 ]; then
                        _quota_ok=1
                        echo "$_lv" 2>/dev/null > "$_lim" || _quota_ok=0
                        echo 0 2>/dev/null > "$_en" && [ "$_quota_ok" = 1 ] || { echo err:write; exit 3; }
                    elif [ "$_lv" -gt "$_quota" ]; then
                        pm_get _left "$_lim" && pm_range "$_left" 0 "$_quota" &&
                            echo $((_lv-_quota+_left)) 2>/dev/null > "$_lim" || { echo err:write; exit 3; }
                    fi
                fi
            fi
        fi
    fi
    # Only drop clean page cache (never bump min_free_kbytes, which stalls the UI).
    [ -e /proc/sys/vm/drop_caches ] && echo 1 > /proc/sys/vm/drop_caches 2>/dev/null || true
    [ -e /proc/sys/vm/compact_memory ] && echo 1 > /proc/sys/vm/compact_memory 2>/dev/null || true
    _after=$(awk '/^MemAvailable:/{print $2}' /proc/meminfo 2>/dev/null)
    pm_num "$_after" || _after=$_before
    _freed=$(( (_after - _before) / 1024 ))
    [ "$_freed" -ge 0 ] || _freed=0
    pm_logn "compact: freed_mb=$_freed wb=$_wb"
    echo "ok:$_freed"
}

# A requested lock is not an applied lock. Check live nodes after the batch.
pm_cooler_readback() {
    _cl_diff=""
    _cl_g0=""; _cl_g6=""; _cl_m0=""; _cl_m6=""; _cl_f=""; _cl_if=""; _cl_sl=""
    pm_get _cl_g0 "$CFG/policy0/scaling_governor" || _cl_diff="${_cl_diff}gov0:unreadable,"
    pm_get _cl_g6 "$CFG/policy6/scaling_governor" || _cl_diff="${_cl_diff}gov6:unreadable,"
    pm_get _cl_m0 "$CFG/policy0/scaling_min_freq" || _cl_diff="${_cl_diff}min0:unreadable,"
    pm_get _cl_m6 "$CFG/policy6/scaling_min_freq" || _cl_diff="${_cl_diff}min6:unreadable,"
    pm_get _cl_f "$GPU/min_pwrlevel" || _cl_diff="${_cl_diff}gpu_minp:unreadable,"
    pm_get _cl_if "$GPU/ifpc" || _cl_diff="${_cl_diff}ifpc:unreadable,"
    pm_get _cl_sl /sys/devices/system/cpu/qcom_lpm/parameters/sleep_disabled || _cl_diff="${_cl_diff}sleep:unreadable,"
    if [ "$1" = 1 ]; then
        _cl_x0=""; _cl_x6=""; _cl_gx=""; _cl_d=""; _cl_l=""
        pm_get _cl_x0 "$CFG/policy0/scaling_max_freq" || _cl_diff="${_cl_diff}max0:unreadable,"
        pm_get _cl_x6 "$CFG/policy6/scaling_max_freq" || _cl_diff="${_cl_diff}max6:unreadable,"
        pm_get _cl_gx "$GPU/max_pwrlevel" || _cl_diff="${_cl_diff}gpu_maxp:unreadable,"
        [ "$_cl_gx" = 0 ] || _cl_diff="${_cl_diff}gpu_maxp=$_cl_gx!=0,"
        [ "$_cl_x0/$_cl_x6" = "$PM_CTX_A/$PM_CTX_B" ] || _cl_diff="${_cl_diff}max=$_cl_x0/$_cl_x6!=$PM_CTX_A/$PM_CTX_B,"
        [ "$_cl_g0/$_cl_g6" = performance/performance ] || _cl_diff="${_cl_diff}gov=$_cl_g0/$_cl_g6,"
        [ "$_cl_m0/$_cl_m6" = "$PM_CTX_A/$PM_CTX_B" ] || _cl_diff="${_cl_diff}min=$_cl_m0/$_cl_m6!=$PM_CTX_A/$PM_CTX_B,"
        [ "$_cl_f/$_cl_if" = 0/0 ] || _cl_diff="${_cl_diff}gpu=$_cl_f/$_cl_if!=0/0,"
        { [ "$_cl_sl" = 1 ] || [ "$_cl_sl" = Y ]; } || _cl_diff="${_cl_diff}sleep=$_cl_sl,"
        pm_get _cl_d "$BUS/DDR/soc:qcom,memlat:ddr:prime/min_freq" || _cl_diff="${_cl_diff}ddr:unreadable,"
        pm_get _cl_l "$BUS/LLCC/soc:qcom,memlat:llcc:prime/min_freq" || _cl_diff="${_cl_diff}llcc:unreadable,"
        [ "$_cl_d $_cl_l" = "$(pm_cat "$PM_BUS")" ] || _cl_diff="${_cl_diff}bus=$_cl_d/$_cl_l,"
        for _cl_node in "$BUS/DDR/soc:qcom,memlat:ddr:prime/max_freq" "$BUS/LLCC/soc:qcom,memlat:llcc:prime/max_freq"; do
            [ -f "$_cl_node" ] || continue
            case "$_cl_node" in */DDR/*) _cl_want=$_cl_d ;; *) _cl_want=$_cl_l ;; esac
            [ "$(pm_cat "$_cl_node")" = "$_cl_want" ] || _cl_diff="${_cl_diff}bus_cap:$_cl_node,"
        done
        [ "$(getprop init.svc.poweropt-service)" != running ] || _cl_diff="${_cl_diff}poweropt=running,"
    else
        _cl_d=""; _cl_l=""
        [ "$_cl_g0" != performance ] && [ "$_cl_g6" != performance ] || _cl_diff="${_cl_diff}gov=$_cl_g0/$_cl_g6,"
        pm_range "$_cl_m0" 1152000 "${PM_CTX_A:-3532800}" || _cl_diff="${_cl_diff}min0=$_cl_m0,"
        pm_range "$_cl_m6" 1401600 "${PM_CTX_B:-4320000}" || _cl_diff="${_cl_diff}min6=$_cl_m6,"
        pm_get _cl_d "$BUS/DDR/soc:qcom,memlat:ddr:prime/min_freq" || _cl_diff="${_cl_diff}ddr:unreadable,"
        pm_get _cl_l "$BUS/LLCC/soc:qcom,memlat:llcc:prime/min_freq" || _cl_diff="${_cl_diff}llcc:unreadable,"
        [ "$_cl_d/$_cl_l" = "2092000/806000" ] || _cl_diff="${_cl_diff}bus=$_cl_d/$_cl_l!=2092000/806000,"
        pm_range "$_cl_f" 0 12 || _cl_diff="${_cl_diff}gpu_minp=$_cl_f,"
        [ "$_cl_if" = 1 ] || _cl_diff="${_cl_diff}ifpc=$_cl_if!=1,"
        { [ "$_cl_sl" = 0 ] || [ "$_cl_sl" = N ]; } || _cl_diff="${_cl_diff}sleep=$_cl_sl,"
        [ ! -f "$PM_SAVED/services/poweropt-service" ] || _cl_diff="${_cl_diff}poweropt_saved=exists,"
    fi
    _cl_diff=${_cl_diff%,}
    [ -z "$_cl_diff" ]
}

# Do not attempt any locking writes if the required controls are absent.
pm_cooler_preflight() {
    for _cl_path in "$GPU/idle_timer" "$GPU/wake_nice" "$GPU/wake_timeout" "$GPU/ifpc" \
        "$GPU/max_pwrlevel" "$GPU/min_pwrlevel" /sys/devices/system/cpu/qcom_lpm/parameters/sleep_disabled \
        "$BUS/LLCC/soc:qcom,memlat:llcc:prime/min_freq"; do
        [ -r "$_cl_path" ] || { pm_logw "cooler: missing $_cl_path"; return 1; }
    done
    for _cl_dom in prime prime-latfloor gold gold-compute; do
        [ -r "$BUS/DDR/soc:qcom,memlat:ddr:$_cl_dom/min_freq" ] || {
            pm_logw "cooler: missing DDR $_cl_dom"; return 1;
        }
    done
}
pm_cooler_abort() {
    # Release the request first. Fall back to verified stock rather than leaving
    # a partly pinned system for the guard to reapply.
    pm_policy_batch_end || true
    rm -f "$PM_COOLER_LOCK" "$PM_CPUIDLE" "$PM_DIR/.gov" "$PM_MIN_TARGET" "$PM_GPU_MINP"
    touch "$PM_DIR/.restore_pending" "$PM_OFF"
    if sh "$MODDIR/tune.sh" off >/dev/null 2>&1; then
        pm_logw "cooler: failed, reverted to stock and switched off"
        echo err:cooler_restored
    else
        touch "$PM_DIR/.restore_pending"
        echo err:restore_failed
    fi
    exit 3
}

pm_cooler_result() {
    _cl_r=0
    while ! pm_cooler_readback "$1"; do
        if [ "$_cl_r" -ge 12 ]; then
            pm_logw "cooler: readback incomplete request=$1 diff=${_cl_diff:-unknown}"
            pm_cooler_abort
        fi
        if [ "$1" = 0 ] && { [ "$_cl_r" -eq 4 ] || [ "$_cl_r" -eq 8 ]; }; then
            pm_policy_batch_begin || true
            pm_wr_opt "$CFG/policy0/scaling_min_freq" 1152000 >/dev/null 2>&1 || true
            pm_wr_opt "$CFG/policy6/scaling_min_freq" 1401600 >/dev/null 2>&1 || true
            pm_policy_batch_end || true
        fi
        sleep 0.1
        _cl_r=$((_cl_r+1))
    done
    if [ "$_cl_fail" = 1 ] || [ "${PM_FAILS:-0}" -gt 0 ]; then
        pm_logw "cooler: write incomplete request=$1 fails=${PM_FAILS:-0} cl_fail=$_cl_fail"
        pm_cooler_abort
    fi
    pm_logn "cooler: verified request=$1 retries=$_cl_r gov=$_cl_g0/$_cl_g6 min=$_cl_m0/$_cl_m6 gpu=$_cl_f ifpc=$_cl_if sleep=$_cl_sl"
    rm -f "$PM_DIR/.applying" || pm_cooler_abort
    echo "ok:$1"
    exit 0
}

pm_bump_switch_gen() {
    _sg=$(cat "$PM_DIR/.switch_gen" 2>/dev/null)
    case "$_sg" in ''|*[!0-9]*) _sg=0 ;; esac
    pm_atomic "$PM_DIR/.switch_gen" "$((_sg + 1))" || true
    case "$(cat "$PM_DIR/.bgsync_state" 2>/dev/null)" in
        pending:*) rm -f "$PM_DIR/.bgsync_state" ;;
    esac
}

cmd_set() {
    k=$1; v=$2
    [ -n "$k" ] && [ -n "$v" ] || { echo "err:missing"; exit 2; }
    pm_enter set
    [ -f "$PM_OFF" ] && { echo "err:switched_off"; exit 2; }
    if [ "$k" != "nolimit" ] || [ "$v" = "1" ] || [ "$v" = "on" ]; then
        pm_config_valid && pm_guard_healthy || { echo err:guard; exit 2; }
        pm_build_zone_cache
        pm_thresholds
        _pm_allow_cool=0
        case "$k:$v" in
            zones:off|cooler_lock:0|cooler_lock:off|spoof:off|nolimit:0|nolimit:off|cpuidle:0|cpuidle:off|trip:*|trip_skin:*)
                _pm_allow_cool=1 ;;
            cpu_max0:*)
                pm_num "$v" && [ "$v" -le "$(pm_base0)" ] && _pm_allow_cool=1 ;;
            cpu_max6:*)
                pm_num "$v" && [ "$v" -le "$(pm_base6)" ] && _pm_allow_cool=1 ;;
            gpu_lvl:*)
                pm_num "$v" && [ "$v" -ge "$(pm_gpu_level)" ] && _pm_allow_cool=1 ;;
            refresh:*)
                _cur_rfr=$(pm_cat "$PM_DIR/.refresh_cache")
                if pm_num "$v" && { [ "$v" -le 90 ] || { pm_num "$_cur_rfr" && [ "$v" -le "$_cur_rfr" ]; }; }; then
                    _pm_allow_cool=1
                fi ;;
        esac
        if [ "$_pm_allow_cool" != 1 ]; then
            pm_thermal_ready ||
                { echo err:cooling; exit 2; }
        fi
    fi
    pm_bump_switch_gen

    case "$k" in
        nolimit)
            . "$MODDIR/lib/apply.sh"
            case "$v" in
                1|on)
                    [ "$(pm_preset_key)" = overdrive ] && pm_rom_supported || { echo err:unsupported_rom; exit 2; }
                    pm_atomic "$PM_ZONES" module || { echo err:config; exit 3; }
                    pm_atomic "$PM_NOLIMIT" 1 || { echo err:config; exit 3; }
                    if ! rm -f "$PM_DIR/.nolimit_optout"; then
                        pm_atomic "$PM_NOLIMIT" 0
                        echo err:config; exit 3
                    fi
                    _res=$(sh "$MODDIR/tune.sh" apply)
                    case "$_res" in
                        ok:on) ;;
                        warn:*) echo "$_res"; exit 0 ;;
                        *) echo "$_res"; exit 3 ;;
                    esac
                    echo "ok:1"; exit 0 ;;
                0|off)
                    touch "$PM_DIR/.nolimit_optout" || { echo err:config; exit 3; }
                    pm_atomic "$PM_NOLIMIT" 0 || { echo err:config; exit 3; }
                    if ! pm_od_release_extras; then
                        touch "$PM_DIR/.restore_pending"
                        sh "$MODDIR/tune.sh" off >/dev/null
                        echo err:restore_failed; exit 3
                    fi
                    # Re-enable OD-extra thermal zones (ddr/socd/camera/video/dsp/nsp) disabled by overdrive.
                    pm_build_zone_cache
                    for _ez in $PM_OD_EXTRA_ZONES; do
                        pm_restore_one_snap "/sys/class/thermal/thermal_zone$_ez/mode" >/dev/null 2>&1 || true
                    done
                    [ -s "$PM_DIR/.spoof" ] && apply_temp_spoof >/dev/null 2>&1 || true
                    echo "ok:0"; exit 0 ;;
                *) echo err:bad_value; exit 2 ;;
            esac ;;
        cpuidle)
            . "$MODDIR/lib/apply.sh"
            case "$v" in
                1|on) pm_atomic "$PM_CPUIDLE" 1 || { echo err:config; exit 3; }; tune_cpuidle; echo "ok:1"; exit 0 ;;
                0|off) pm_atomic "$PM_CPUIDLE" 0 || { echo err:config; exit 3; }; tune_cpuidle; echo "ok:0"; exit 0 ;;
                *) echo err:bad_value; exit 2 ;;
            esac ;;
        cooler_lock)
            . "$MODDIR/lib/apply.sh"
            [ "$(pm_preset_key)" = overdrive ] || { echo err:overdrive_only; exit 2; }
            case "$v" in
                1|on)
                    [ "$(pm_cat "$PM_ZONES")" = module ] || { echo err:zones_kernel; exit 2; }
                    pm_cooler_preflight || { echo err:cooler_verify; exit 3; } ;;
                0|off) ;;
                *) echo err:bad_value; exit 2 ;;
            esac
            touch "$PM_DIR/.applying" || { echo err:config; exit 3; }
            _cl_fail=0
            pm_policy_batch_begin || true
            case "$v" in
                1|on)
                    rm -f "$PM_DIR/.cooler_optout" || pm_cooler_abort
                    pm_atomic "$PM_COOLER_LOCK" 1 || pm_cooler_abort
                    pm_atomic "$PM_CPUIDLE" 1 || pm_cooler_abort
                    pm_load_ctx
                    pm_atomic "$PM_MIN_TARGET" "$PM_CTX_A $PM_CTX_B" || pm_cooler_abort
                    pm_atomic "$PM_GPU" 0 || pm_cooler_abort
                    pm_atomic "$PM_GPU_MINP" 0 || pm_cooler_abort
                    rm -f "$PM_DIR/.gov"
                    pm_load_ctx
                    pin_cpu >/dev/null 2>&1 || _cl_fail=1
                    pin_bus >/dev/null 2>&1 || _cl_fail=1
                    pin_gpu >/dev/null 2>&1 || _cl_fail=1
                    tune_cpuidle >/dev/null 2>&1 || true
                    pin_boost_daemons >/dev/null 2>&1 || true
                    pm_policy_batch_end || true
                    pm_cooler_result 1 ;;
                0|off)
                    touch "$PM_DIR/.cooler_optout" || pm_cooler_abort
                    rm -f "$PM_COOLER_LOCK" "$PM_CPUIDLE" "$PM_DIR/.gov" || pm_cooler_abort
                    pm_atomic "$PM_MIN_TARGET" "1152000 1401600" || pm_cooler_abort
                    pm_atomic "$PM_GPU_MINP" 12 || pm_cooler_abort
                    pm_load_ctx
                    pin_cpu >/dev/null 2>&1 || _cl_fail=1
                    [ "$PM_GOV" = walt ] && pm_tune_walt_policies >/dev/null 2>&1 || true
                    pin_bus >/dev/null 2>&1 || _cl_fail=1
                    pin_gpu >/dev/null 2>&1 || _cl_fail=1
                    tune_cpuidle >/dev/null 2>&1 || true
                    if [ -f "$PM_SAVED/services/poweropt-service" ]; then
                        start poweropt-service >/dev/null 2>&1 && rm -f "$PM_SAVED/services/poweropt-service" || true
                    fi
                    pm_policy_batch_end || true
                    pm_cooler_result 0 ;;
                *) pm_policy_batch_end || true; echo err:bad_value; exit 2 ;;
            esac ;;
        joyose)
            . "$MODDIR/lib/apply.sh"
            case "$v" in
                1|on) pm_atomic "$PM_JOYOSE" 1 || { echo err:config; exit 3; }; tune_joyose || { echo err:write; exit 3; }; echo "ok:1"; exit 0 ;;
                0|off) pm_atomic "$PM_JOYOSE" 0 || { echo err:config; exit 3; }; tune_joyose || { echo err:write; exit 3; }; echo "ok:0"; exit 0 ;;
                *) echo err:bad_value; exit 2 ;;
            esac ;;
        upmigrate)
            pm_num "$v" || { echo "err:not_a_number"; exit 2; }
            pm_range "$v" 10 95 || { echo "err:out_of_range"; exit 2; }
            . "$MODDIR/lib/apply.sh"
            pm_atomic "$PM_UPMIG" "$v" || { echo err:config; exit 3; }
            _dn=$((v - 15)); [ "$_dn" -ge 5 ] || _dn=5
            _up_cur=$(pm_cat /proc/sys/walt/sched_upmigrate)
            set -- $_up_cur
            if [ "$#" -lt 2 ]; then
                pm_walt_migrate_pair /proc/sys/walt/sched_upmigrate /proc/sys/walt/sched_downmigrate "$v" "$_dn"
            else
                pm_walt_migrate_pair /proc/sys/walt/sched_upmigrate /proc/sys/walt/sched_downmigrate "$v $((v + 10))" "$_dn $((_dn + 10))"
            fi
            pm_walt_migrate_pair /proc/sys/walt/sched_group_upmigrate /proc/sys/walt/sched_group_downmigrate "$v" "$_dn"
            echo "ok:$v"; exit 0 ;;
        cpu_min0|cpu_min6)
            pm_num "$v" || { echo "err:not_a_number"; exit 2; }
            if [ "$k" = "cpu_min0" ]; then
                pm_range "$v" 556800 3532800 || { echo "err:out_of_range"; exit 2; }
                _max=$(pm_base0)
                [ "$v" -le "$_max" ] || v=$_max
                node=$CFG/policy0/scaling_min_freq
                pair="$v $(pm_min6)"
                [ -n "$(pm_min6)" ] || pair="$v 1017600"
            else
                pm_range "$v" 1017600 4320000 || { echo "err:out_of_range"; exit 2; }
                _max=$(pm_base6)
                [ "$v" -le "$_max" ] || v=$_max
                node=$CFG/policy6/scaling_min_freq
                pair="$(pm_min0) $v"
                [ -n "$(pm_min0)" ] || pair="556800 $v"
            fi
            pm_atomic "$PM_MIN_TARGET" "$pair" || { echo err:config; exit 3; }
            pm_wr "$node" "$v" || { echo err:write; exit 3; }
            echo "ok:$v"; exit 0 ;;
        cpu_max0|cpu_max6)
            pm_num "$v" || { echo "err:not_a_number"; exit 2; }
            # Keep exact ladder hits untouched; only snap off-ladder requests.
            if [ "$k" = "cpu_max0" ]; then
                [ "$v" -ge 556800 ] && [ "$v" -le 3532800 ] || { echo "err:out_of_range"; exit 2; }
                case " $(pm_ladder "$CFG/policy0" 2>/dev/null) " in
                    *" $v "*) ;;
                    *) v=$(pm_step_down "$CFG/policy0" "$v" 100) ;;
                esac
                node=$CFG/policy0/scaling_max_freq
                pair="$v $(pm_base6)"
            else
                pm_range "$v" 1017600 4320000 || { echo err:out_of_range; exit 2; }
                case " $(pm_ladder "$CFG/policy6" 2>/dev/null) " in
                    *" $v "*) ;;
                    *) v=$(pm_step_down "$CFG/policy6" "$v" 100) ;;
                esac
                node=$CFG/policy6/scaling_max_freq
                pair="$(pm_base0) $v"
            fi
            # Lower live and stored floor before reducing ceiling so min <= max always holds.
            _min_node="${node%/*}/scaling_min_freq"
            _live_min=$(pm_cat "$_min_node")
            if pm_num "$_live_min" && [ "$_live_min" -gt "$v" ]; then
                pm_wr_opt "$_min_node" "$v"
            fi
            if [ -s "$PM_MIN_TARGET" ] && read -r _sm0 _sm6 2>/dev/null < "$PM_MIN_TARGET" &&
               pm_num "$_sm0" && pm_num "$_sm6"; then
                if [ "$k" = "cpu_max0" ] && [ "$_sm0" -gt "$v" ]; then
                    pm_atomic "$PM_MIN_TARGET" "$v $_sm6" || { echo err:config; exit 3; }
                elif [ "$k" = "cpu_max6" ] && [ "$_sm6" -gt "$v" ]; then
                    pm_atomic "$PM_MIN_TARGET" "$_sm0 $v" || { echo err:config; exit 3; }
                fi
            fi
            pm_write_cap "$node" "$v" && pm_get got "$node" || { echo err:write; exit 3; }
            pm_atomic "$PM_TARGET" "$pair" || { echo err:config; exit 3; }
            [ "$got" = "$v" ] || { echo "warn:clamped:$got"; exit 0; }
            echo "ok:$v"; exit 0 ;;
        gov)
            case "$v" in
                performance|walt|schedutil|powersave)
                    pm_remember "$CFG/policy0/scaling_governor" && pm_remember "$CFG/policy6/scaling_governor" ||
                        { echo err:write; exit 3; }
                    old0=$(pm_cat "$CFG/policy0/scaling_governor")
                    old6=$(pm_cat "$CFG/policy6/scaling_governor")
                    _gw_rc=0
                    pm_write_node "$CFG/policy0/scaling_governor" "$v" || _gw_rc=1
                    pm_write_node "$CFG/policy6/scaling_governor" "$v" || _gw_rc=1
                    g0=""; g6=""
                    IFS= read -r g0 2>/dev/null < "$CFG/policy0/scaling_governor"
                    IFS= read -r g6 2>/dev/null < "$CFG/policy6/scaling_governor"
                    if [ "$_gw_rc" != 0 ] || [ "$g0" != "$v" ] || [ "$g6" != "$v" ]; then
                        pm_loge "governor_set: REJECTED v=$v kernel_kept=$g0/$g6"
                        pm_write_node "$CFG/policy0/scaling_governor" "$old0" || pm_loge "governor: rollback policy0 failed"
                        pm_write_node "$CFG/policy6/scaling_governor" "$old6" || pm_loge "governor: rollback policy6 failed"
                        echo "err:gov_rejected"
                        exit 2
                    fi
                    pm_atomic "$PM_DIR/.gov" "$v" || { echo err:config; exit 3; }
                    if [ "$v" = walt ] && [ "$(pm_zones_kernel)" = no ]; then
                        . "$MODDIR/lib/apply.sh"
                        pm_tune_walt_policies
                    fi
                    pm_logn "governor_set: v=$v"
                    echo "ok:$v"; exit 0 ;;
                *) echo "err:bad_governor"; exit 2 ;;
            esac ;;
        trip|trip_skin)
            case "$v" in 0*) echo err:out_of_range; exit 2 ;; esac
            pm_num "$v" || { echo "err:not_a_number"; exit 2; }
            cur=$(cat "$PM_TRIP" 2>/dev/null || echo "105000 60000")
            a=$(echo "$cur" | cut -d' ' -f1); b=$(echo "$cur" | cut -d' ' -f2)
            pm_num "$a" || a=105000; pm_num "$b" || b=60000
            if [ "$k" = "trip" ]; then
                [ "$v" -ge 85000 ] && [ "$v" -le 120000 ] || { echo "err:out_of_range"; exit 2; }
                a=$v
            else
                [ "$v" -ge 45000 ] && [ "$v" -le 90000 ] || { echo "err:out_of_range"; exit 2; }
                b=$v
            fi
            pm_atomic "$PM_TRIP" "$a $b" || { echo err:config; exit 3; }; echo "ok:$a $b"; exit 0 ;;
        watchdog)
            pm_num "$v" || { echo "err:not_a_number"; exit 2; }
            [ "$v" -ge 60000 ] && [ "$v" -le 600000 ] || { echo "err:out_of_range"; exit 2; }
            pm_setting global watchdog_timeout_millis "$v" || { echo err:write; exit 3; }
            got=$(settings get global watchdog_timeout_millis 2>/dev/null)
            [ "$got" = "$v" ] || { echo "err:readback_$got"; exit 3; }
            rm -f "$PM_SAVED/.watchdog_cache"
            echo "ok:$v"; exit 0 ;;
        refresh)
            pm_num "$v" || { echo "err:not_a_number"; exit 2; }
            [ "$v" -ge 60 ] && [ "$v" -le 144 ] || { echo "err:out_of_range"; exit 2; }
            pm_setting secure user_refresh_rate "$v" && pm_setting secure miui_refresh_rate "$v" || { echo err:write; exit 3; }
            got=$(settings get secure user_refresh_rate 2>/dev/null)
            [ "$got" = "$v" ] || { echo "err:readback_$got"; exit 3; }
            echo "$v" 2>/dev/null > "$PM_DIR/.refresh_cache"
            echo "ok:$v"; exit 0 ;;
        zones)
            _z_req="$v"
            . "$MODDIR/lib/apply.sh"
            . "$MODDIR/lib/thermal.sh"
            case "$v" in
                on)
                    pm_rom_supported && [ "$(pm_preset_key)" != powersave ] ||
                        { echo err:unsupported_rom; exit 2; }
                    [ "$PM_DDR_OK" = 1 ] && [ "$PM_DDR_PEAK" -lt "$PM_TRIPDDR" ] ||
                        { echo err:cooling; exit 2; }
                    new=module ;;
                off)
                    _was_cl=0
                    [ -f "$PM_COOLER_LOCK" ] && _was_cl=1
                    rm -f "$PM_NOLIMIT" "$PM_COOLER_LOCK" "$PM_CPUIDLE" "$PM_DIR/.gov"
                    if [ "$_was_cl" = 1 ]; then
                        rm -f "$PM_MIN_TARGET" "$PM_GPU_MINP"
                    fi
                    pm_od_release_extras >/dev/null 2>&1 || true
                    pm_build_zone_cache
                    for _ez in $PM_OD_EXTRA_ZONES; do
                        pm_restore_one_snap "/sys/class/thermal/thermal_zone$_ez/mode" >/dev/null 2>&1 || true
                    done
                    new=kernel ;;
                *) echo err:bad_value; exit 2 ;;
            esac
            pm_atomic "$PM_ZONES" "$new" && pm_reconcile || {
                pm_atomic "$PM_ZONES" kernel
                pm_atomic "$PM_DIR/.tripped" table_failed
                sh "$PM_DIR/restore.sh" >/dev/null
                echo err:table_failed; exit 3
            }
            if [ "$new" = kernel ]; then
                pm_policy_batch_begin || true
                pm_load_ctx
                pin_cpu >/dev/null 2>&1 || true
                [ "$PM_GOV" = walt ] && pm_tune_walt_policies >/dev/null 2>&1 || true
                pin_bus >/dev/null 2>&1 || true
                pin_gpu >/dev/null 2>&1 || true
                pm_wr_opt "$GPU/min_pwrlevel" 12
                for _gn in "$GPU/idle_timer" "$GPU/ifpc" "$GPU/default_pwrlevel" "$GPU/devfreq/min_freq" "$GPU/bus_split" "$GPU/throttling"; do
                    pm_restore_one_snap "$_gn" >/dev/null 2>&1 || true
                done
                tune_cpuidle >/dev/null 2>&1 || true
                if [ -f "$PM_SAVED/services/poweropt-service" ]; then
                    start poweropt-service >/dev/null 2>&1 && rm -f "$PM_SAVED/services/poweropt-service" || true
                fi
                pm_policy_batch_end || true
            fi
            echo "ok:$_z_req"; exit 0 ;;
        spoof)
            . "$MODDIR/lib/apply.sh"
            PM_SPOOF_STATE="$PM_DIR/.spoof"
            _had_sp=0; _prev_sp=""
            [ -f "$PM_DIR/.spoof" ] && { _had_sp=1; IFS= read -r _prev_sp 2>/dev/null < "$PM_DIR/.spoof"; }
            case "$v" in
                off)    rm -f "$PM_DIR/.spoof" ;;
                lock)   pm_atomic "$PM_DIR/.spoof" lock || { echo err:config; exit 3; } ;;
                normal) pm_atomic "$PM_DIR/.spoof" normal || { echo err:config; exit 3; } ;;
                max|on) pm_atomic "$PM_DIR/.spoof" max || { echo err:config; exit 3; } ;;
                *)      echo "err:bad_value"; exit 2 ;;
            esac
            if ! apply_temp_spoof >/dev/null 2>&1; then
                if [ "$_had_sp" = "1" ]; then echo "$_prev_sp" > "$PM_DIR/.spoof"; else rm -f "$PM_DIR/.spoof"; fi
                apply_temp_spoof >/dev/null 2>&1 || pm_clear_spoof
                echo "err:spoof_apply"; exit 2
            fi
            echo "ok:$v"
            exit 0 ;;
    esac

    if [ "$k" = "gpu_lvl" ]; then
        pm_num "$v" || { echo "err:not_a_number"; exit 2; }
        [ "$v" -ge 0 ] && [ "$v" -le 12 ] || { echo "err:out_of_range"; exit 2; }
        if [ "$(pm_zones_kernel)" = yes ]; then
            pm_gpu_allowed "$v" || { echo "err:gpu_thermal"; exit 3; }
        fi
        lvl=$(node_of gpu_lvl)
        _minp=$(pm_gpu_minp)
        [ "$_minp" -ge "$v" ] || _minp=$v
        pm_remember "$lvl" || true
        pm_remember "$GPU/min_pwrlevel" || true
        _cmin=$(pm_cat "$GPU/min_pwrlevel")
        if pm_num "$_cmin" && [ "$_cmin" -lt "$v" ]; then
            pm_wr "$GPU/min_pwrlevel" "$_minp" || { echo err:write; exit 3; }
            pm_wr "$lvl" "$v" || { echo "err:write"; exit 3; }
        else
            pm_wr "$lvl" "$v" || { echo "err:write"; exit 3; }
            pm_wr "$GPU/min_pwrlevel" "$_minp" || { echo err:write; exit 3; }
        fi
        pm_atomic "$PM_GPU" "$v" || { echo err:config; exit 3; }
        pm_atomic "$PM_GPU_MINP" "$_minp" || true
        got=$(cat "$lvl" 2>/dev/null)
        [ "$got" = "$v" ] || { echo "warn:clamped:$got"; exit 0; }
        echo "ok:$v"; exit 0
    fi
    if [ "$k" = "gpu_minp" ]; then
        pm_num "$v" || { echo "err:not_a_number"; exit 2; }
        [ "$v" -ge 0 ] && [ "$v" -le 13 ] || { echo "err:out_of_range"; exit 2; }
        if [ "$(pm_zones_kernel)" = yes ]; then
            pm_gpu_allowed "$v" || { echo "err:gpu_thermal"; exit 3; }
        fi
        _gl=$(pm_gpu_level)
        if [ "$(pm_zones_kernel)" = yes ]; then
            _cmax=$(pm_cat "$GPU/max_pwrlevel")
            pm_num "$_cmax" && [ "$_cmax" -gt "$_gl" ] && _gl=$_cmax
        fi
        [ "$v" -ge "$_gl" ] || v=$_gl
        pm_remember "$GPU/min_pwrlevel" || true
        pm_wr "$GPU/min_pwrlevel" "$v" || { echo err:write; exit 3; }
        pm_atomic "$PM_GPU_MINP" "$v" || { echo err:config; exit 3; }
        echo "ok:$v"; exit 0
    fi
    if [ "$k" = "ddr" ] || [ "$k" = "llcc" ]; then
        pm_num "$v" || { echo "err:not_a_number"; exit 2; }
        set -- $(bounds "$k")
        lo=$1; hi=$2
        [ "$v" -ge "$lo" ] && [ "$v" -le "$hi" ] || { echo "err:out_of_range"; exit 2; }
        node=$(node_of "$k") || { echo "err:unknown_key"; exit 2; }
        if [ "$k" = "ddr" ]; then
            _bdom="$BUS/DDR"
            _bpair="$v $(pm_bus_llcc)"
        else
            _bdom="$BUS/LLCC"
            _bpair="$(pm_bus_ddr) $v"
        fi
        # Raise voter max_freq ceilings before writing a higher min_freq.
        for _bx in "$_bdom"/*memlat*/max_freq "$_bdom"/*bwmon*/max_freq; do
            [ -e "$_bx" ] || continue
            pm_get _bx_cur "$_bx" && pm_num "$_bx_cur" && [ "$_bx_cur" -lt "$v" ] && pm_wr_opt "$_bx" "$v"
        done
        pm_wr "$node" "$v" || { echo "err:write_failed"; exit 3; }
        for _bn in "$_bdom"/*memlat*/min_freq "$_bdom"/*bwmon*/min_freq; do
            [ -e "$_bn" ] && [ "$_bn" != "$node" ] && pm_wr_opt "$_bn" "$v"
        done
        pm_wr_opt "$_bdom/boost_freq" "$v"
        pm_atomic "$PM_BUS" "$_bpair" || { echo err:config; exit 3; }
        back=$(cat "$node" 2>/dev/null)
        set -- $back; back=${1%%.*}
        set -- $v;    v=${1%%.*}
        if [ "$back" = "$v" ]; then echo "ok:$back"; else echo "warn:clamped:$back"; fi
        exit 0
    fi
    node=$(node_of "$k") || { echo "err:unknown_key"; exit 2; }
    pm_num "$v" || { echo "err:not_a_number"; exit 2; }
    set -- $(bounds "$k")
    lo=$1; hi=$2
    [ "$v" -ge "$lo" ] && [ "$v" -le "$hi" ] || { echo "err:out_of_range"; exit 2; }

    if pm_wr "$node" "$v"; then
        back=$(cat "$node" 2>/dev/null)
        # Strip trailing ".00" from uclamp readbacks before comparing.
        set -- $back; back=${1%%.*}
        set -- $v;    v=${1%%.*}
        if [ "$back" = "$v" ]; then
            echo "ok:$back"
        elif { [ "$k" = uclamp_min ] || [ "$k" = bg_max ]; } && [ "$v" = 100 ] && [ "$back" = max ]; then
            echo "ok:100"
        else
            echo "warn:clamped:$back"
        fi
    else
        echo "err:write_failed"; exit 3
    fi
}

cmd_presets() {
    [ -f "$MODDIR/presets.txt" ] || { echo "err:no-table"; return 1; }
    grep -v '^#' "$MODDIR/presets.txt" | while IFS="$(printf '\t')" read -r k name c0 c6 gpu ddr rest; do
        echo "$k|$name|$c0|$c6|$gpu|$ddr"
    done
}

audit() { pm_logn "ui_action: $1 (from $2)"; }
audit_result() {
    _ar_op=$1; _ar_rc=$2; _ar_out=$(printf %s "$3" | head -n 1 | tr '\r\n' ' ')
    if [ "$_ar_rc" -ne 0 ]; then
        pm_logw "ui_result: op=$_ar_op rc=$_ar_rc out=$_ar_out"
    else
        pm_logd "ui_result: op=$_ar_op rc=$_ar_rc out=$_ar_out"
    fi
}
caller_surface="webui"
case "$1" in
    presets)  cmd_presets ;;
    snapshot) cmd_snapshot "${2:-full}" ;;
    full)     cmd_snapshot "full" ;;
    log)
        _ln="${2:-500}"
        if [ "$_ln" = "all" ]; then
            [ -f "$PM_LOG" ] && cat "$PM_LOG" 2>/dev/null
        else
            pm_num "$_ln" || _ln=500
            [ "$_ln" -ge 50 ] || _ln=50
            [ "$_ln" -le 2000 ] || _ln=2000
            [ -f "$PM_LOG" ] && tail -n "$_ln" "$PM_LOG" 2>/dev/null
        fi ;;
    diag)
        sh "$MODDIR/piano_diag.sh" ;;
    mail_log|mail)
        . "$MODDIR/lib/export.sh"
        . "$MODDIR/lib/mail.sh"
        pm_mail_log ;;
    export_log)
        . "$MODDIR/lib/export.sh"
        pm_export_log_txt ;;
    export_summary)
        . "$MODDIR/lib/export.sh"
        pm_export_summary_txt ;;
    clear_log)
        : 2>/dev/null > "$PM_LOG" || { echo err:write_failed; exit 3; }
        pm_logn "log_cleared: cleared from $caller_surface"
        echo ok:cleared ;;
    compact)
        audit "compact" "$caller_surface"
        _res=$(cmd_compact)
        _rc=$?
        audit_result "compact" "$_rc" "$_res"
        [ -n "$_res" ] && printf '%s\n' "$_res"
        exit "$_rc" ;;
    set)
        audit "set $2=$3" "$caller_surface"
        _res=$(cmd_set "$2" "$3")
        _rc=$?
        audit_result "set:$2=$3" "$_rc" "$_res"
        [ -n "$_res" ] && printf '%s\n' "$_res"
        exit "$_rc" ;;
    clear_trip)
        audit "clear_trip" "$caller_surface"
        _res=$(cmd_clear_trip)
        _rc=$?
        audit_result "clear_trip" "$_rc" "$_res"
        [ -n "$_res" ] && printf '%s\n' "$_res"
        exit "$_rc" ;;
    toggle|on|off|apply|restore)
        op=$1
        if [ "$op" = toggle ]; then
            if [ -f "$PM_OFF" ]; then op=on; else op=off; fi
        fi
        audit "$op" "$caller_surface"
        _res=$(sh "$MODDIR/tune.sh" "$op")
        _rc=$?
        audit_result "$op" "$_rc" "$_res"
        [ -n "$_res" ] && printf '%s\n' "$_res"
        exit "$_rc" ;;
    *) echo err:bad_command; exit 1 ;;
esac
