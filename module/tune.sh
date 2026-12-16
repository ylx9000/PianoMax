#!/system/bin/sh
# PianoMax - apply / restore / status CLI entry point
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.

. "$(dirname "$0")/lib/common.sh"
PM_COMP=ui
. "$(dirname "$0")/lib/apply.sh"

DEV=$(getprop ro.product.device)

case "$1" in
    apply)
        [ "$DEV" = "piano" ] || { echo "unsupported device: $DEV"; exit 1; }
        if [ -f "$PM_OFF" ]; then echo "switched off"; exit 0; fi
        rm -f "$PM_DIR/.tripped"
        n=$(pm_apply_all)
        PM_GUARD_APPLIED=1 pm_guard_start >/dev/null 2>&1
        echo "apply done, failures:$n, guard:$(pm_guard_pid 2>/dev/null || echo down)"
        ;;
    restore)
        # Stop the guard first so it does not overwrite restored factory values.
        touch "$PM_OFF"
        pm_guard_stop
        sh "$(dirname "$0")/restore.sh" ;;
    status)   sh "$(dirname "$0")/status.sh" ;;
    snapshot) sh "$(dirname "$0")/status.sh" --snapshot ;;
    *)        echo "usage: tune.sh {apply|restore|status|snapshot}"; exit 1 ;;
esac