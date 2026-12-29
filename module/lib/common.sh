#!/system/bin/sh
# PianoMax - shared helpers
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.
umask 022

# Derive PM_DIR by walking up until module.prop is found; honour pre-set PM_DIR.
if [ -n "${PM_DIR:-}" ] && [ -f "$PM_DIR/module.prop" ]; then :; else
PM_DIR=$(dirname "$0")
i=0
while [ $i -lt 4 ] && [ ! -f "$PM_DIR/module.prop" ]; do
    PM_DIR=$(dirname "$PM_DIR")
    i=$((i + 1))
done
PM_DIR=$(cd "$PM_DIR" 2>/dev/null && pwd) || PM_DIR=$(dirname "$0")
fi
PM_LOG=$PM_DIR/pianomax.log
if [ "$PM_DIR" = "/data/adb/modules/pianomax" ] && mkdir -p -m 700 /dev/.pianomax-runtime 2>/dev/null; then
    chmod 700 /dev/.pianomax-runtime 2>/dev/null || true
    PM_RUN_DIR=/dev/.pianomax-runtime
else
    PM_RUN_DIR=$PM_DIR
fi
PM_STATE=$PM_RUN_DIR/.state
PM_HEARTBEAT=$PM_RUN_DIR/.heartbeat
PM_TARGET=$PM_DIR/.target
PM_MIN_TARGET=$PM_DIR/.min_target
PM_STAGE=$PM_DIR/.stage
PM_TRIP=$PM_DIR/.trip
PM_GPU=$PM_DIR/.gpu
PM_GPU_MINP=$PM_DIR/.gpu_minp
PM_BUS=$PM_DIR/.bus
PM_ZONES=$PM_DIR/.zones
PM_PROFILE=$PM_DIR/.profile
PM_NOLIMIT=$PM_DIR/.nolimit
PM_COOLER_LOCK=$PM_DIR/.cooler_lock
PM_JOYOSE=$PM_DIR/.joyose
PM_CPUIDLE=$PM_DIR/.cpuidle
PM_UPMIG=$PM_DIR/.upmigrate
PM_OFF=/data/adb/modules/.pianomax_off
PM_PERSIST=/data/adb/.pianomax

CFG=/sys/devices/system/cpu/cpufreq
TM=/sys/devices/virtual/thermal/thermal_message
GPU=/sys/class/kgsl/kgsl-3d0
BUS=/sys/devices/system/cpu/bus_dcvs

# ---- structured logging ----
# Line format: <ts> <L> <comp> <evt> <msg> [k=v ...]
# Levels: E=error W=warning N=notice I=info D=debug
PM_COMP=${PM_COMP:-core}
_PM_LOG_SEC=""
_PM_LOG_TS=""
pm_logv() {
    _lvl=$1; shift
    _msg="$*"
    _evt=${_msg%%[ :]*}
    case "$_evt" in *[!a-z0-9_]*) _evt=$(printf %s "$_evt" | tr -cd "a-z0-9A-Z_" | tr "A-Z" "a-z") ;; esac
    [ -n "$_evt" ] || _evt=evt
    case "$_msg" in
        "$_evt: "*) _msg=${_msg#"$_evt: "} ;;
        "$_evt:"*)  _msg=${_msg#"$_evt:"} ;;
        "$_evt "*)  _msg=${_msg#"$_evt "} ;;
    esac
    read -r _lu _ < /proc/uptime 2>/dev/null || _lu=""
    _ls=${_lu%%.*}
    if [ -z "$_ls" ] || [ "$_ls" != "$_PM_LOG_SEC" ] || [ -z "$_PM_LOG_TS" ]; then
        _PM_LOG_TS=$(date +%m-%d\ %H:%M:%S)
        _PM_LOG_SEC=$_ls
    fi
    echo "$_PM_LOG_TS $_lvl $PM_COMP $_evt $_msg" 2>/dev/null >> "$PM_LOG"
}
pm_log()  { PM_COMP=${PM_COMP:-core}; pm_logv I "$@"; }
pm_logw() { PM_COMP=${PM_COMP:-core}; pm_logv W "$@"; }
pm_loge() { PM_COMP=${PM_COMP:-core}; pm_logv E "$@"; }
pm_logn() { PM_COMP=${PM_COMP:-core}; pm_logv N "$@"; }
pm_logd() { PM_COMP=${PM_COMP:-core}; pm_logv D "$@"; }

PM_LOG_MAX=262144
PM_LOG_KEEP=1800
pm_log_trim() {
    [ -f "$PM_LOG" ] || return 0
    sz=$(wc -c 2>/dev/null < "$PM_LOG")
    [ "${sz:-0}" -gt "$PM_LOG_MAX" ] || return 0
    tail -n "$PM_LOG_KEEP" "$PM_LOG" 2>/dev/null > "$PM_LOG.tmp" && mv "$PM_LOG.tmp" "$PM_LOG"
}

pm_cat() {
    if [ -n "${KSH_VERSION:-}" ]; then
        [ -r "$1" ] || return 1
        _pc=$(<"$1") 2>/dev/null || return 1
        [ -n "$_pc" ] && printf '%s\n' "$_pc"
        return 0
    fi
    cat "$1" 2>/dev/null
}

# Per-boot cache of optional sysfs/procfs nodes that cannot be written (survives restore, cleared on reboot).
PM_SKIP_FILE=/dev/.pianomax-skip
PM_SKIP_CACHE=""
PM_SKIP_LOADED=0
pm_skip_cache_load() {
    [ "$PM_SKIP_LOADED" = 1 ] && return 0
    PM_SKIP_LOADED=1
    PM_SKIP_CACHE=" "
    [ -s "$PM_SKIP_FILE" ] || return 0
    while IFS= read -r _sc_ln; do
        [ -n "$_sc_ln" ] && PM_SKIP_CACHE="$PM_SKIP_CACHE$_sc_ln "
    done < "$PM_SKIP_FILE"
}
pm_skip_cache_has() {
    [ "$PM_SKIP_LOADED" = 1 ] || pm_skip_cache_load
    case "$PM_SKIP_CACHE" in *" $1 "*) return 0 ;; esac
    return 1
}
pm_skip_cache_add() {
    [ "$PM_SKIP_LOADED" = 1 ] || pm_skip_cache_load
    case "$PM_SKIP_CACHE" in *" $1 "*) return 0 ;; esac
    PM_SKIP_CACHE="$PM_SKIP_CACHE$1 "
    printf '%s\n' "$1" >> "$PM_SKIP_FILE" 2>/dev/null || true
}

# Retry only an actual failed CPU/GPU policy write. Never unlock thermal nodes.
pm_policy_node() {
    case "$1" in
        "$CFG"/policy[06]/scaling_governor|"$CFG"/policy[06]/scaling_min_freq|"$CFG"/policy[06]/scaling_max_freq|\
        "$GPU"/min_pwrlevel|"$GPU"/max_pwrlevel) return 0 ;;
    esac
    return 1
}

# A journal under /dev also covers interruption between chmod and rollback.
pm_relock_policy() {
    pm_policy_node "$1" || return 1
    _re_file="$PM_SAVED/relock$1"
    [ -f "$_re_file" ] || return 0
    _re_m=$(pm_cat "$_re_file")
    case "$_re_m" in
        [0145][0-7][0-7]|[0][0145][0-7][0-7]) ;;
        *) return 1 ;;
    esac
    if chmod "$_re_m" "$1" 2>/dev/null && [ "$(stat -c %a "$1" 2>/dev/null)" = "$_re_m" ] && rm -f "$_re_file"; then
        return 0
    fi
    pm_loge "policy_relock: failed $1"
    touch "$PM_DIR/.restore_pending"
    return 1
}

