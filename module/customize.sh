#!/system/bin/sh
# PianoMax - install hook
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.

umask 022
DEV=$(getprop ro.product.device 2>/dev/null)
if [ "$DEV" != "piano" ]; then
    abort "! PianoMax is only for Xiaomi Pad 8 Pro (piano), detected: $DEV"
fi

# Only take over a documented snapshot set after the previous worker is gone.
pm_pending_summary() {
    _pm_left=""
    for _pm_f in "$_pm_persist"/*; do
        [ -e "$_pm_f" ] || [ -L "$_pm_f" ] || continue
        _pm_left="$_pm_left ${_pm_f##*/}"
    done
    ui_print "- cleanup: bytes=$(stat -c %s "$_pm_pending" 2>/dev/null) boot=${_pm_kind:-unknown} files=$_pm_left"
}

pm_resume_cleanup() {
    [ -d "$_pm_persist" ] && [ ! -L "$_pm_persist" ] || return 1
    [ ! -L "$_pm_persist/uninstall_worker" ] && [ ! -L "$_pm_persist/uninstall.log" ] || return 1
    [ -f "$_pm_pending" ] && [ ! -L "$_pm_pending" ] || return 1
    [ "$(stat -c %s "$_pm_pending")" -le 42 ] || return 1
    _pm_saved=$(cat "$_pm_pending") || return 1
    _pm_boot=$(cat /proc/sys/kernel/random/boot_id) || return 1
    _pm_kind=unknown
    if [ ! -s "$_pm_pending" ]; then
        _pm_kind=legacy
    else
        case "$_pm_saved" in boot=*) ;; *) return 1 ;; esac
        for _pm_id in "${_pm_saved#boot=}" "$_pm_boot"; do
            [ "${#_pm_id}" -eq 36 ] || return 1
            printf '%s\n' "$_pm_id" | grep -Eq '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$' || return 1
        done
        _pm_kind=previous
        [ "$_pm_saved" != "boot=$_pm_boot" ] || _pm_kind=current
    fi
    [ "$(getprop sys.boot_completed)" = 1 ] || return 1
    if [ "$_pm_kind" != previous ]; then
        [ "$1" = waited ] || return 1
        if [ "$_pm_kind" = current ]; then
            _pm_pid=$(cat "$_pm_persist/uninstall_worker" 2>/dev/null) || return 1
            case "$_pm_pid" in ""|0*|*[!0-9]*) return 1 ;; esac
            [ ! -d "/proc/$_pm_pid" ] || return 1
        else
            # Old empty markers have no boot identity. Allow the full legacy
            # worker budget, then require a successful negative process check.
            read -r _pm_uptime _pm_idle < /proc/uptime || return 1
            [ "${_pm_uptime%%.*}" -ge 300 ] || return 1
        fi
        _pm_rc=0
        pgrep -f '[ ]--late /data/adb/[.]pianomax$' >/dev/null 2>&1 || _pm_rc=$?
        [ "$_pm_rc" = 1 ] || return 1
    fi
    for _pm_file in /data/adb/modules/pianomax/module.prop /data/adb/modules/.pianomax_off \
        "$_pm_persist"/thermal* "$_pm_incomplete"; do
        [ ! -e "$_pm_file" ] && [ ! -L "$_pm_file" ] || return 1
    done
    _pm_tasks=0
    for _pm_file in "$_pm_persist"/secure.* "$_pm_persist"/system.* "$_pm_persist"/global.* "$_pm_persist"/joyose_disabled; do
        [ ! -L "$_pm_file" ] || return 1
        [ -e "$_pm_file" ] || continue
        [ -f "$_pm_file" ] || return 1
        case "${_pm_file##*/}" in
            joyose_disabled) [ ! -s "$_pm_file" ] || return 1 ;;
            secure.miui_refresh_rate|secure.user_refresh_rate|secure.speed_mode_enable|system.min_refresh_rate|system.peak_refresh_rate|global.watchdog_timeout_millis)
                [ "$(stat -c %s "$_pm_file")" -le 32 ] || return 1
                _pm_val=$(cat "$_pm_file") || return 1
                case "${_pm_file##*/}" in
                    global.watchdog_timeout_millis) _pm_pattern='[0-9]{1,9}' ;;
                    secure.speed_mode_enable) _pm_pattern='[01]' ;;
                    *) _pm_pattern='[0-9]{1,3}([.][0-9]+)?' ;;
                esac
                printf '%s\n' "$_pm_val" | grep -Eq "^(null|__UNSET__|$_pm_pattern)$" || return 1
                case "$_pm_val" in *'
