# Encrypted thermal table for the extreme preset.
#
# Base: OS3.0.309.0.WPYCNXM vendor thermal-normal.conf (AES-128-CBC,
# key = IV = "thermalopenssl.h"). Of 23 sections, 3 differ from performance:
#   [SS-CPU0]      ladder raised: 3532800 through 44 C, 3321600 at 45 C,
#                  3072000 at 46 C, 2745600 at 48 C
#   [SS-CPU6]      ladder raised: 4320000 through 39 C, 4089600 at 39.5 C,
#                  3801600 at 40 C, 3072000 at 44 C
#   [MONITOR-GPU]  removed trig 25000 / clr 23000 / target 1; keeps
#                  trig 45000 / clr 42000 / target 5
# Charging, backlight, modem, and temp_state segments are unchanged.