_PM_POLICY_BATCH_ACTIVE=${_PM_POLICY_BATCH_ACTIVE:-0}
_PM_POLICY_BATCH_NODES=${_PM_POLICY_BATCH_NODES:-}
pm_policy_batch_begin() {
    [ "$_PM_POLICY_BATCH_ACTIVE" = 1 ] && return 1
    _PM_POLICY_BATCH_ACTIVE=1
    _PM_POLICY_BATCH_NODES=""
    export _PM_POLICY_BATCH_ACTIVE _PM_POLICY_BATCH_NODES
    set -- "$CFG/policy0/scaling_governor" "$CFG/policy0/scaling_max_freq" "$CFG/policy0/scaling_min_freq" \
           "$CFG/policy6/scaling_governor" "$CFG/policy6/scaling_max_freq" "$CFG/policy6/scaling_min_freq" \
           "$GPU/max_pwrlevel" "$GPU/min_pwrlevel"
    _pb_exist=""
    for _pn in "$@"; do
        [ -e "$_pn" ] && _pb_exist="$_pb_exist $_pn"
    done
    [ -n "${_pb_exist# }" ] || return 0
    _pb_stat=$(stat -c '%a %n' $_pb_exist 2>/dev/null)
    _pb_to_unlock=""
    _pb_mk=""
    while read -r _pm_mode _pm_path; do
        [ -n "$_pm_path" ] || continue
        case "$_pm_mode" in
            [0145][0-7][0-7]|0[0145][0-7][0-7]) ;;
            *) continue ;;
        esac
        _pb_to_unlock="$_pb_to_unlock $_pm_path"
        _pb_jdir="$PM_SAVED/relock${_pm_path%/*}"
        [ -d "$_pb_jdir" ] || _pb_mk="$_pb_mk $_pb_jdir"
    done <<PM_POL_STAT
$_pb_stat
PM_POL_STAT
    [ -n "${_pb_to_unlock# }" ] || return 0
    if [ -n "${_pb_mk# }" ]; then
        mkdir -p $_pb_mk 2>/dev/null || return 0
    fi
    _pb_ready=""
    while read -r _pm_mode _pm_path; do
        [ -n "$_pm_path" ] || continue
        case "$_pm_mode" in
            [0145][0-7][0-7]|0[0145][0-7][0-7]) ;;
            *) continue ;;
        esac
        if printf '%s\n' "$_pm_mode" > "$PM_SAVED/relock$_pm_path" 2>/dev/null; then
            _pb_ready="$_pb_ready $_pm_path"
        fi
    done <<PM_POL_SAVE
$_pb_stat
PM_POL_SAVE
    [ -n "${_pb_ready# }" ] || return 0
    if chmod 644 $_pb_ready 2>/dev/null; then
        _PM_POLICY_BATCH_NODES=" ${_pb_ready# } "
        export _PM_POLICY_BATCH_NODES
    else
        # Roll back partial unlock safely via existing per-node helper.
        for _pn in $_pb_ready; do
            pm_relock_policy "$_pn" || true
        done
    fi
    return 0
}
pm_policy_batch_end() {
    [ "${PM_POLICY_BATCH_INHERIT:-0}" = 1 ] && return 0
    [ "$_PM_POLICY_BATCH_ACTIVE" = 1 ] || return 0
    _PM_POLICY_BATCH_ACTIVE=0
    _pb_list=${_PM_POLICY_BATCH_NODES# }
    _pb_list=${_pb_list% }
    _PM_POLICY_BATCH_NODES=""
    export _PM_POLICY_BATCH_ACTIVE _PM_POLICY_BATCH_NODES
    [ -n "$_pb_list" ] || return 0
    _pb_rm=""
    _pb_rc=0
    for _pn in $_pb_list; do
        pm_relock_policy "$_pn" || _pb_rc=1
    done
    return "$_pb_rc"
}

# Keep this in sync with cpuVoteTarget. This driver prints a final
# space but rejects it on write. Preserve live votes and avoid stale boosts.
pm_cpu_vote() {
    case "$1" in
        /sys/module/migt/parameters/migt_freq|/sys/module/migt/parameters/migt_ceiling_freq|\
        /sys/kernel/msm_performance/parameters/cpu_min_freq|/sys/kernel/msm_performance/parameters/cpu_max_freq|\
        /sys/module/msm_performance/parameters/cpu_min_freq|/sys/module/msm_performance/parameters/cpu_max_freq) return 0 ;;
    esac
    return 1
}

pm_value_matches() {
    [ "$2" = "$3" ] && return 0
    pm_cpu_vote "$1" && [ "${2% }" = "$3" ]
}

pm_vote_target() {
    awk -v node="${1##*/}" '
        NF != 8 || FNR != 1 { bad=1; exit 1 }
        {
            for (i = 1; i <= 8; i++) {
                if ($i !~ /^[0-7]:(0|[1-9][0-9]*)$/ || substr($i,1,1) != i-1) exit 1
                v = substr($i,3)
                if (length(v) > 10 || v+0 > 4294967295 || (node == "cpu_min_freq" && v+0 > 10000000)) exit 1
                if (NR == 1) old[i] = v
                else {
                    if (node == "cpu_min_freq") {
                        if (v != 0 || old[i]+0 > (i <= 6 ? 1152000 : 1401600)) old[i] = v
                    } else if (node == "migt_freq" || node == "migt_ceiling_freq") {
                        if (v != 0) old[i] = v
                    } else if ((v != 2147483647 && v != 4294967295) ||
                               old[i] == 2147483647 || old[i] == 4294967295) old[i] = v
                }
            }
        }
        END {
            if (bad || NR != 2) exit 1
            for (i = 1; i <= 8; i++) printf "%s%d:%s", (i > 1 ? " " : ""), i-1, old[i]
        }
    ' "$2" "$1"
}