'*) return 1 ;; esac ;;
            *) return 1 ;;
        esac
        _pm_tasks=1
    done
    _pm_packages=$(pm list packages --user 0 2>/dev/null) || return 1
    printf '%s\n' "$_pm_packages" | grep -qx 'package:android' || return 1
    if printf '%s\n' "$_pm_packages" | grep -qx 'package:com\.pianomax\.app'; then return 1; fi
    [ "$(cat "$_pm_pending")" = "$_pm_saved" ] && [ ! -e "$_pm_incomplete" ] || return 1
    if [ "$_pm_tasks" = 1 ]; then
        pm path android >/dev/null 2>&1 || return 1
        ui_print "- 正在核对上次卸载遗留的系统设置（$_pm_kind）…"
        if ! sh "$MODPATH/uninstall.sh" --recover-settings "$_pm_persist"; then
            pm_pending_summary
            if [ ! -L "$_pm_persist/uninstall.log" ]; then
                (umask 077; echo "install: settings or package verification failed ($_pm_kind)" >> "$_pm_persist/uninstall.log")
            fi
            abort "! 设置或应用列表校验失败。未确认的快照与清理标记已保留，请在系统就绪后重试。"
        fi
    fi
    [ "$(cat "$_pm_pending")" = "$_pm_saved" ] && [ ! -e "$_pm_incomplete" ] || return 1
    rm -f "$_pm_persist/uninstall_worker" "$_pm_persist/uninstall.log" "$_pm_pending"
}

pm_check_cleanup_failure() {
    [ ! -e "$_pm_incomplete" ] && [ ! -L "$_pm_incomplete" ] && return 0
    _pm_failure=""
    if [ -f "$_pm_incomplete" ] && [ ! -L "$_pm_incomplete" ]; then
        IFS= read -r _pm_failure < "$_pm_incomplete" || :
    fi
    case "$_pm_failure" in
        thermal) _pm_reason="温控表尚未恢复" ;;
        late_timeout) _pm_reason="开机后的清理任务超时" ;;
        settings_or_apk) _pm_reason="系统设置或桌面应用未清理完成" ;;
        *) _pm_reason="上次卸载未完成" ;;
    esac
    pm_pending_summary
    abort "! Previous uninstall incomplete. $_pm_reason。请保留 $_pm_persist 备份并反馈安装日志。"
}

_pm_persist=/data/adb/.pianomax
_pm_pending=$_pm_persist/uninstall_pending
_pm_incomplete=$_pm_persist/uninstall_incomplete
pm_check_cleanup_failure
if [ -e "$_pm_pending" ] || [ -L "$_pm_pending" ]; then
    if pm_resume_cleanup initial; then
        ui_print "- 已确认上次开机的清理工作已完成。"
    else
        ui_print "- 正在等待上次卸载清理完成，最多等待 15 秒…"
        _pm_wait=0
        while [ -e "$_pm_pending" ] || [ -L "$_pm_pending" ]; do
            pm_check_cleanup_failure
            [ "$_pm_wait" -lt 15 ] || break
            sleep 1
            _pm_wait=$((_pm_wait + 1))
        done
        # The worker can replace pending with incomplete on the last tick.
        pm_check_cleanup_failure
        if [ -e "$_pm_pending" ] || [ -L "$_pm_pending" ]; then
            if ! pm_resume_cleanup waited; then
                pm_pending_summary
                abort "! Previous cleanup pending. 清理尚未完成，请在开机 5 分钟后重试。若仍失败，请保留 $_pm_persist 并反馈安装日志。"
            fi
        fi
        ui_print "- 卸载清理已完成，继续安装。"
    fi
    pm_check_cleanup_failure
fi

# Private experiment builds used higher APK codes. Never silently downgrade
# the installed app or remove user data during module installation.
_installed_code=$(dumpsys package com.pianomax.app 2>/dev/null | sed -n 's/.*versionCode=\([0-9][0-9]*\).*/\1/p' | head -n 1)
_rc_code=$(sed -n 's/^companionVersionCode=//p' "$MODPATH/module.prop")
[ -n "$_rc_code" ] || _rc_code=$(sed -n 's/^versionCode=//p' "$MODPATH/module.prop")
if [ -n "$_installed_code" ] && [ "$_installed_code" -gt "$_rc_code" ] 2>/dev/null; then
    abort "! Companion app is newer ($_installed_code > $_rc_code). Remove the experimental app manually before installing this release."
