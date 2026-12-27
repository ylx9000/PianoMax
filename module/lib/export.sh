#!/system/bin/sh
# PianoMax - configuration export
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.
#
# Exports module.prop, presets.txt, and active config into a store-only zip
# (configuration snapshot, not a flashable module archive). Falls back to
# plain kv text if crc32 or unzip validation is unavailable.

if [ -z "${PM_DIR:-}" ] || [ ! -f "$PM_DIR/module.prop" ]; then
    PM_DIR=$(dirname "$0")
    i=0
    while [ "$i" -lt 4 ] && [ ! -f "$PM_DIR/module.prop" ]; do
        PM_DIR=$(dirname "$PM_DIR")
        i=$((i + 1))
    done
fi
[ -f "$PM_DIR/module.prop" ] || PM_DIR=/data/adb/modules/pianomax
command -v pm_profile_name >/dev/null 2>&1 || . "$PM_DIR/lib/common.sh"
: "${PM_COMP:=diag}"

pm_crc32_available() {
    for a in /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox busybox; do
        if "$a" crc32 "$PM_DIR/module.prop" >/dev/null 2>&1; then return 0; fi
    done
    return 1
}

pm_crc32() {
    for a in /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox busybox; do
        _crc_out=$("$a" crc32 "$1" 2>/dev/null) || continue
        set -- $_crc_out
        [ -n "${1:-}" ] && { echo "$1"; return 0; }
    done
    return 1
}

u16() { printf "\x$(printf %02x $(( $1 & 255)))\x$(printf %02x $(( ($1 >> 8) & 255)))"; }
u32() { printf "\x$(printf %02x $(( $1 & 255)))\x$(printf %02x $(( ($1 >> 8) & 255)))\x$(printf %02x $(( ($1 >> 16) & 255)))\x$(printf %02x $(( ($1 >> 24) & 255)))"; }