pm_write_node() {
    [ -e "$1" ] || return 1
    if [ "$_PM_POLICY_BATCH_ACTIVE" = 1 ]; then
        case "$_PM_POLICY_BATCH_NODES" in
            *" $1 "*)
                printf '%s\n' "$2" 2>/dev/null > "$1"
                return $? ;;
        esac
    fi
    if pm_policy_node "$1"; then
        [ ! -e "$PM_SAVED/relock$1" ] || pm_relock_policy "$1" || return 1
    fi
    printf '%s\n' "$2" 2>/dev/null > "$1" && return 0
    _pw_mode=$(stat -c %a "$1" 2>/dev/null)
    case "$_pw_mode" in
        [2367]??) return 1 ;;
        '') return 1 ;;
    esac
    if pm_policy_node "$1"; then
        _pw_j="$PM_SAVED/relock$1"
        mkdir -p "$(dirname "$_pw_j")" && pm_atomic "$_pw_j" "$_pw_mode" || return 1
        _pw_rc=1
        if chmod 644 "$1" 2>/dev/null && printf '%s\n' "$2" 2>/dev/null > "$1"; then _pw_rc=0; fi
        pm_relock_policy "$1" || return 1
        pm_logd "policy_retry: path=$1 rc=$_pw_rc restored_mode=$_pw_mode"
        return "$_pw_rc"
    fi
    case "$1" in
        /sys/*|/dev/cpuctl/*|/dev/cpuset/*)
            _pw_rc=1
            if chmod 644 "$1" 2>/dev/null && printf '%s\n' "$2" 2>/dev/null > "$1"; then _pw_rc=0; fi
            chmod "$_pw_mode" "$1" 2>/dev/null || true
            [ "$_pw_rc" = 0 ] && pm_logd "unlock_write_ok: path=$1 restored_mode=$_pw_mode" || pm_loge "unlock_write_fail: path=$1 mode=$_pw_mode"
            return "$_pw_rc" ;;
    esac
    return 1
}

PM_FAILS=0
PM_SKIPS=0
PM_SKIP_ROWS=""
pm_record_skip() {
    PM_SKIPS=$((PM_SKIPS + $3))
    if [ "$PM_SKIPS" -le 128 ]; then
        PM_SKIP_ROWS="$PM_SKIP_ROWS$3 $1 $2
"
    fi
}
pm_wr() {
    [ -e "$1" ] || { PM_FAILS=$((PM_FAILS + 1)); pm_loge "wr_miss: node absent $1"; return 1; }
    if pm_get _wr_cur "$1" && [ "$_wr_cur" = "$2" ]; then return 0; fi
    if pm_remember "$1" && pm_write_node "$1" "$2"; then return 0; fi
    PM_FAILS=$((PM_FAILS + 1)); pm_loge "wr_fail: kernel refused $1 value=$2"; return 1
}

pm_wr_opt() {
    [ -e "$1" ] || { pm_record_skip absent "$1" 1; return 0; }
    if pm_skip_cache_has "$1"; then pm_record_skip cached "$1" 1; return 0; fi
    if pm_get _wro_cur "$1"; then
        if pm_cpu_vote "$1"; then
            _wro_cur=${_wro_cur% }
            # The kernel can report INT_MAX after an unlimited UINT_MAX vote.
            case "$1" in
                */cpu_max_freq)
                    [ "$_wro_cur" != "0:2147483647 1:2147483647 2:2147483647 3:2147483647 4:2147483647 5:2147483647 6:2147483647 7:2147483647" ] ||
                        _wro_cur="0:4294967295 1:4294967295 2:4294967295 3:4294967295 4:4294967295 5:4294967295 6:4294967295 7:4294967295" ;;
            esac
        fi
        [ "$_wro_cur" != "$2" ] || return 0
    fi
    _pm_had=0
    [ -s "$PM_SAVED/${1#/}" ] && _pm_had=1
    if pm_remember "$1" && pm_write_node "$1" "$2"; then return 0; fi
    [ "$_pm_had" = 1 ] || rm -f "$PM_SAVED/${1#/}"
    pm_skip_cache_add "$1"
    pm_record_skip write "$1" 1
    pm_logd "wr_opt: skipped $1 value=$2"
    return 0
}