fi
chmod 755 "$MODPATH"/*.sh 2>/dev/null
chmod 755 "$MODPATH"/lib/*.sh 2>/dev/null
chmod 755 "$MODPATH/bin" "$MODPATH/bin/pm-fast" 2>/dev/null
chmod 644 "$MODPATH/manager.apk" "$MODPATH/launcher.png" 2>/dev/null
chmod 755 "$MODPATH/webroot" "$MODPATH/webroot/control.sh" 2>/dev/null
# Link pm-fast CLI into root manager bin dir (LSPosed lspctl convention).
if [ -d /data/adb/ksu/bin ]; then
    ln -sfn /data/adb/modules/pianomax/bin/pm-fast /data/adb/ksu/bin/pm-fast 2>/dev/null || true
elif [ -d /data/adb/ap/bin ]; then
    ln -sfn /data/adb/modules/pianomax/bin/pm-fast /data/adb/ap/bin/pm-fast 2>/dev/null || true
fi
# Auto-restore active/pending state on upgrade so updates install cleanly.
_old=/data/adb/modules/pianomax
_pm_ota=0
if [ -f "$_old/module.prop" ] && [ "$_old" != "$MODPATH" ]; then
    _need_restore=0
    _was_off=0
    [ -e /data/adb/modules/.pianomax_off ] && _was_off=1 || _need_restore=1
    for _pending in .restore_pending .applying; do
        [ -f "$_old/$_pending" ] && _need_restore=1
    done
    # Snapshot both choices before the old restore can remove working state.
    _profile=$(cat "$_old/.profile" 2>/dev/null)
    _zones=$(cat "$_old/.zones" 2>/dev/null)
    _old_rom=$(cat "$_old/.last_rom" 2>/dev/null)
    _new_rom=$(getprop ro.build.version.incremental 2>/dev/null)
    if [ -e "$_old/.ota_detected" ] || { [ -n "$_old_rom" ] && [ "$_old_rom" != "$_new_rom" ]; }; then
        _pm_ota=1
        _need_restore=1
    fi
    case "$_profile" in
        省电|均衡|性能|极限|狂暴) ;;
        *) _profile=均衡; _zones=kernel ;;
    esac
    if [ "$_pm_ota" = 1 ] || [ -e "$_old/.config_pending" ]; then
        _profile=均衡
        _zones=kernel
    fi
    case "$_profile:$_zones" in
        均衡:module|性能:module|极限:module|狂暴:module) ;;
        *) _zones=kernel ;;
    esac
    printf '%s\n' "$_profile" > "$MODPATH/.profile" || abort "! Cannot preserve profile"
    printf '%s\n' "$_zones" > "$MODPATH/.zones" || abort "! Cannot preserve thermal policy"
    _vote_saved=0
    for _vote_file in /dev/.pianomax-values/sys/kernel/msm_performance/parameters/cpu_min_freq \
        /dev/.pianomax-values/sys/kernel/msm_performance/parameters/cpu_max_freq \
        /dev/.pianomax-values/sys/module/msm_performance/parameters/cpu_min_freq \
        /dev/.pianomax-values/sys/module/msm_performance/parameters/cpu_max_freq \
        /dev/.pianomax-values/sys/module/migt/parameters/migt_freq \
        /dev/.pianomax-values/sys/module/migt/parameters/migt_ceiling_freq; do
        if [ -f "$_vote_file" ]; then
            _vote_saved=1
            _need_restore=1
            break
        fi
    done
    if [ "$_need_restore" = 1 ]; then
        ui_print "- Upgrade: stopping old guard/daemon before restore..."
        _old_gp=$(cat "$_old/.guard_lock/pid" 2>/dev/null)
        case "$_old_gp" in
            ''|*[!0-9]*) ;;
            *)
                if ! grep -aq "$_old/guard.sh" "/proc/$_old_gp/cmdline" 2>/dev/null; then
                    _old_gp=""
                else
                    kill -TERM "$_old_gp" 2>/dev/null || true
                fi
                _wi=0
                while [ -n "$_old_gp" ] && [ -d "/proc/$_old_gp" ] && [ "$_wi" -lt 20 ]; do
                    sleep 0.1 2>/dev/null || sleep 1
                    _wi=$((_wi + 1))
                done ;;
        esac
        if [ -x "$_old/bin/pm-fast" ]; then
            "$_old/bin/pm-fast" stop-daemon >/dev/null 2>&1 || true
        fi
        ui_print "- Upgrade: restoring existing active/pending state..."
        # Old restore code cannot round-trip the driver's trailing space.
        # Handle these snapshots before old restore.sh can toggle the off flag.
        if [ "$_vote_saved" = 1 ] && [ -x "$MODPATH/bin/pm-fast" ]; then
            PM_DIR="$_old" "$MODPATH/bin/pm-fast" restore >/dev/null 2>&1 ||
                abort "! Auto-restore failed. Check $_old/pianomax.log for the failed node. Recovery data retained."
            ui_print "- Upgrade: existing state restored via bundled pm-fast (CPU votes)"
        elif [ -x "$_old/bin/pm-fast" ] && "$_old/bin/pm-fast" restore >/dev/null 2>&1; then
            ui_print "- Upgrade: existing state restored via pm-fast"
        elif [ -f "$_old/restore.sh" ] && sh "$_old/restore.sh" >/dev/null 2>&1; then
            ui_print "- Upgrade: existing state restored via restore.sh"
            [ "$_was_off" = 1 ] || rm -f /data/adb/modules/.pianomax_off 2>/dev/null || true
        elif [ -x "$MODPATH/bin/pm-fast" ] && PM_DIR="$_old" "$MODPATH/bin/pm-fast" restore >/dev/null 2>&1; then
            ui_print "- Upgrade: existing state restored via bundled pm-fast"
        else
            abort "! Auto-restore failed on existing installation; restore manually before upgrading"
        fi
    fi
    # Rebuild from the chosen preset, respecting explicit opt-outs on upgrade.
    if [ "$_profile" = 狂暴 ]; then
        if [ "$(cat "$_old/.nolimit" 2>/dev/null)" = 0 ]; then
            echo 0 > "$MODPATH/.nolimit" || abort "! Cannot preserve no-throttling preference"
        fi
    fi
    if [ -f "$_old/.nolimit_optout" ] || { [ "$_profile" = 狂暴 ] && [ "$(cat "$_old/.nolimit" 2>/dev/null)" = 0 ]; }; then
        touch "$MODPATH/.nolimit_optout" || abort "! Cannot preserve thermal protection preference"
    fi
    if [ -f "$_old/.cooler_optout" ]; then
        touch "$MODPATH/.cooler_optout" || abort "! Cannot preserve cooler preference"
    fi
    # Clean stale pending markers after verified restore.
    rm -f "$MODPATH/.restore_pending" "$MODPATH/.applying" 2>/dev/null || true
fi
[ -s "$MODPATH/.profile" ] || echo 均衡 > "$MODPATH/.profile" || abort "! Cannot initialize profile"
rm -f "$MODPATH/.tripped" "$MODPATH/.stage" "$MODPATH/.level" "$MODPATH/.ota_detected" 2>/dev/null || true
_cur_rom=$(getprop ro.build.version.incremental 2>/dev/null)
if [ -n "$_cur_rom" ]; then
    printf '%s\n' "$_cur_rom" 2>/dev/null > "$MODPATH/.last_rom" || true
fi

if [ "$_pm_ota" = 1 ]; then
    touch /data/adb/modules/.pianomax_off || abort "! Cannot keep scheduling off after OTA"
    echo "upgrade after ROM change" > "$MODPATH/.ota_detected" || abort "! Cannot preserve OTA state"
    ui_print "- ROM 变化，重启后保持均衡和关闭状态，请确认后再开启。"
fi
ui_print "- $(sed -n 's/^version=//p' "$MODPATH/module.prop") · 温控归属 $(cat "$MODPATH/.zones" 2>/dev/null || echo kernel)"

# Keep the rose on a single Braille grid. U+2800 preserves indentation in trimmed logs.
ui_print ""
ui_print "⠀⠀⠀⢀⣀⣀⣀⡴⢚⠋⠉⠳⡄"
ui_print "⠀⠀⠰⡏⢠⡞⢵⣋⣍⡽⢀⣼⠃⣴⠋⣷"
ui_print "⢀⣀⡀⢽⢮⣙⠒⠛⢉⡴⠋⢸⢸⠃⢰⡏"
ui_print "⢯⡀⠈⠫⣳⡈⠓⢦⡏⠀⠀⣼⢸⠀⣿"
ui_print "⠀⠉⢷⡀⠱⣳⡀⢺⢹⡄⢀⣏⠏⣼⠃"
ui_print "⠀⠀⠀⠹⣄⠙⢷⣬⣦⣧⣾⡿⠚⠁"
ui_print "⠀⠀⠀⠀⠈⠳⢤⣭⢿⣷⠀⠀⠀⠀⠀⣠"
ui_print "⠀⠀⠀⠀⠀⠀⠀⠀⠀⣿⢀⣠⠶⠒⢋⡿"
ui_print "⠀⠀⠀⠀⠀⠀⠀⠀⢰⣯⢏⡤⠆⢀⡾"
ui_print "⠀⠀⠀⠀⠀⠀⠀⠀⣾⣿⣭⠴⠟⠉"
ui_print "⠀⠀⠀⠀⠀⠀⠀⣰⡏"
ui_print "⠀⠀⠀⠀⠀⠀⣴⠏"
ui_print "⠀⠀⠀⠀⠀⢰⡟"
ui_print "✦━━⠀𝑷𝒊𝒂𝒏𝒐𝑴𝒂𝒙⠀━━✦"
ui_print "⠀⠀⠀⠀⠀⠀by 夜"
ui_print ""

ui_print "- PianoMax for Xiaomi Pad 8 Pro (piano / SM8750P)"
ui_print "- CPU 3532800 / 4320000, GPU up to 1100 MHz, DDR 4761000, LLCC 1211000"
ui_print "- Selected profile: $(cat "$MODPATH/.profile")"
ui_print "- Overdrive defaults to full lock (cooler_lock=1, nolimit=1); toggle off to switch to dynamic full headroom."
ui_print "- Open the PianoMax companion app or KernelSU WebUI to configure"

if [ -f "$MODPATH/lib/common.sh" ]; then
    PM_DIR=$MODPATH
    . "$MODPATH/lib/common.sh"
    PM_ENV=$(pm_detect_root)
    PM_MGR=$(printf '%s\n' "$PM_ENV" | cut -d '|' -f1)
    case "$PM_MGR" in
        ksu)        ui_print "- manager: KernelSU ($PM_ENV)" ;;
        apatch)     ui_print "- manager: APatch ($PM_ENV)" ;;
        magisk)     ui_print "- manager: Magisk ($PM_ENV)" ;;
        rootonly)   ui_print "- manager: none, bare root; supervisor features will be limited" ;;
        *)          ui_print "- manager: unrecognized ($PM_ENV); continuing with standard paths" ;;
    esac
fi

for _md in /data/adb/modules/*; do
    [ -d "$_md" ] || continue
    _mid=${_md##*/}
    [ "$_mid" = "pianomax" ] && continue
    [ -f "$_md/disable" ] || [ -f "$_md/remove" ] && continue
    _hit=""
    for _sub in "$_md/system" "$_md/vendor" "$_md/odm"; do
        [ -d "$_sub" ] || continue
        _hit=$(find "$_sub" -type f \( -name '*thermal*' -o -name 'perfboostsconfig.xml' \) 2>/dev/null | head -n 1)
        [ -n "$_hit" ] && break
    done
    if [ -z "$_hit" ]; then
        for _sh in "$_md"/service.sh "$_md"/post-fs-data.sh "$_md"/boot-completed.sh "$_md"/*.sh "$_md"/service.d/*.sh; do
            [ -f "$_sh" ] || continue
            case "${_sh##*/}" in uninstall.sh|customize.sh|action.sh) continue ;; esac
            if grep -Eq 'mi_thermald|scaling_max_freq|scaling_min_freq|max_pwrlevel|core_ctl|chmod[^a-zA-Z0-9]*444' "$_sh" 2>/dev/null; then
                _hit="$_sh"
                break
            fi
        done
    fi
    if [ -z "$_hit" ]; then
        _mid_lc=$(printf '%s' "$_mid" | tr 'A-Z' 'a-z')
        case "$_mid_lc" in
            removethermal*|uperf*|fas*|yc_*|cu_*) _hit="$_mid" ;;
        esac
    fi
    if [ -n "$_hit" ]; then
        ui_print "- 调度相关模块（仅供排查）: $_mid"
    fi
done
if pidof scene-daemon >/dev/null 2>&1 ||
   { [ -d /data/adb/modules/scene_swap_controller ] &&
     [ ! -f /data/adb/modules/scene_swap_controller/disable ] &&
     [ ! -f /data/adb/modules/scene_swap_controller/remove ]; }; then
    ui_print "- 检测到 Scene 调度组件，实际节点权限见系统诊断。"
fi
