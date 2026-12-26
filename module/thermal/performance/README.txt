# Encrypted thermal table for the performance preset (legacy fallback reference).
#
# Base: OS3.0.309.0.WPYCNXM vendor thermal-normal.conf (AES-128-CBC,
# key = IV = "thermalopenssl.h").
# Note: Since v1.0.0-rc.1, all three module-controlled presets (performance,
# extreme, overdrive) share the unified high-control table in
# thermal/overdrive/thermal-normal.conf via pm_thermal_table_key() so switching
# within the high-control group avoids mi_thermald restarts. Per-preset CPU,
# GPU, DDR/LLCC limits and tripwires are still enforced independently by
# profile.go / apply.sh / guard.sh (performance: 3321600/4089600, GPU level 1).
#
# Historical per-preset table contents kept below for reference:
#   [SS-CPU0]              3321600 through 50 C, 3072000 at 52 C, 2841600 at 54 C, 2745600 at 55 C, 2400000 at 58 C
#   [SS-CPU6]              3993600 through 48 C, 3801600 at 50 C, 3513600 at 54 C
#   [MONITOR-GPU]          trig 54 C / clr 50 C / target 2
#   [MONITOR-CCC]          trig 62/65 C / clr 59/62 C
#   [MONITOR-BOOST_LIMIT]  trig 58 C / clr 55 C
#   [MONITOR-BACKLIGHT]    trig 58 C / clr 55 C
# Charging, BCL, modem, and temp_state segments remain unchanged.