pm_pin_opt() {
    # Sysctl permissions can be kernel-owned. Snapshot the value only,
    # without trying to pin the mode or forcing a read-only node writable.
    case "$1" in /proc/sys/*) pm_wr_opt "$1" "$2"; return $? ;; esac
    [ -e "$1" ] || { pm_record_skip absent "$1" 1; return 0; }
    if pm_skip_cache_has "$1"; then pm_record_skip cached "$1" 1; return 0; fi
    _pm_had=0; [ -s "$PM_SAVED/${1#/}" ] && _pm_had=1
    _pm_mf="$PM_SAVED/modes/${1#/}"
    _pm_hadm=0; [ -s "$_pm_mf" ] && _pm_hadm=1
    if [ "$_pm_hadm" = 1 ] && pm_get _po_cur "$1" && pm_value_matches "$1" "$_po_cur" "$2" &&
       [ "$(stat -c %a "$1" 2>/dev/null)" = 444 ]; then
        return 0
    fi
    _pm_m=""
    pm_remember "$1" || { pm_record_skip snapshot "$1" 1; return 0; }
    if [ "$_pm_hadm" = 0 ]; then
        _pm_m=$(stat -c %a "$1" 2>/dev/null)
        if ! { pm_num "$_pm_m" && { [ -d "${_pm_mf%/*}" ] || mkdir -p "${_pm_mf%/*}"; } && printf '%s\n' "$_pm_m" > "$_pm_mf"; }; then
            [ "$_pm_had" = 1 ] || rm -f "$PM_SAVED/${1#/}"
            pm_record_skip mode "$1" 1
            pm_logw "pin_opt: no permission snapshot for $1"
            return 0
        fi
    fi
    chmod 644 "$1" 2>/dev/null || true
    if echo "$2" 2>/dev/null > "$1"; then
        chmod 444 "$1" 2>/dev/null || true
        return 0
    fi
    if [ "$_pm_hadm" = 0 ]; then
        pm_num "$_pm_m" && chmod "$_pm_m" "$1" 2>/dev/null || true
        rm -f "$_pm_mf"
    fi
    [ "$_pm_had" = 1 ] || rm -f "$PM_SAVED/${1#/}"
    pm_skip_cache_add "$1"
    pm_record_skip write "$1" 1
    pm_logd "pin_opt: skipped $1 value=$2"
    return 0
}

# Batch-pin optional sysfs module parameters from stdin lines: "<path>|<value>".
# One stat, one chmod 644, builtin writes, one chmod 444; failed nodes are rolled back and cached.
pm_pin_batch() {
    _pb_queue=""
    _pb_paths=""
    _pb_had_set=" "
    _pb_hadm_set=" "
    _pb_maybe_skip=""
    _pb_maybe_paths=""
    while IFS='|' read -r _pb_p _pb_v; do
        [ -n "$_pb_p" ] || continue
        case "$_pb_p" in /proc/sys/*) pm_wr_opt "$_pb_p" "$_pb_v"; continue ;; esac
        [ -e "$_pb_p" ] || { pm_record_skip absent "$_pb_p" 1; continue; }
        if pm_skip_cache_has "$_pb_p"; then pm_record_skip cached "$_pb_p" 1; continue; fi
        _pb_mf="$PM_SAVED/modes/${_pb_p#/}"
        if [ -s "$_pb_mf" ]; then
            _pb_hadm_set="$_pb_hadm_set$_pb_p "
            if pm_get _pb_cur "$_pb_p" && pm_value_matches "$_pb_p" "$_pb_cur" "$_pb_v"; then
                _pb_maybe_skip="${_pb_maybe_skip}${_pb_p}|${_pb_v}
"
                _pb_maybe_paths="$_pb_maybe_paths $_pb_p"
                continue
            fi
        fi
        [ -s "$PM_SAVED/${_pb_p#/}" ] && _pb_had_set="$_pb_had_set$_pb_p "
        _pb_queue="${_pb_queue}${_pb_p}|${_pb_v}
"
        _pb_paths="$_pb_paths $_pb_p"
    done
    # Fast check for nodes already matching target value: only re-queue if not mode 444.
    if [ -n "$_pb_maybe_paths" ]; then
        _pb_m_out=$(stat -c '%a %n' $_pb_maybe_paths 2>/dev/null)
        _pb_m_map=" "
        while read -r _mm_a _mm_p; do
            [ -n "$_mm_p" ] && _pb_m_map="$_pb_m_map$_mm_p=$_mm_a "
        done <<PM_PBM
$_pb_m_out
PM_PBM
        while IFS='|' read -r _pb_p _pb_v; do
            [ -n "$_pb_p" ] || continue
            _mm_a=${_pb_m_map#*" $_pb_p="}
            if [ "$_mm_a" != "$_pb_m_map" ]; then _mm_a=${_mm_a%% *}; else _mm_a=""; fi
            if [ "$_mm_a" != 444 ]; then
                [ -s "$PM_SAVED/${_pb_p#/}" ] && _pb_had_set="$_pb_had_set$_pb_p "
                _pb_queue="${_pb_queue}${_pb_p}|${_pb_v}
"
                _pb_paths="$_pb_paths $_pb_p"
            fi
        done <<PM_PBMS
$_pb_maybe_skip
PM_PBMS
    fi
    [ -n "${_pb_paths# }" ] || return 0
    _pb_stat=$(stat -c '%a %n' $_pb_paths 2>/dev/null)
    _pb_modes=" "
    _pb_mk=""
    while read -r _st_m _st_p; do
        [ -n "$_st_p" ] || continue
        _pb_modes="$_pb_modes$_st_p=$_st_m "
        case "$_pb_hadm_set" in
            *" $_st_p "*) ;;
            *)
                _d="$PM_SAVED/modes/${_st_p#/}"
                _d=${_d%/*}
                [ -d "$_d" ] || _pb_mk="$_pb_mk $_d"
                _d2="$PM_SAVED/${_st_p#/}"
                _d2=${_d2%/*}
                [ -d "$_d2" ] || _pb_mk="$_pb_mk $_d2" ;;
        esac
    done <<PM_PBS
$_pb_stat
PM_PBS
    if [ -n "${_pb_mk# }" ]; then
        mkdir -p $_pb_mk 2>/dev/null || true
    fi
    _pb_active=""
    _pb_active_paths=""
    while IFS='|' read -r _pb_p _pb_v; do
        [ -n "$_pb_p" ] || continue
        case "$_pb_hadm_set" in
            *" $_pb_p "*) ;;
            *)
                _orig_m=${_pb_modes#*" $_pb_p="}
                if [ "$_orig_m" != "$_pb_modes" ]; then _orig_m=${_orig_m%% *}; else _orig_m=""; fi
                if pm_num "$_orig_m"; then
                    _mf="$PM_SAVED/modes/${_pb_p#/}"
                    [ -d "${_mf%/*}" ] || mkdir -p "${_mf%/*}" 2>/dev/null
                    printf '%s\n' "$_orig_m" > "$_mf" 2>/dev/null || {
                        pm_record_skip mode "$_pb_p" 1
                        pm_logw "pin_opt: no permission snapshot for $_pb_p"
                        continue
                    }
                else
                    pm_record_skip mode "$_pb_p" 1
                    pm_logw "pin_opt: no permission snapshot for $_pb_p"
                    continue
                fi ;;
        esac
        _pb_active="${_pb_active}${_pb_p}|${_pb_v}
"
        _pb_active_paths="$_pb_active_paths $_pb_p"
    done <<PM_PBA
$_pb_queue
PM_PBA
    [ -n "${_pb_active_paths# }" ] || return 0
    chmod 644 $_pb_active_paths 2>/dev/null || true
    _pb_ok=""
    _pb_fail=""
    while IFS='|' read -r _pb_p _pb_v; do
        [ -n "$_pb_p" ] || continue
        if pm_remember "$_pb_p" && printf '%s\n' "$_pb_v" 2>/dev/null > "$_pb_p"; then
            _pb_ok="$_pb_ok $_pb_p"
        else
            _pb_fail="${_pb_fail}${_pb_p}|${_pb_v}
"
        fi
    done <<PM_PBW
$_pb_active
PM_PBW
    if [ -n "${_pb_ok# }" ]; then
        chmod 444 $_pb_ok 2>/dev/null || true
    fi
    if [ -n "$_pb_fail" ]; then
        while IFS='|' read -r _pb_p _pb_v; do
            [ -n "$_pb_p" ] || continue
            case "$_pb_hadm_set" in
                *" $_pb_p "*) ;;
                *)
                    _orig_m=${_pb_modes#*" $_pb_p="}
                    if [ "$_orig_m" != "$_pb_modes" ]; then _orig_m=${_orig_m%% *}; else _orig_m=""; fi
                    pm_num "$_orig_m" && chmod "$_orig_m" "$_pb_p" 2>/dev/null || true
                    rm -f "$PM_SAVED/modes/${_pb_p#/}" ;;
            esac
            case "$_pb_had_set" in
                *" $_pb_p "*) ;;
                *) rm -f "$PM_SAVED/${_pb_p#/}" ;;
            esac
            pm_skip_cache_add "$_pb_p"
            pm_record_skip write "$_pb_p" 1
            pm_logd "pin_opt: skipped $_pb_p value=$_pb_v"
        done <<PM_PBF
$_pb_fail
PM_PBF
    fi
    return 0
}

# Output: "<manager>|<module_root>"
pm_detect_root() {
    m=unknown
    root=/data/adb/modules
    if [ -n "${KSU:-}" ] || [ -x /data/adb/ksud ]; then
        m=ksu
    elif [ -n "${APATCH:-}" ] || [ -x /data/adb/apd ]; then
        m=apatch
    elif [ -n "${MAGISK_VER_CODE:-}" ]; then
        m=magisk
    elif [ -x /data/adb/magisk/busybox ] || command -v magisk >/dev/null 2>&1; then
        m=magisk
    elif [ -d /sbin/.magisk ] || [ -d /debug_ramdisk ]; then
        m=magisk
    elif [ "$(id -u 2>/dev/null)" = "0" ]; then
        m=rootonly
    fi
    [ -d "$root" ] || root=unknown
    echo "$m|$root"
}

pm_num() { case "$1" in ''|*[!0-9]*) return 1;; *) return 0;; esac; }

_pm_mtime() { stat -c %Y "$1" 2>/dev/null; }

# Zero-fork builtin single-line read (bulk read for /proc/sys where mksh read truncates to 1 byte).
pm_get() {
    case "$2" in
        /proc/sys/*)
            [ -r "$2" ] || { eval "$1="; return 1; }
            if [ -n "${KSH_VERSION:-}" ]; then
                _pg_v=$(<"$2") 2>/dev/null || { eval "$1="; return 1; }
            else
                _pg_v=$(cat "$2" 2>/dev/null) || { eval "$1="; return 1; }
            fi
            eval "$1=\$_pg_v"
            return 0 ;;
    esac
    IFS= read -r "$1" 2>/dev/null < "$2" || {
        read -r "$1" <<EOF

EOF
        return 1
    }
}

. "$PM_DIR/lib/safety.sh"

# Reconstruct missing working state files from the active preset before applying.
pm_state_rebuild() {
    if [ "$1" != balanced ] && [ -s "$PM_TARGET" ] && [ -s "$PM_TRIP" ] && [ -s "$PM_GPU" ] &&
       [ -s "$PM_BUS" ] && [ -s "$PM_ZONES" ] && [ -s "$PM_PROFILE" ] &&
       [ ! -f "$PM_DIR/.config_pending" ]; then
        pm_config_valid && return 0
    fi
    # Forced resets and interrupted transactions cannot inherit a module table.
    _rb_zone=$(pm_cat "$PM_ZONES")
    _rb=""
    IFS= read -r _rb 2>/dev/null < "$PM_PROFILE"
    if [ "$1" = balanced ] || [ -f "$PM_DIR/.config_pending" ]; then _rb=均衡; _rb_zone=kernel; fi
    case "$_rb" in
        省电) _rbk=powersave ;;
        均衡) _rbk=balanced ;;
        性能) _rbk=performance ;;
        极限) _rbk=extreme ;;
        狂暴) _rbk=overdrive ;;
        *) _rbk=balanced; _rb_zone=kernel ;;
    esac
    _rbl=""
    [ -s "$PM_DIR/presets.txt" ] && \
        _rbl=$(grep "^$_rbk	" "$PM_DIR/presets.txt" 2>/dev/null | head -n 1)
    [ -n "$_rbl" ] || return 1
    set -- $_rbl
    shift
    _rb_c0=$2; _rb_c6=$3
    if pm_step_down_var "$CFG/policy0" "$2" 100; then _rb_c0=$PM_STEP_VAL; fi
    if pm_step_down_var "$CFG/policy6" "$3" 100; then _rb_c6=$PM_STEP_VAL; fi
    set -- "$1" "$_rb_c0" "$_rb_c6" "$4" "$5" "$6" "$7" "$8" "$9"
    case "$_rbk:$_rb_zone" in
        balanced:module|performance:module|extreme:module|overdrive:module)
            pm_rom_supported || _rb_zone=kernel ;;
        *) _rb_zone=kernel ;;
    esac
    set -- "$1" "$2" "$3" "$4" "$5" "$6" "$7" "$8" "$_rb_zone"
    pm_save_profile "$@" || return 1
    if [ "$_rb_zone" = kernel ]; then
        rm -f "$PM_NOLIMIT" "$PM_COOLER_LOCK" "$PM_CPUIDLE" "$PM_JOYOSE" "$PM_MIN_TARGET" "$PM_GPU_MINP" || return 1
    elif [ "$_rbk" = overdrive ]; then
        if [ -f "$PM_DIR/.nolimit_optout" ] || [ "$(pm_cat "$PM_NOLIMIT")" = 0 ]; then
            pm_atomic "$PM_NOLIMIT" 0 || return 1
        else
            pm_atomic "$PM_NOLIMIT" 1 || return 1
        fi
        if [ "$(pm_cat "$PM_ZONES")" != kernel ] && [ ! -f "$PM_DIR/.cooler_optout" ]; then
            pm_atomic "$PM_COOLER_LOCK" 1 || return 1
            pm_atomic "$PM_CPUIDLE" 1 || return 1
            pm_atomic "$PM_MIN_TARGET" "$2 $3" || return 1
            pm_atomic "$PM_GPU_MINP" 0 || return 1
        else
            rm -f "$PM_COOLER_LOCK" "$PM_CPUIDLE"
            pm_atomic "$PM_MIN_TARGET" "1152000 1401600"
            pm_atomic "$PM_GPU_MINP" 12
        fi
        pm_atomic "$PM_JOYOSE" 1
    elif [ "$_rbk" = extreme ]; then
        rm -f "$PM_NOLIMIT" "$PM_COOLER_LOCK" "$PM_CPUIDLE" "$PM_JOYOSE"
        pm_atomic "$PM_MIN_TARGET" "1152000 1401600"
        pm_atomic "$PM_GPU_MINP" 12
    elif [ "$_rbk" = performance ]; then
        rm -f "$PM_NOLIMIT" "$PM_COOLER_LOCK" "$PM_CPUIDLE" "$PM_JOYOSE"
        pm_atomic "$PM_MIN_TARGET" "748800 1017600"
        pm_atomic "$PM_GPU_MINP" 12
    else
        rm -f "$PM_NOLIMIT" "$PM_COOLER_LOCK" "$PM_CPUIDLE" "$PM_JOYOSE" "$PM_MIN_TARGET" "$PM_GPU_MINP"
    fi
    rm -f "$PM_DIR/.gov"
    pm_logn "state_rebuild: from preset $_rbk zones=$_rb_zone"
    return 0
}

# Zero-fork reader for guard.sh's 1 Hz loop (sets PM_TRIPC / PM_TRIPS).
PM_TRIPC=105000
PM_TRIPS=60000
pm_trip_pair_vars() {
    PM_TRIPC=105000; PM_TRIPS=60000
    _tp_v=""
    IFS= read -r _tp_v 2>/dev/null < "$PM_TRIP" || _tp_v=""
    if [ -n "$_tp_v" ]; then
        _tp_x=${_tp_v%% *}
        _tp_y=${_tp_v#* }
        if pm_valid_trips "$_tp_x" "$_tp_y"; then
            PM_TRIPC=$_tp_x
            PM_TRIPS=$_tp_y
        fi
    fi
    return 0
}
pm_trip_pair() {
    pm_trip_pair_vars
    echo "$PM_TRIPC $PM_TRIPS"
}
pm_trip_compute() { set -- $(pm_trip_pair); echo "$1"; }
pm_trip_skin()    { set -- $(pm_trip_pair); echo "$2"; }

# Called before the first apply or when an optional state file is absent (zero-fork).
# Zero-fork context loader for apply/status/profile hot paths.
PM_CTX_PROFILE=""; PM_CTX_KEY=""; PM_CTX_ZONES_RAW=""; PM_CTX_ZONES_KERNEL=""
PM_CTX_A=""; PM_CTX_B=""; PM_CTX_MIN0=""; PM_CTX_MIN6=""
PM_CTX_GPU=""; PM_CTX_GPU_MINP=""; PM_CTX_DDR=""; PM_CTX_LLCC=""
PM_CTX_GOV=""; PM_CTX_NOLIMIT=0
pm_cooler_lock_on() {
    [ "$(pm_cat "$PM_PROFILE")" = 狂暴 ] && [ "$(pm_cat "$PM_COOLER_LOCK")" = 1 ]
}

pm_load_ctx() {
    PM_CTX_PROFILE=""; IFS= read -r PM_CTX_PROFILE 2>/dev/null < "$PM_PROFILE" || PM_CTX_PROFILE=""
    [ -n "$PM_CTX_PROFILE" ] || PM_CTX_PROFILE=均衡
    case "$PM_CTX_PROFILE" in
        省电) PM_CTX_KEY=powersave ;;
        性能) PM_CTX_KEY=performance ;;
        极限) PM_CTX_KEY=extreme ;;
        狂暴) PM_CTX_KEY=overdrive ;;
        *)    PM_CTX_KEY=balanced ;;
    esac
    PM_CTX_ZONES_RAW=""; IFS= read -r PM_CTX_ZONES_RAW 2>/dev/null < "$PM_ZONES" || PM_CTX_ZONES_RAW=""
    if [ "$PM_CTX_ZONES_RAW" = module ] && pm_rom_supported; then
        PM_CTX_ZONES_KERNEL=no
    else
        PM_CTX_ZONES_KERNEL=yes
    fi
    _cx_p2=""; _cx_p3=""; _cx_p4=""; _cx_p5=""; _cx_p6=""
    if [ -s "$PM_DIR/presets.txt" ]; then
        while IFS='	' read -r _pk _p2 _p3 _p4 _p5 _p6 _p7 _p8 _p9 _p10; do
            [ "$_pk" = "$PM_CTX_KEY" ] || continue
            _cx_p2=$_p3; _cx_p3=$_p4; _cx_p4=$_p5; _cx_p5=$_p6; _cx_p6=$_p7
            break
        done < "$PM_DIR/presets.txt"
    fi
    _cx_t=""; PM_CTX_A=""; PM_CTX_B=""
    IFS= read -r _cx_t 2>/dev/null < "$PM_TARGET" || _cx_t=""
    case "$_cx_t" in
        *" "*) PM_CTX_A=${_cx_t%% *}; PM_CTX_B=${_cx_t#* }; PM_CTX_B=${PM_CTX_B%% *} ;;
    esac
    pm_num "$PM_CTX_A" || PM_CTX_A=$_cx_p2
    pm_num "$PM_CTX_B" || PM_CTX_B=$_cx_p3
    _cx_mt=""; PM_CTX_MIN0=""; PM_CTX_MIN6=""
    IFS= read -r _cx_mt 2>/dev/null < "$PM_MIN_TARGET" || _cx_mt=""
    case "$_cx_mt" in
        *" "*) PM_CTX_MIN0=${_cx_mt%% *}; PM_CTX_MIN6=${_cx_mt#* }; PM_CTX_MIN6=${PM_CTX_MIN6%% *} ;;
    esac
    if ! pm_num "$PM_CTX_MIN0" && [ "$PM_CTX_ZONES_KERNEL" = no ]; then
        case "$PM_CTX_KEY" in
            overdrive)   if pm_cooler_lock_on; then PM_CTX_MIN0=$PM_CTX_A; else PM_CTX_MIN0=1152000; fi ;;
            extreme)     PM_CTX_MIN0=1152000 ;;
            performance) PM_CTX_MIN0=748800 ;;
        esac
    fi
    if ! pm_num "$PM_CTX_MIN6" && [ "$PM_CTX_ZONES_KERNEL" = no ]; then
        case "$PM_CTX_KEY" in
            overdrive)   if pm_cooler_lock_on; then PM_CTX_MIN6=$PM_CTX_B; else PM_CTX_MIN6=1401600; fi ;;
            extreme)     PM_CTX_MIN6=1401600 ;;
            performance) PM_CTX_MIN6=1017600 ;;
        esac
    fi
    PM_CTX_GPU=""; IFS= read -r PM_CTX_GPU 2>/dev/null < "$PM_GPU" || PM_CTX_GPU=""
    PM_CTX_GPU=${PM_CTX_GPU%% *}
    pm_num "$PM_CTX_GPU" || PM_CTX_GPU=$_cx_p4
    PM_CTX_GPU_MINP=""; IFS= read -r PM_CTX_GPU_MINP 2>/dev/null < "$PM_GPU_MINP" || PM_CTX_GPU_MINP=""
    PM_CTX_GPU_MINP=${PM_CTX_GPU_MINP%% *}
    if ! pm_num "$PM_CTX_GPU_MINP" || [ "$PM_CTX_GPU_MINP" -lt 0 ] || [ "$PM_CTX_GPU_MINP" -gt 13 ]; then
        if [ "$PM_CTX_KEY" = overdrive ] && pm_cooler_lock_on; then
            PM_CTX_GPU_MINP=0
        else
            PM_CTX_GPU_MINP=12
        fi
    fi
    _cx_bus=""; PM_CTX_DDR=""; PM_CTX_LLCC=""
    IFS= read -r _cx_bus 2>/dev/null < "$PM_BUS" || _cx_bus=""
    case "$_cx_bus" in
        *" "*) PM_CTX_DDR=${_cx_bus%% *}; PM_CTX_LLCC=${_cx_bus#* }; PM_CTX_LLCC=${PM_CTX_LLCC%% *} ;;
    esac
    pm_num "$PM_CTX_DDR" || PM_CTX_DDR=$_cx_p5
    pm_num "$PM_CTX_LLCC" || PM_CTX_LLCC=$_cx_p6
    PM_CTX_GOV=""; IFS= read -r PM_CTX_GOV 2>/dev/null < "$PM_DIR/.gov" || PM_CTX_GOV=""
    PM_CTX_NOLIMIT=0
    pm_nolimit_on && PM_CTX_NOLIMIT=1
    return 0
}

pm_preset_field() {
    _pf_key=$(pm_preset_key)
    _pf_col=$1
    [ -s "$PM_DIR/presets.txt" ] || return 1
    while IFS='	' read -r _pk _p2 _p3 _p4 _p5 _p6 _p7 _p8 _p9 _p10; do
        [ "$_pk" = "$_pf_key" ] || continue
        case "$_pf_col" in
            2) echo "$_p2" ;; 3) echo "$_p3" ;; 4) echo "$_p4" ;; 5) echo "$_p5" ;;
            6) echo "$_p6" ;; 7) echo "$_p7" ;; 8) echo "$_p8" ;; 9) echo "$_p9" ;; 10) echo "$_p10" ;;
        esac
        return 0
    done < "$PM_DIR/presets.txt"
    return 1
}
pm_gpu_level() {
    _gl_v=""
    pm_get _gl_v "$PM_GPU"
    _gl_v=${_gl_v%% *}
    pm_num "$_gl_v" && echo "$_gl_v" || pm_preset_field 5
}
pm_gpu_minp() {
    _gm_v=""
    pm_get _gm_v "$PM_GPU_MINP"
    _gm_v=${_gm_v%% *}
    if pm_num "$_gm_v" && [ "$_gm_v" -ge 0 ] && [ "$_gm_v" -le 13 ]; then
        echo "$_gm_v"
        return 0
    fi
    if [ "$(pm_preset_key)" = overdrive ] && pm_cooler_lock_on; then
        echo 0
    else
        echo 12
    fi
}
pm_bus_ddr() {
    _bd_v=""
    pm_get _bd_v "$PM_BUS"
    _bd_v=${_bd_v%% *}
    pm_num "$_bd_v" && echo "$_bd_v" || pm_preset_field 6
}
pm_bus_llcc() {
    _bl_v=""
    pm_get _bl_v "$PM_BUS"
    case "$_bl_v" in *" "*) _bl_v=${_bl_v#* }; _bl_v=${_bl_v%% *} ;; *) _bl_v="" ;; esac
    pm_num "$_bl_v" && echo "$_bl_v" || pm_preset_field 7
}

pm_zones_kernel() {
    v=""
    IFS= read -r v 2>/dev/null < "$PM_ZONES"
    [ "$v" = module ] && pm_rom_supported && echo no || echo yes
}
pm_profile_name() {
    v=""
    IFS= read -r v 2>/dev/null < "$PM_PROFILE"
    [ -n "$v" ] && echo "$v" || echo 均衡
}

# Only cache scaling_available_frequencies when it still includes cpuinfo_max_freq.
PM_LADDER_VAL=""
pm_ladder_var() {
    _pl_dir=$1
    _pl_key=${_pl_dir##*/}
    _pl_cache="$PM_DIR/.ladder-$_pl_key"
    _pl_hw=""
    IFS= read -r _pl_hw 2>/dev/null < "$_pl_dir/cpuinfo_max_freq"
    _pl=""
    if [ -s "$_pl_cache" ]; then
        IFS= read -r _pl 2>/dev/null < "$_pl_cache"
        case " $_pl " in
            *" $_pl_hw "*) ;;
            *) _pl=""; rm -f "$_pl_cache" 2>/dev/null ;;
        esac
    fi
    if [ -z "$_pl" ]; then
        IFS= read -r _pl 2>/dev/null < "$_pl_dir/scaling_available_frequencies"
        case " $_pl " in
            *" $_pl_hw "*) echo "$_pl" 2>/dev/null > "$_pl_cache" ;;
        esac
    fi
    PM_LADDER_VAL="$_pl"
}
pm_ladder() {
    pm_ladder_var "$1"
    echo "$PM_LADDER_VAL"
}

