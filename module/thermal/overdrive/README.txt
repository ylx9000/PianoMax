# Legacy identification only. Beta 14 never deploys this table.
# Encrypted thermal table for the overdrive preset.
#
# Base: OS3.0.309.0.WPYCNXM vendor thermal-normal.conf (AES-128-CBC,
# key = IV = "thermalopenssl.h").
#   [SS-CPU0]                  all tiers locked at 3532800 (trig 75-90 C)
#   [SS-CPU6]                  all tiers locked at 4320000 (trig 75-90 C)
#   [MONITOR-GPU]              trig 85 C / clr 80 C / target 0
#   [MONITOR-CCC]              trig 85/88 C / target 0+0+0 (no core hotplug)
#   [MONITOR-BOOST_LIMIT]      trig 85 C / target 0
#   [MONITOR-NPU]              trig 85 C / target 0
#   [MONITOR-BACKLIGHT]        trig 80 C / clr 75 C / target 160
#   [MONITOR-WIFI-LIMIT]       trig 75-83 C
#   [MONITOR-PARALLEL-TO-SERIAL] / [MONITOR-HDR] / [MONITOR-AUDIO-LEVEL]: trig 75 C
#   [MONITOR-BCL]              target 3532800+4320000+0+0+0
#   [MONITOR-BCL-AWARE]        target 0+3532800+4320000+0+0+0+0
#   [MONITOR-BAT]              charging step-down shifted to 42-52 C
#   [MONITOR-DYNAMIC-TTJ]      trig 10 C / clr 8 C / target 1105105
# temp_state segments remain unchanged.