zip_member() {
    zname="$1"; zsrc="$2"; zout="$3"; zidx="$4"
    off=$(wc -c < "$zout")
    sz=$(wc -c < "$zsrc")
    crc=$(pm_crc32 "$zsrc")
    nl=${#zname}
    {
        u32 0x04034b50; u16 20; u16 0; u16 0
        u16 0; u16 0
        u32 "0x$crc"; u32 "$sz"; u32 "$sz"
        u16 "$nl"; u16 0
        printf '%s' "$zname"
        cat "$zsrc"
    } >> "$zout"
    echo "$off $crc $sz $nl $zname" >> "$zidx"
}

pm_export_run() {
    pm_enter export
    out="$PM_DIR/exports"
    mkdir -p "$out" || return 1
    name="pianomax-config-$(date +%Y%m%d-%H%M%S)-$$"
    kv="$out/$name.txt"
    {
        echo "# PianoMax configuration export"
        echo "# Recorded intent (state files + presets); run status.sh for live readbacks."
        echo "profile=$(pm_profile_name)"
        echo "target=$(cat "$PM_TARGET" 2>/dev/null)"
        echo "trip=$(cat "$PM_TRIP" 2>/dev/null)"
        echo "gpu=$(cat "$PM_GPU" 2>/dev/null)"
        echo "bus=$(cat "$PM_BUS" 2>/dev/null)"
        echo "zones=$(cat "$PM_ZONES" 2>/dev/null)"
        echo "spoof=$(cat "$PM_DIR/.spoof" 2>/dev/null || echo off)"
        echo "gov=$(cat "$PM_DIR/.gov" 2>/dev/null || echo default)"
        echo "thermal_mode=$(cat "$PM_DIR/.thermal_mode" 2>/dev/null)"
        echo ""
        sh "$PM_DIR/profile.sh" list
    } 2>/dev/null > "$kv"
    [ -s "$kv" ] || return 1
    # Apply the same retention limit even when ZIP support is unavailable.
    ls -1t "$out"/pianomax-config-*.txt 2>/dev/null | tail -n +7 |
        while IFS= read -r f; do rm -f "$f" "${f%.txt}.zip"; done
    echo "export: $kv"

    pm_crc32_available || { pm_logw "export: no crc32 applet, kv text only"; return 2; }
    zip="$out/$name.zip"
    idx="$out/.idx"
    : > "$zip"; : > "$idx"
    zip_member "module.prop" "$PM_DIR/module.prop" "$zip" "$idx"
    zip_member "presets.txt" "$PM_DIR/presets.txt" "$zip" "$idx"
    zip_member "config.txt" "$kv" "$zip" "$idx"
    cd_start=$(wc -c < "$zip")
    while read -r off crc sz nl zname; do
        {
            u32 0x02014b50; u16 20; u16 20; u16 0; u16 0
            u16 0; u16 0
            u32 "0x$crc"; u32 "$sz"; u32 "$sz"
            u16 "$nl"; u16 0; u16 0; u16 0; u16 0
            u32 0; u32 "$off"
            printf '%s' "$zname"
        } >> "$zip"
    done < "$idx"
    cdsize=$(( $(wc -c < "$zip") - cd_start ))
    {
        u32 0x06054b50; u16 0; u16 0
        u16 3; u16 3
        u32 "$cdsize"; u32 "$cd_start"
        u16 0
    } >> "$zip"
    rm -f "$idx"

    PM_UNZIP=""
    for u in /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox busybox; do
        if "$u" unzip -t "$zip" >/dev/null 2>&1; then PM_UNZIP="$u unzip"; break; fi
    done
    if [ -z "$PM_UNZIP" ] && command -v unzip >/dev/null 2>&1; then
        if unzip -t "$zip" >/dev/null 2>&1; then PM_UNZIP="unzip"; fi
    fi
    if [ -n "$PM_UNZIP" ]; then
        pm_logn "export: zip=$zip"
        echo "export: $zip"
    else
        rm -f "$zip"
        pm_logw "export: zip FAILED self-check, removed (kv text is the export)"
        echo "export: zip container failed validation; the kv text above is the export"
        return 3
    fi

}

_exp_cr=$(printf '\r')
_exp_nl='
'
_exp_read() {
    _ev=""
    if [ -r "$1" ]; then
        case "$1" in
            /proc/sys/*)
                if [ -n "${KSH_VERSION:-}" ]; then
                    _ev=$(<"$1") 2>/dev/null || :
                else
                    _ev=$(cat "$1" 2>/dev/null) || :
                fi
                _ev=${_ev%%"$_exp_nl"*} ;;
            *)
                IFS= read -r _ev 2>/dev/null < "$1" || : ;;
        esac
        _ev=${_ev%%"$_exp_cr"*}
        if [ "${#_ev}" -gt 160 ]; then _ev=$(printf '%s' "$_ev" | cut -c 1-160); fi
    else
        _ev="<unreadable>"
    fi
}

_exp_kv() {
    [ -e "$2" ] || return 0
    _exp_read "$2"
    printf '%s=%s\n' "$1" "$_ev"
}

_exp_dump_dir() {
    _ed_lbl=$1; _ed_dir=$2; _ed_mode=${3:-0}
    [ -d "$_ed_dir" ] || { echo "  $_ed_lbl: <absent>"; return 0; }
    echo "  $_ed_lbl:"
    for _ed_f in "$_ed_dir"/*; do
        [ -f "$_ed_f" ] || continue
        _ed_n=${_ed_f##*/}
        _exp_read "$_ed_f"
        if [ "$_ed_mode" = "1" ]; then
            _ed_m=$(stat -c %a "$_ed_f" 2>/dev/null || echo "?")
            echo "    $_ed_n [$_ed_m]=$_ev"
        else
            echo "    $_ed_n=$_ev"
        fi
    done
}

_exp_mgr_ver() {
    _mv=""
    if command -v ksud >/dev/null 2>&1; then _mv="ksud:$(ksud --version 2>/dev/null | head -n 1)"; fi
    if [ -z "$_mv" ] && [ -x /data/adb/ksud ]; then _mv="ksud:$(/data/adb/ksud --version 2>/dev/null | head -n 1)"; fi
    if [ -z "$_mv" ] && command -v apd >/dev/null 2>&1; then _mv="apd:$(apd --version 2>/dev/null | head -n 1)"; fi
    if [ -z "$_mv" ] && [ -x /data/adb/apd ]; then _mv="apd:$(/data/adb/apd --version 2>/dev/null | head -n 1)"; fi
    if [ -z "$_mv" ] && command -v magisk >/dev/null 2>&1; then _mv="magisk:$(magisk -v 2>/dev/null | head -n 1)"; fi
    echo "${_mv:-unknown}"
}