# Zero-fork snapping for the 1 Hz guard loop; pm_step_down keeps the stdout API.
PM_STEP_VAL=0
pm_step_down_var() {
    _sd_dir=$1; _sd_t=$2; _sd_pct=$3
    _sd_want=$((_sd_t * _sd_pct / 100))
    _sd_best=0; _sd_bestd=999999999
    pm_ladder_var "$_sd_dir"
    set -- $PM_LADDER_VAL
    for _sd_f in "$@"; do
        pm_num "$_sd_f" || continue
        if [ "$_sd_pct" -lt 100 ] && [ "$_sd_f" -gt "$_sd_want" ]; then continue; fi
        _sd_d=$((_sd_f > _sd_want ? _sd_f - _sd_want : _sd_want - _sd_f))
        if [ "$_sd_d" -lt "$_sd_bestd" ]; then _sd_bestd=$_sd_d; _sd_best=$_sd_f; fi
    done
    if [ "$_sd_best" -gt 0 ]; then PM_STEP_VAL=$_sd_best
    elif [ "$_sd_pct" -lt 100 ]; then PM_STEP_VAL=0; return 1
    else PM_STEP_VAL=$_sd_t; fi
}
pm_step_down() {
    pm_step_down_var "$1" "$2" "$3" || return 1
    echo "$PM_STEP_VAL"
}

