# Encrypted thermal table for the extreme preset (legacy fallback reference).
#
# Base: OS3.0.309.0.WPYCNXM vendor thermal-normal.conf (AES-128-CBC,
# key = IV = "thermalopenssl.h").
# Note: Since v1.0.0-rc.1, all three module-controlled presets (performance,
# extreme, overdrive) share thermal/overdrive/thermal-normal.conf via
# pm_thermal_table_key() so switching within the high-control group avoids
# mi_thermald restarts. Per-preset CPU, GPU, DDR/LLCC limits and tripwires
# remain enforced independently by profile.go / apply.sh / guard.sh.
#
# Historical per-preset table contents kept below for reference:
#   [SS-CPU0]              3532800 through 58 C, 3321600 at 60 C, 3072000 at 63 C, 2745600 at 66 C
#   [SS-CPU6]              4320000 through 56 C, 4089600 at 58 C, 3801600 at 62 C
#   [MONITOR-GPU]          trig 62 C / clr 58 C / target 1
#   [MONITOR-CCC]          trig 70/74 C / clr 66/70 C
#   [MONITOR-BOOST_LIMIT]  trig 68 C / clr 64 C
#   [MONITOR-BACKLIGHT]    trig 66 C / clr 62 C
#   [MONITOR-BAT]          charging step-down shifted to 40-50 C
# BCL, modem, and temp_state segments remain unchanged.
