#!/system/bin/sh
# PianoMax - invalidate stale snapshots
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.
#
# No early GPU writes before the first valid temperature sample.

. "$(dirname "$0")/lib/common.sh"
PM_COMP=boot

[ -f "$PM_DIR/disable" ] && exit 0
[ "$(getprop ro.product.device)" = "piano" ] || exit 0

rm -f "$PM_DIR/.writer" "$PM_STATE" "$PM_STATE.tmp" "$PM_DIR/.override" "$PM_DIR/.override.tmp"

rm -f "$PM_DIR/.refresh_cache" "$PM_DIR/.heartbeat" "$PM_DIR/.ladder-policy0" "$PM_DIR/.ladder-policy6"