pm_stage0() { _v=""; pm_get _v "$PM_STAGE"; _v=${_v%% *}; pm_num "$_v" && echo "$_v"; }
pm_stage6() { _v=""; pm_get _v "$PM_STAGE"; case "$_v" in *" "*) _v=${_v#* }; _v=${_v%% *}; pm_num "$_v" && echo "$_v" ;; esac; }
pm_base0()  { _v=""; pm_get _v "$PM_TARGET"; _v=${_v%% *}; pm_num "$_v" && echo "$_v" || pm_preset_field 3; }
pm_base6()  { _v=""; pm_get _v "$PM_TARGET"; case "$_v" in *" "*) _v=${_v#* }; _v=${_v%% *} ;; *) _v="" ;; esac; pm_num "$_v" && echo "$_v" || pm_preset_field 4; }

pm_target0() { _v=$(pm_stage0); [ -n "$_v" ] && echo "$_v" || pm_base0; }
pm_target6() { _v=$(pm_stage6); [ -n "$_v" ] && echo "$_v" || pm_base6; }

pm_min0() {
    _v=""; pm_get _v "$PM_MIN_TARGET"; _v=${_v%% *}
    if pm_num "$_v"; then echo "$_v"; return 0; fi
    [ "$(pm_zones_kernel)" = no ] || return 0
    case "$(pm_preset_key)" in
        overdrive)   if pm_cooler_lock_on; then pm_base0; else echo 1152000; fi ;;
        extreme)     echo 1152000 ;;
        performance) echo 748800 ;;
    esac
}
pm_min6() {
    _v=""; pm_get _v "$PM_MIN_TARGET"; case "$_v" in *" "*) _v=${_v#* }; _v=${_v%% *} ;; *) _v="" ;; esac
    if pm_num "$_v"; then echo "$_v"; return 0; fi
    [ "$(pm_zones_kernel)" = no ] || return 0
    case "$(pm_preset_key)" in
        overdrive)   if pm_cooler_lock_on; then pm_base6; else echo 1401600; fi ;;
        extreme)     echo 1401600 ;;
        performance) echo 1017600 ;;
    esac
}