# Include diagnostic output, kernel messages and the module log in one redaction pass.
pm_redact_log() {
    sed -E 's/[[:alnum:]_.%+-]+@[[:alnum:].-]+\.[[:alpha:]]{2,}/<email>/g
            s/(^|[^[:alnum:]_])((com|cn|org|net|io|tv|me|dev|co|de|jp|ai)\.)([[:alpha:]_][[:alnum:]_]*\.)+[[:alpha:]_][[:alnum:]_]*/\1<pkg>/g
            s/(^|[[:space:]])(version=[[:alnum:]_-]*)([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)/\1\2PMVER_\3/g
            :ipv4
            s/(^|[^[:alnum:]_.])([0-9]{1,3}\.){3}[0-9]{1,3}([^[:alnum:]_.]|$)/\1<ip>\3/g
            t ipv4
            s/(version=[[:alnum:]_-]*)PMVER_([0-9])/\1\2/g
            s/(^|[^[:alnum:]_:])([[:xdigit:]]{1,4}:){7}[[:xdigit:]]{1,4}([^[:alnum:]_:]|$)/\1<ip>\3/g
            s/(^|[^[:alnum:]_:])([[:xdigit:]]{1,4}:)*[[:xdigit:]]{0,4}::([[:xdigit:]]{1,4}:)*[[:xdigit:]]{1,4}([^[:alnum:]_:]|$)/\1<ip>\4/g
            s/([[:xdigit:]]{2}:){5}[[:xdigit:]]{2}/<mac>/g
            s/([Ss]erial([Nn]o)?|IMEI|imei|android_id)[=: ][[:space:]]*[^[:space:],;]+/\1=<id>/g'
}

pm_export_log_txt() (
    umask 077
    _ts=$(date +%Y%m%d-%H%M%S)
    _out=""
    for _dir in /sdcard/Download /storage/emulated/0/Download "$PM_DIR/exports"; do
        [ "$_dir" != "$PM_DIR/exports" ] || mkdir -p "$_dir"
        [ -d "$_dir" ] || continue
        _out=$(mktemp "$_dir/PianoMax-log-$_ts-XXXXXX" 2>/dev/null) && break
    done
    [ -n "$_out" ] || { echo err:export_failed; return 1; }
    _ver=$(grep -m1 '^version=' "$PM_DIR/module.prop" 2>/dev/null | cut -d= -f2)
    _vcode=$(grep -m1 '^versionCode=' "$PM_DIR/module.prop" 2>/dev/null | cut -d= -f2)
    _env=$(pm_detect_root 2>/dev/null || echo "unknown|unknown")
    _mver=$(_exp_mgr_ver)
    _tp=$(pidof mi_thermald 2>/dev/null | awk '{print $1}')
    _dstat=$(stat -c '%y %s bytes' /data/vendor/thermal/decrypt.txt 2>/dev/null || echo missing)
    _selen=$(command -v getenforce >/dev/null 2>&1 && getenforce 2>/dev/null || echo unknown)
    {
        echo "# PianoMax Diagnostic Bundle (Filtered logs: review before sharing)"
        echo "==== 1. Export & Device Fingerprint ===="
        echo "exported_at=$(date '+%Y-%m-%d %H:%M:%S %z')"
        echo "version=${_ver:-unknown}"
        echo "versionCode=${_vcode:-unknown}"
        echo "device=$(getprop ro.product.device 2>/dev/null)"
        echo "model=$(getprop ro.product.model 2>/dev/null)"
        echo "product_name=$(getprop ro.product.name 2>/dev/null)"
        echo "rom=$(getprop ro.build.version.incremental 2>/dev/null)"
        echo "android=$(getprop ro.build.version.release 2>/dev/null)"
        echo "sdk=$(getprop ro.build.version.sdk 2>/dev/null)"
        echo "fingerprint=$(getprop ro.build.fingerprint 2>/dev/null)"
        echo "platform=$(getprop ro.board.platform 2>/dev/null)"
        echo "kernel=$(uname -a 2>/dev/null)"
        echo "selinux=$_selen"
        echo "root_manager=$_env ($_mver)"
        echo "uptime=$(cat /proc/uptime 2>/dev/null)"
        _exp_kv soc_id /sys/devices/soc0/soc_id
        _exp_kv soc_revision /sys/devices/soc0/revision
        _exp_kv soc_machine /sys/devices/soc0/machine
        awk '/^(MemTotal|MemAvailable|SwapTotal):/{print $1" "$2" "$3}' /proc/meminfo 2>/dev/null
        echo "--- battery ---"
        for _bf in status capacity temp current_now voltage_now charge_type; do
            _exp_kv "batt_$_bf" "/sys/class/power_supply/battery/$_bf"
        done
        echo ""
        echo "==== 2. Module State, Thermal Files & Snapshots ===="
        for _sf in .profile .target .min_target .trip .gpu .gpu_minp .bus .zones .nolimit .nolimit_optout .cooler_lock .cooler_optout .cpuidle .joyose .upmigrate .spoof .gov .thermal_mode .bgsync_state .last_rom .ota_detected .state .stage .level .tripped .restore_pending .failures; do
            if [ "$_sf" = ".state" ] && [ -e "$PM_STATE" ]; then
                echo "$_sf=$(cat "$PM_STATE" 2>/dev/null | tr '\n' ' ' | sed 's/ $//')"
            elif [ -e "$PM_DIR/$_sf" ]; then
                echo "$_sf=$(cat "$PM_DIR/$_sf" 2>/dev/null | tr '\n' ' ' | sed 's/ $//')"
            else
                echo "$_sf=<absent>"
            fi
        done
        echo "pm_off=$([ -f "$PM_OFF" ] && echo 1 || echo 0)"
        echo "vendor_thermal_data_path=$(getprop vendor.sys.thermal.data.path 2>/dev/null)"
        echo "mi_thermald_svc=$(getprop init.svc.mi_thermald 2>/dev/null)"
        echo "mi_thermald_pid=${_tp:-none}"
        echo "decrypt_txt=$_dstat"
        echo "--- /data/vendor/thermal ---"
        if [ -d /data/vendor/thermal ]; then
            (ls -laZ /data/vendor/thermal 2>/dev/null || ls -la /data/vendor/thermal 2>/dev/null) | sed 's/^/  /'
        else
            echo "  <absent>"
        fi
        echo "--- /data/vendor/thermal/config ---"
        if [ -d /data/vendor/thermal/config ]; then
            (ls -laZ /data/vendor/thermal/config 2>/dev/null || ls -la /data/vendor/thermal/config 2>/dev/null) | head -n 50 | sed 's/^/  /'
            if command -v lsattr >/dev/null 2>&1; then
                echo "--- lsattr /data/vendor/thermal/config ---"
                lsattr /data/vendor/thermal/config/thermal-*.conf 2>/dev/null | sed 's/^/  /'
            fi
        else
            echo "  <absent>"
        fi
        if [ -r /data/vendor/thermal/decrypt.txt ]; then
            _dl=$(wc -l 2>/dev/null < /data/vendor/thermal/decrypt.txt | tr -d ' ')
            echo "--- decrypt.txt summary (lines=${_dl:-0}) ---"
            grep -En '^\[|target|algo_type' /data/vendor/thermal/decrypt.txt 2>/dev/null | head -n 40 | sed 's/^/  /'
        fi
        if [ -d "$PM_PERSIST/thermal" ]; then
            echo "thermal_backup_dir=$PM_PERSIST/thermal"
            ls -la "$PM_PERSIST/thermal" 2>/dev/null | sed 's/^/  /'
            if [ -s "$PM_PERSIST/thermal/checksum" ]; then
                (cd "$PM_PERSIST/thermal" && sha256sum -c checksum 2>&1) | head -n 40 | sed 's/^/  /'
            fi
        else
            echo "thermal_backup_dir=<absent>"
        fi
        if [ -d "$PM_SAVED" ]; then
            _sn=$(find "$PM_SAVED" -type f 2>/dev/null | wc -l | tr -d ' ')
            echo "--- saved_snapshots (count=${_sn:-0}, first 60) ---"
            find "$PM_SAVED" -type f 2>/dev/null | head -n 60 | sed "s|^$PM_SAVED||;s/^/  /"
        else
            echo "saved_snapshots=<absent>"
        fi
        echo ""
        echo "==== 3. Live Status Snapshot ===="
        sh "$PM_DIR/status.sh" full 2>&1 || echo "status.sh rc=$?"
        echo ""
        echo "==== 4. 10-Section Diagnostic Sweep ===="
        sh "$PM_DIR/piano_diag.sh" 2>&1 || echo "piano_diag.sh rc=$?"
        echo ""
        echo "==== 5. Thermal Zones, Cooling Devices & thermal_message ===="
        echo "--- thermal_zones ---"
        for _zd in /sys/class/thermal/thermal_zone*; do
            [ -d "$_zd" ] || continue
            _zid=${_zd##*zone}
            _exp_read "$_zd/type"; _zt=$_ev
            _exp_read "$_zd/temp"; _ztmp=$_ev
            _exp_read "$_zd/mode"; _zm=$_ev
            _exp_read "$_zd/policy"; _zpol=$_ev
            echo "  zone$_zid | type=$_zt | temp=$_ztmp | mode=$_zm | policy=$_zpol"
        done
        echo "--- cooling_devices ---"
        for _cd in /sys/class/thermal/cooling_device*; do
            [ -d "$_cd" ] || continue
            _cid=${_cd##*device}
            _exp_read "$_cd/type"; _ct=$_ev
            _exp_read "$_cd/cur_state"; _cc=$_ev
            _exp_read "$_cd/max_state"; _cm=$_ev
            echo "  cdev$_cid | type=$_ct | state=$_cc/$_cm"
        done
        _exp_dump_dir "thermal_message" "$TM" 1
        echo ""
        echo "==== 6. CPU, GPU, Bus (bus_dcvs/devfreq) & Display Telemetry ===="
        echo "--- cpufreq policies ---"
        for _cp in "$CFG"/policy*; do
            [ -d "$_cp" ] || continue
            _cpn=${_cp##*/}
            echo "  [$_cpn]"
            for _cf in affected_cpus scaling_governor scaling_available_governors cpuinfo_min_freq cpuinfo_max_freq scaling_min_freq scaling_max_freq scaling_cur_freq scaling_available_frequencies; do
                _exp_kv "    $_cf" "$_cp/$_cf"
            done
            if [ -d "$_cp/walt" ]; then
                for _wf in up_rate_limit_us down_rate_limit_us hispeed_load pl; do
                    _exp_kv "    walt.$_wf" "$_cp/walt/$_wf"
                done
            fi
        done
        echo "--- core_ctl & cpuidle (cpu0/cpu6) ---"
        for _ci in 0 6; do
            for _ccf in enable min_cpus max_cpus active_cpus; do
                _exp_kv "  cpu$_ci.core_ctl.$_ccf" "/sys/devices/system/cpu/cpu$_ci/core_ctl/$_ccf"
            done
            for _ist in /sys/devices/system/cpu/cpu$_ci/cpuidle/state*; do
                [ -d "$_ist" ] || continue
                _isn=${_ist##*/}
                _exp_read "$_ist/name"; _ist_name=$_ev
                _exp_read "$_ist/disable"
                echo "  cpu$_ci.cpuidle.$_isn name=$_ist_name disable=$_ev"
            done
        done
        _exp_kv msm_perf_cpu_max_freq /sys/kernel/msm_performance/parameters/cpu_max_freq
        _exp_dump_dir "msm_performance" /sys/module/msm_performance/parameters 1
        echo "--- gpu (kgsl-3d0) ---"
        if [ -d "$GPU" ]; then
            for _gf in clock_mhz gpuclk max_gpuclk max_pwrlevel min_pwrlevel thermal_pwrlevel default_pwrlevel num_pwrlevels gpu_busy_percentage gpu_available_frequencies idle_timer ifpc throttling bus_split wake_nice wake_timeout; do
                _exp_kv "  $_gf" "$GPU/$_gf"
            done
            for _gdf in cur_freq min_freq max_freq governor; do
                _exp_kv "  devfreq.$_gdf" "$GPU/devfreq/$_gdf"
            done
        else
            echo "  <absent>"
        fi
        echo "--- bus_dcvs ---"
        if [ -d "$BUS" ]; then
            for _bd in "$BUS"/*; do
                [ -d "$_bd" ] || continue
                _bdn=${_bd##*/}
                echo "  [$_bdn]"
                for _bdf in cur_freq hw_min_freq hw_max_freq boost_freq available_frequencies; do
                    _exp_kv "    $_bdf" "$_bd/$_bdf"
                done
                for _sub in "$_bd"/*; do
                    [ -d "$_sub" ] || continue
                    _subn=${_sub##*/}
                    _smin=""; _smax=""
                    if [ -e "$_sub/min_freq" ]; then
                        _sm=$(stat -c %a "$_sub/min_freq" 2>/dev/null || echo "?")
                        _exp_read "$_sub/min_freq"
                        _smin="min[$_sm]=$_ev"
                    fi
                    if [ -e "$_sub/max_freq" ]; then
                        _sx=$(stat -c %a "$_sub/max_freq" 2>/dev/null || echo "?")
                        _exp_read "$_sub/max_freq"
                        _smax="max[$_sx]=$_ev"
                    fi
                    if [ -n "$_smin" ] || [ -n "$_smax" ]; then
                        echo "    voter $_subn: $_smin $_smax"
                    fi
                done
            done
        else
            echo "  <absent>"
        fi
        echo "--- display & refresh ---"
        if command -v settings >/dev/null 2>&1; then
            echo "  user_refresh_rate=$(settings get secure user_refresh_rate 2>/dev/null)"
            echo "  miui_refresh_rate=$(settings get secure miui_refresh_rate 2>/dev/null)"
            echo "  peak_refresh_rate=$(settings get system peak_refresh_rate 2>/dev/null)"
            echo "  min_refresh_rate=$(settings get system min_refresh_rate 2>/dev/null)"
            echo "  speed_mode_enable=$(settings get secure speed_mode_enable 2>/dev/null)"
        fi
        _exp_kv measured_fps /sys/class/drm/card0-sde-crtc-0/measured_fps
        echo ""
        echo "==== 7. Scheduler, WALT, LPM, Vendor Modules, Memory & Storage ===="
        echo "--- walt & sched ---"
        for _wp in sched_upmigrate sched_downmigrate sched_group_upmigrate sched_group_downmigrate sched_boost sched_ed_boost sched_pipeline_busy_boost_pct sched_high_perf_cluster_freq_cap sched_max_freq_partial_halt sched_busy_hyst_ns sched_force_lb_enable input_boost/input_boost_freq input_boost/input_boost_ms; do
            _exp_kv "  walt.$_wp" "/proc/sys/walt/$_wp"
        done
        for _cg in top-app foreground background; do
            for _cf in cpu.uclamp.min cpu.uclamp.max cpu.uclamp.latency_sensitive; do
                _exp_kv "  cpuctl.$_cg.$_cf" "/dev/cpuctl/$_cg/$_cf"
            done
        done
        for _cs in top-app foreground background system-background; do
            _exp_kv "  cpuset.$_cs.cpus" "/dev/cpuset/$_cs/cpus"
        done
        _exp_kv debug.sched.base_slice_ns /sys/kernel/debug/sched/base_slice_ns
        _exp_kv debug.sched.migration_cost_ns /sys/kernel/debug/sched/migration_cost_ns
        _exp_dump_dir "qcom_lpm" /sys/module/qcom_lpm/parameters 0
        _exp_dump_dir "lpm_levels" /sys/module/lpm_levels/parameters 0
        echo "--- vendor sched/thermal params ---"
        _exp_dump_dir "metis" /sys/module/metis/parameters 1
        _exp_dump_dir "migt" /sys/module/migt/parameters 1
        _exp_dump_dir "perfmgr" /sys/module/perfmgr/parameters 1
        _exp_dump_dir "proc_glk" /proc/sys/glk 1
        _exp_dump_dir "proc_migt" /proc/sys/migt 1
        if [ -r /proc/modules ]; then
            echo "--- loaded relevant modules ---"
            grep -E '^(migt|metis|perfmgr|thermal|bwmon|memlat|msm_kgsl|.*cdev|mi_|walt|.*dcvs|bcl|ufs)' /proc/modules 2>/dev/null | awk '{print "  "$1" ("$2"B)"}' | head -n 60
        fi
        echo "--- memory / zram / io / ufs ---"
        for _vm in min_free_kbytes extfrag_threshold compaction_proactiveness swappiness page-cluster; do
            _exp_kv "  vm.$_vm" "/proc/sys/vm/$_vm"
        done
        _exp_kv lru_gen.enabled /sys/kernel/mm/lru_gen/enabled
        _exp_kv lru_gen.min_ttl_ms /sys/kernel/mm/lru_gen/min_ttl_ms
        if [ -r /proc/swaps ]; then
            echo "  swaps:"
            sed 's/^/    /' /proc/swaps 2>/dev/null
        fi
        for _zf in comp_algorithm disksize mm_stat backing_dev writeback_limit_enable writeback_limit; do
            _exp_kv "  zram0.$_zf" "/sys/block/zram0/$_zf"
        done
        for _iof in read_ahead_kb max_sectors_kb nr_requests nomerges iostats scheduler; do
            _exp_kv "  sda.queue.$_iof" "/sys/block/sda/queue/$_iof"
        done
        for _uf in life_time_estimation_a life_time_estimation_b eol_info; do
            _exp_kv "  ufshc.$_uf" "/sys/devices/platform/soc/1d84000.ufshc/health_descriptor/$_uf"
        done
        if [ -r /sys/devices/virtual/mi_memory/mi_memory_device/ufshcd0/dump_health_desc ]; then
            echo "  mi_memory.dump_health_desc:"
            head -n 20 /sys/devices/virtual/mi_memory/mi_memory_device/ufshcd0/dump_health_desc 2>/dev/null | sed 's/^/    /'
        fi
        echo ""
        echo "==== 8. Thermal/Perf Services, System Optimizers & Active Modules ===="
        echo "--- services ---"
        for _svc in mi_thermald thermal-engine vendor.thermal-hal-2-0 perf2-hal-1-0 miperf2-hal poweropt-service perfd qti-perfd miuibooster vendor.qti.MemHal-service; do
            _ss=$(getprop "init.svc.$_svc" 2>/dev/null)
            _sp=$(pidof "$_svc" 2>/dev/null | awk '{print $1}')
            [ -n "$_ss" ] || [ -n "$_sp" ] || continue
            echo "  $_svc | svc=${_ss:-unknown} | pid=${_sp:-none}"
        done
        echo "--- system optimizer packages ---"
        if command -v pm >/dev/null 2>&1; then
            for _pkg in com.xiaomi.joyose com.miui.powerkeeper; do
                _label=${_pkg##*.}
                if pm list packages -d 2>/dev/null | grep -Fqx "package:$_pkg"; then
                    echo "  $_label=disabled"
                elif pm list packages 2>/dev/null | grep -Fqx "package:$_pkg"; then
                    echo "  $_label=enabled"
                else
                    echo "  $_label=absent"
                fi
            done
        else
            echo "  pm unavailable"
        fi
        echo "--- installed modules ---"
        if [ -d /data/adb/modules ]; then
            for _md in /data/adb/modules/*; do
                [ -d "$_md" ] || continue
                _mid=${_md##*/}
                _mvr=$(grep -m1 '^version=' "$_md/module.prop" 2>/dev/null | cut -d= -f2)
                _mvc=$(grep -m1 '^versionCode=' "$_md/module.prop" 2>/dev/null | cut -d= -f2)
                _mst=enabled
                [ -f "$_md/disable" ] && _mst=disabled
                [ -f "$_md/remove" ] && _mst=remove
                echo "  $_mid | version=${_mvr:-?} | versionCode=${_mvc:-?} | state=$_mst"
            done
        else
            echo "  <absent>"
        fi
        echo ""
        echo "==== 9. Filtered Kernel & System Log Snippets (Capped) ===="
        echo "--- dmesg (filtered, tail 80) ---"
        if command -v dmesg >/dev/null 2>&1; then
            (if command -v timeout >/dev/null 2>&1; then timeout 3 dmesg; else dmesg; fi) 2>/dev/null |
                grep -Ei 'thermal|kgsl|cpufreq|bus_dcvs|ddrqos|llcc|migt|metis|perfmgr|avc:.*denied.*(thermal|pianomax|kgsl|cpufreq|bus_dcvs|zram)|oom|out of memory' |
                tail -n 80 | sed 's/^/  /'
        else
            echo "  dmesg unavailable"
        fi
        echo "--- logcat (latest 2500, filtered, tail 80, package names redacted) ---"
        if command -v logcat >/dev/null 2>&1; then
            (if command -v timeout >/dev/null 2>&1; then timeout 3 logcat -t 2500 -v threadtime; else logcat -t 2500 -v threadtime; fi) 2>/dev/null |
                grep -Ei 'mi_thermald|thermal-engine|ThermalHAL|ThermalService|ANDR-PERF|perf2-hal|miperf2|perfmgr|pianomax|joyose' |
                tail -n 80 | sed 's/^/  /'
        else
            echo "  logcat unavailable"
        fi
        echo ""
        echo "==== 10. Full Module Audit Log & Error Summary ===="
        if [ -f "$PM_LOG" ]; then
            _tot=$(wc -l 2>/dev/null < "$PM_LOG" | tr -d ' ')
            _ce=$(awk '$3 == "E"' "$PM_LOG" 2>/dev/null | wc -l | tr -d ' ')
            _cw=$(awk '$3 == "W"' "$PM_LOG" 2>/dev/null | wc -l | tr -d ' ')
            _cn=$(awk '$3 == "N"' "$PM_LOG" 2>/dev/null | wc -l | tr -d ' ')
            _ci=$(awk '$3 == "I"' "$PM_LOG" 2>/dev/null | wc -l | tr -d ' ')
            _cd=$(awk '$3 == "D"' "$PM_LOG" 2>/dev/null | wc -l | tr -d ' ')
            echo "log_lines=$_tot E=$_ce W=$_cw N=$_cn I=$_ci D=$_cd"
            echo "--- top-15 E/W summary ---"
            awk '$3 == "E" || $3 == "W" { print $3, $4, $5 }' "$PM_LOG" 2>/dev/null | sort | uniq -c | sort -rn | head -n 15 | sed 's/^/  /'
            echo "---- log start ----"
            cat "$PM_LOG" 2>/dev/null
            echo "---- log end ----"
        else
            echo "log_lines=0 (pianomax.log absent)"
        fi
        echo "---- end ----"
    } 2>/dev/null | pm_redact_log > "$_out"
    if [ "$?" -ne 0 ] || ! grep -qx -e '---- end ----' "$_out" || ! mv "$_out" "$_out.txt"; then
        rm -f "$_out" 2>/dev/null || true
        echo "err:export_failed"
        return 1
    fi
    _out="$_out.txt"
    case "$_out" in
        /sdcard/*|/storage/*)
            am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file://$_out" >/dev/null 2>&1 || true ;;
    esac
    # Never prune the user's Downloads directory.
    if [ "$_dir" = "$PM_DIR/exports" ]; then
        ls -1t "$_dir"/PianoMax-log-*.txt 2>/dev/null | tail -n +11 |
            while IFS= read -r _old; do rm -f "$_old"; done
    fi
    PM_COMP=diag pm_logn "export_log: path=$_out"
    echo "ok:$_out"
)

pm_export_summary_txt() (
    umask 077
    _dir="$PM_DIR/exports"
    mkdir -p "$_dir" || { echo "err:export_failed"; return 1; }
    _out=""
    for _d in /sdcard/Download /storage/emulated/0/Download "$_dir"; do
        [ -d "$_d" ] || continue
        _out=$(mktemp "$_d/PianoMax-summary-XXXXXX" 2>/dev/null) && break
    done
    [ -n "$_out" ] || { echo "err:export_failed"; return 1; }
    _start=$(pm_cat "$PM_STATE")
    _data=$(sh "$PM_DIR/status.sh" snapshot 2>/dev/null) || { rm -f "$_out"; echo "err:export_failed"; return 1; }
    _end=$(pm_cat "$PM_STATE")
    {
        echo "# PianoMax diagnostic summary"
        printf '%s\n' "$_data" | awk -F= '
          NF != 2 {next}
          $1=="version" && $2~/^v[0-9.]+(-[A-Za-z0-9.-]+)?$/ {print}
          $1=="profile" && $2~/^(省电|均衡|性能|极限|狂暴)$/ {print}
          $1=="state" && $2~/^(on|off|disabled)$/ {print}
          $1=="thermald" && $2~/^(running|stopped|restarting)$/ {print}
          $1=="skin_source" && $2~/^(zone[0-9]+|board|none)$/ {print}
          $1=="t_ddr" && $2=="-" {print}
          $1~/^(t_ddr|trip_ddr|ddr_valid|scenes_count|max0|max6|min0|min6|gpu|gpu_lvl|gpu_floor_live|t_cpu|t_gpu|t_skin|t_board|t_batt|t_hot|trip_s|trip_c|nolimit|sensors_valid|restore_pending|failures|ddr|llcc|ddr_floor|llcc_floor|zone_off|zone_total|spoof_n)$/ && $2~/^-?[0-9]+$/ {print}
          $1=="p_target" && $2~/^[0-9]+ [0-9]+$/ {print}
        '
        if [ "$_start" = "$_end" ]; then echo state_changed=0; else echo state_changed=1; fi
        if [ -f "$PM_LOG" ]; then
            awk '$3~/^[EW]$/ && $5~/^(apply_abort|apply_fail|trip|restore_failed|cpu_bounds|verify|lock_busy|wr_fail|wr_miss)$/ {c[$5]++}
                 END {for (k in c) print "events." k "=" c[k]}' "$PM_LOG"
        fi
        echo "---- end ----"
    } > "$_out" && grep -q '^state=' "$_out" && grep -q '^---- end ----' "$_out" &&
      mv "$_out" "$_out.txt" || { rm -f "$_out"; echo "err:export_failed"; return 1; }
    echo "ok:$_out.txt"
)

case "${0##*/}" in
    export.sh)
        case "$1" in
            run)     pm_export_run ;;
            log)     pm_export_log_txt ;;
            summary) pm_export_summary_txt ;;
            *)       echo "usage: export.sh {run|log|summary}" ;;
        esac
        ;;
esac
