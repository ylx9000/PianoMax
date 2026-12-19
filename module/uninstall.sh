#!/system/bin/sh
# PianoMax - uninstall hook
# Copyright (C) 2026 ylx9000
# Licensed under the PolyForm Noncommercial License 1.0.0.

. "$(dirname "$0")/lib/common.sh"
PM_COMP=restore

[ "$(getprop ro.product.device)" = piano ] || exit 1
touch "$PM_DIR/disable" || exit 1
sh "$PM_DIR/tune.sh" off || exit 1
rm -f "$PM_OFF" "$PM_DIR/.boot_probe"
rmdir "$PM_PERSIST" 2>/dev/null || true
echo "PianoMax removed"