pm_guard_pid() {
    p=""
    pm_get p "$PM_DIR/.guard_lock/pid" || return 1
    pm_num "$p" && [ -d "/proc/$p" ] &&
        grep -aq "$PM_DIR/guard.sh" "/proc/$p/cmdline" 2>/dev/null || return 1
    echo "$p"
}

pm_heartbeat_fresh() {
    pm_now || return 1
    _beat=""
    pm_get _beat "$PM_HEARTBEAT" || {
        [ "$PM_RUN_DIR" != "$PM_DIR" ] && pm_get _beat "$PM_DIR/.heartbeat" || return 1
    }
    pm_num "$_beat" && [ "$PM_NOW" -ge "$_beat" ] && [ $((PM_NOW-_beat)) -le 15 ]
}
pm_guard_healthy() {
    pm_guard_pid >/dev/null && pm_heartbeat_fresh
}

pm_guard_up() {
    [ -f "$PM_DIR/remove" ] && return 1
    [ -f "$PM_DIR/disable" ] && return 1
    [ -f "$PM_OFF" ] && return 1
    return 0
}

# A suspended device advances /proc/uptime but its sleeping guard cannot tick.
# Only grant a live PID on kernel policy one sampling interval to catch up.
pm_watchdog_needed() {
    pm_guard_up && [ ! -f "$PM_DIR/update" ] && [ ! -f "$PM_DIR/.applying" ] &&
        [ ! -f "$PM_DIR/.restore_pending" ] && ! pm_writer_active || return 1
    pm_guard_pid >/dev/null 2>&1 || return 0
    pm_heartbeat_fresh && return 1
    if [ "$(pm_cat "$PM_ZONES")" = kernel ]; then
        _wd_left=5
        while [ "$_wd_left" -gt 0 ]; do
            sleep 1
            pm_guard_up && [ ! -f "$PM_DIR/update" ] && [ ! -f "$PM_DIR/.applying" ] &&
                [ ! -f "$PM_DIR/.restore_pending" ] && ! pm_writer_active || return 1
            pm_guard_pid >/dev/null 2>&1 || return 0
            pm_heartbeat_fresh && return 1
            _wd_left=$((_wd_left - 1))
        done
    fi
    return 0
}

pm_guard_start() {
    pm_guard_up || return 1
    if pm_guard_pid >/dev/null 2>&1; then
        pm_guard_healthy && return 0
        pm_guard_stop || return 1
    fi
    setsid sh "$PM_DIR/guard.sh" </dev/null >/dev/null 2>&1 &
    n=0
    while [ $n -lt 10 ]; do
        sleep 0.5 2>/dev/null || sleep 1
        gp=$(pm_guard_pid 2>/dev/null)
        if [ -n "$gp" ]; then pm_logn "guard_start: ok pid=$gp"; return 0; fi
        n=$((n + 1))
    done
    pm_loge "guard_start: FAILED"
    return 1
}

pm_guard_stop() {
    gp=$(pm_guard_pid) || return 0
    kill "$gp" 2>/dev/null
    n=0
    while [ "$(pm_guard_pid)" = "$gp" ]; do
        [ "$n" -lt 10 ] || return 1
        sleep 0.5
        n=$((n+1))
    done
}

