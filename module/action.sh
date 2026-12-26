#!/system/bin/sh
# PianoMax - module card action button
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.

. "$(dirname "$0")/lib/common.sh"
PM_COMP=ui
. "$(dirname "$0")/lib/apply.sh"

if [ "$(getprop ro.product.device)" != "piano" ]; then
    echo "PianoMax: unsupported device $(getprop ro.product.device)"
    exit 1
fi

# Prefer launching the companion App; reinstall it via action.sh if user previously removed it.
if ! pm path com.pianomax.app >/dev/null 2>&1 && [ -f "$PM_DIR/manager.apk" ]; then
    _apk_sz=$(wc -c < "$PM_DIR/manager.apk" 2>/dev/null)
    _apk_sz=${_apk_sz##* }
    if [ -n "$_apk_sz" ] && pm install -r -i com.android.shell -S "$_apk_sz" < "$PM_DIR/manager.apk" >/dev/null 2>&1; then
        mkdir -p -m 700 "$PM_PERSIST" 2>/dev/null || true
        _apk_hash=$(sha256sum "$PM_DIR/manager.apk" 2>/dev/null | cut -d' ' -f1)
        [ -n "$_apk_hash" ] && pm_atomic "$PM_PERSIST/.apk_sha256" "$_apk_hash"
        echo "已重新安装 PianoMax 桌面应用"
    fi
fi
if pm path com.pianomax.app >/dev/null 2>&1; then
    if [ -x "$PM_DIR/bin/pm-fast" ]; then
        "$PM_DIR/bin/pm-fast" daemon </dev/null >/dev/null 2>&1 &
        sleep 0.2 2>/dev/null || sleep 1
        "$PM_DIR/bin/pm-fast" sync-auth >/dev/null 2>&1 || true
    fi
    if am start --user 0 -n com.pianomax.app/.MainActivity >/dev/null 2>&1; then
        echo "正在打开 PianoMax..."
        exit 0
    fi
fi

echo "未能启动 PianoMax，模块开关保持原状。请检查应用安装状态或打开 WebUI。"
exit 1
