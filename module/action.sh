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

card() {
    ver=$(grep -m1 '^version=' "$PM_DIR/module.prop" 2>/dev/null | cut -d= -f2)
    echo " ----------------------------------------"
    echo "  PianoMax $ver"
    echo ""
    echo "  $1"
    [ -n "$2" ] && { echo "  $2"; }
    echo ""
    mhz() { n=$(cat "$1" 2>/dev/null); pm_num "$n" && echo $((n / 1000)) || echo 0; }
    echo "  CPU   $(mhz "$CFG/policy0/scaling_cur_freq") / $(mhz "$CFG/policy6/scaling_cur_freq") MHz"
    echo "  GPU   $(pm_cat "$GPU/clock_mhz") MHz"
    echo "  总线  DDR $(mhz "$BUS/DDR/cur_freq") · LLCC $(mhz "$BUS/LLCC/cur_freq")"
    # Reuse the same validated temperature fields as the WebUI.
    CV="-"; GV="-"; BV="-"
    while IFS='=' read -r key value; do
        pm_num "$value" || continue
        case "$key" in
            t_cpu) CV=$value ;;
            t_gpu) GV=$value ;;
            t_batt) BV=$value ;;
        esac
    done <<EOF
$(sh "$PM_DIR/status.sh" --snapshot)
EOF
    echo "  温度  CPU ${CV}° GPU ${GV}° 电池 ${BV}°"
    av=$(grep MemAvailable /proc/meminfo 2>/dev/null | tr -s ' ' | cut -d' ' -f2)
    pm_num "$av" && echo "  内存  $((av / 1024)) MB 可用"
    echo "  守护  $(pm_guard_healthy >/dev/null 2>&1 && echo 运行中 || echo 已停止)"
    echo ""
    echo " ----------------------------------------"
}

if [ -f "$PM_OFF" ] && [ ! -e "$PM_DIR/.restore_pending" ] && [ ! -e "$PM_PERSIST/thermal/.await_reload" ]; then op=on; else op=off; fi
reply=$(sh "$PM_DIR/tune.sh" "$op")
case "$reply" in
    ok:on) card "已开启" "" ;;
    ok:off) card "已关闭" "已核对保存项目，实际厂商策略请另行确认" ;;
    warn:*) card "部分参数未生效" "$reply" ;;
    *) card "操作未完成" "$reply"; exit 1 ;;
esac