# Read-only scan of other active KernelSU/Magisk modules touching thermal or CPU/GPU ceilings.
pm_scan_conflicts() {
    _sc_root=/data/adb/modules
    [ -d "$_sc_root" ] || return 0
    _sc_cache="$PM_SAVED/.conflicts_static"
    _sc_use_cache=0
    if [ -f "$_sc_cache" ] && pm_now; then
        _sc_mt=$(_pm_mtime "$_sc_cache")
        if pm_num "$_sc_mt" && [ $(( $(date +%s) - _sc_mt )) -lt 60 ] 2>/dev/null; then
            _sc_use_cache=1
        fi
    fi
    if [ "$_sc_use_cache" = 1 ]; then
        cat "$_sc_cache" 2>/dev/null
    else
        _sc_out=""
        for _md in "$_sc_root"/*; do
            [ -d "$_md" ] || continue
            _mid=${_md##*/}
            [ "$_mid" = "pianomax" ] && continue
            [ -f "$_md/disable" ] || [ -f "$_md/remove" ] && continue
            _reason=""
            for _sub in "$_md/system" "$_md/vendor" "$_md/odm"; do
                [ -d "$_sub" ] || continue
                _hit=$(find "$_sub" -type f \( -name '*thermal*' -o -name 'perfboostsconfig.xml' \) 2>/dev/null | head -n 1)
                if [ -n "$_hit" ]; then
                    case "$_hit" in
                        *perfboostsconfig.xml) _reason="perfboostsconfig.xml" ;;
                        *) _reason="thermal override" ;;
                    esac
                    break
                fi
            done
            if [ -z "$_reason" ]; then
                for _sh in "$_md"/service.sh "$_md"/post-fs-data.sh "$_md"/boot-completed.sh "$_md"/*.sh "$_md"/service.d/*.sh; do
                    [ -f "$_sh" ] || continue
                    case "${_sh##*/}" in uninstall.sh|customize.sh|action.sh) continue ;; esac
                    if grep -Eq 'mi_thermald|scaling_max_freq|scaling_min_freq|max_pwrlevel|core_ctl|chmod[^a-zA-Z0-9]*444' "$_sh" 2>/dev/null; then
                        _reason="tuning script"
                        break
                    fi
                done
            fi
            if [ -z "$_reason" ]; then
                _mid_lc=$(printf '%s' "$_mid" | tr 'A-Z' 'a-z')
                case "$_mid_lc" in
                    removethermal*|uperf*|fas*|yc_*|cu_*) _reason="known tuning/thermal module" ;;
                esac
            fi
            [ -n "$_reason" ] && _sc_out="${_sc_out}${_mid}|${_reason}
"
        done
        [ -d "$PM_SAVED" ] || mkdir -p "$PM_SAVED" 2>/dev/null || true
        printf '%s' "$_sc_out" > "$_sc_cache" 2>/dev/null || true
        printf '%s' "$_sc_out"
    fi
    if pidof scene-daemon >/dev/null 2>&1 ||
       { [ -d "$_sc_root/scene_swap_controller" ] &&
         [ ! -f "$_sc_root/scene_swap_controller/disable" ] &&
         [ ! -f "$_sc_root/scene_swap_controller/remove" ]; }; then
        echo "scene-daemon|process or controller detected; check live node permissions"
    fi
    return 0
}

# Read-only UFS wear estimation helper; outputs "<life_pct>|<eol_pct>".
pm_ufs_health() {
    _est=""
    _eol=""
    _hdir=/sys/devices/platform/soc/1d84000.ufshc/health_descriptor
    _dump=/sys/devices/virtual/mi_memory/mi_memory_device/ufshcd0/dump_health_desc
    if [ -r "$_hdir/life_time_estimation_a" ]; then
        pm_get _est "$_hdir/life_time_estimation_a"
        _est=${_est%%[ 	]*}
    fi
    if [ -r "$_hdir/eol_info" ]; then
        pm_get _eol "$_hdir/eol_info"
        _eol=${_eol%%[ 	]*}
    fi
    if { [ -z "$_est" ] || [ -z "$_eol" ]; } && [ -r "$_dump" ]; then
        [ -z "$_est" ] && _est=$(grep -m1 'bDeviceLifeTimeEstA' "$_dump" 2>/dev/null | sed 's/.*=[[:space:]]*//' | tr -d ' \t\r\n')
        [ -z "$_eol" ] && _eol=$(grep -m1 'bPreEOLInfo' "$_dump" 2>/dev/null | sed 's/.*=[[:space:]]*//' | tr -d ' \t\r\n')
    fi
    case "$_est" in
        0x01|0x1|0X01|0X1) _life="0%-10%" ;;
        0x02|0x2|0X02|0X2) _life="10%-20%" ;;
        0x03|0x3|0X03|0X3) _life="20%-30%" ;;
        0x04|0x4|0X04|0X4) _life="30%-40%" ;;
        0x05|0x5|0X05|0X5) _life="40%-50%" ;;
        0x06|0x6|0X06|0X6) _life="50%-60%" ;;
        0x07|0x7|0X07|0X7) _life="60%-70%" ;;
        0x08|0x8|0X08|0X8) _life="70%-80%" ;;
        0x09|0x9|0X09|0X9) _life="80%-90%" ;;
        0x0a|0x0A|0xa|0xA|0X0a|0X0A|0Xa|0XA) _life="90%-100%" ;;
        0x0b|0x0B|0xb|0xB|0X0b|0X0B|0Xb|0XB) _life=">100%" ;;
        *) _life="-" ;;
    esac
    case "$_eol" in
        0x01|0x1|0X01|0X1) _eols="<80%" ;;
        0x02|0x2|0X02|0X2) _eols="~80%" ;;
        0x03|0x3|0X03|0X3) _eols=">90%" ;;
        *) _eols="-" ;;
    esac
    echo "$_life|$_eols"
}

pm_gpu_allowed() {
    _tp=$(pm_cat "$GPU/thermal_pwrlevel")
    pm_range "$_tp" 0 13 && [ "$1" -ge "$_tp" ]
}

# Keep the WebUI and the diagnostic report on one parser. mksh math wraps at 32 bits.
pm_storage_values() {
    _ufs=$(pm_ufs_health 2>/dev/null)
    IFS='|' read -r _ulife _ueol <<PM_UFS
$_ufs
PM_UFS
    _zdisk=""; _zorig=""; _zcompr=""; _zr="-"; _zalgo=""; _zbd=""; _zwb=0
    [ -d /sys/block/zram0 ] || return 0
    _zalgo=$(sed -n 's/.*\[\([^]]*\)\].*/\1/p' /sys/block/zram0/comp_algorithm 2>/dev/null)
    _zds=$(pm_cat /sys/block/zram0/disksize)
    set -- $(pm_cat /sys/block/zram0/mm_stat)
    _zvals=$(awk -v d="$_zds" -v o="$1" -v c="$2" '
        function mib(x) { return (x ~ /^[0-9]+$/ ? int(x / 1048576) : "") }
        BEGIN { printf "%s|%s|%s|%s\n", mib(d),mib(o),mib(c),
            (o ~ /^[0-9]+$/ && c ~ /^[0-9]+$/ && c+0 > 0 ? sprintf("%.2fx",o/c) : "-") }')
    IFS='|' read -r _zdisk _zorig _zcompr _zr <<PM_ZDATA
$_zvals
PM_ZDATA
    _zbd=$(pm_cat /sys/block/zram0/backing_dev | tr -d ' \t\r\n')
    if [ -e /sys/block/zram0/writeback ] && [ -n "$_zbd" ] && [ "$_zbd" != "none" ] && [ "$_zbd" != chp ]; then _zwb=1; fi
}
