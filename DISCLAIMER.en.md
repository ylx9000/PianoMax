# Disclaimer and Risk Notice

> [!CAUTION]
> **Read this document in full before installing or using PianoMax.** By downloading, flashing, enabling, or modifying this module, you confirm that you understand and voluntarily accept all terms and risks below.
>
> **Overdrive & `nolimit` risk**: Fresh installs default to **Balanced** (kernel thermal control). Selecting **Overdrive** enables **Cooler Full-Lock (`cooler_lock=1`, `nolimit=1`)** by default with no time limit: pins CPU `3.53 / 4.32 GHz` (`performance`), GPU `1100 MHz` (`0/0`), DDR `4761 MHz`, and LLCC `1211 MHz`, disables deep sleep / IFPC, and stops `poweropt-service`. Turn **Cooler Full-Lock** off to drop back to dynamic `walt` scaling. While `nolimit=1` is active, **all software step-down and automatic silicon/skin/DDR/sensor/OOM rollback are disabled** — only hardware thermal shutdown remains.

## 1. What This Module Modifies

PianoMax is a userspace frequency and thermal governor for KernelSU / APatch / Magisk, strictly limited to Xiaomi Pad 8 Pro (`piano` / `25091RP04C` / `SM8750P`).

1. **Five presets & companion app**: Includes Go loopback daemon `pm-fast` (`127.0.0.1` ephemeral port + token auth) and companion app `com.pianomax.app` (`INTERNET` permission only, cleartext restricted to `127.0.0.1` / `localhost`, installed via stdin streaming on first boot, respects manual uninstalls, removed when the module is uninstalled). Performance, Extreme, and Overdrive apply 144 Hz refresh rate while active; Overdrive defaults to `cooler_lock=1`, `nolimit=1`, and `joyose=1`, and turning Cooler Lock off restores `walt` dynamic scaling.
2. **Unified high-control thermal override**: On `piano` builds with `/data/vendor/thermal/config`, Performance / Extreme / Overdrive share `thermal/overdrive/thermal-normal.conf` deployed across dynamically discovered scene files (47 observed on `OS3.0.308.0` including `thermal-boost.conf`, `manifest.v2` + `chattr +i`), disabling selected compute zone governors and restarting `mi_thermald`.
3. **Read-only sealing, vendor controls & power state**: Under `nolimit=1`, `pm_od_seal_thermal` saves permissions and sets `0444` on `cpu_limits`, `thermal_pwrlevel`, `sconfig`, `temp_state`, and `market_download_limit`. Suppresses `metis` / `migt` / `glk` / `mi_game` / `mist` and `powersave_mode` as configured, controls `qcom_lpm/parameters/sleep_disabled` and stops `poweropt-service` under Cooler Full-Lock, and clears `cooling_device(type=gpu)` / `thermal_pwrlevel` latches once per second.
4. **DDR / OOM protection & diagnostics**: Provides 90 °C DDR protection and an OOM spike guard (`>= 5` `oom_kill` events in 10 s; active in standard module-controlled modes and bypassed when `nolimit=1`). Does not alter Launcher or SystemUI `oom_score_adj`. Includes TXT / email draft export; always review before sharing.
5. **Temperature spoofing (default off, 4 tiers)**: Off / Lock only / Normal (22 compute zones) / Max (`overdrive` + `nolimit=1`, 32 compute & peripheral compute zones). Battery, charging, BCL, PMIC, skin, `ddr`, and `socd` are excluded.

## 2. Physical, Hardware, and Data Risks

1. **Burn risk**: Sustained load can heat the chassis and screen beyond stock limits. Avoid prolonged direct skin contact or use on bedding/flammable surfaces.
2. **Battery degradation & thermal runaway**: **Never run Overdrive, Cooler Lock, or `nolimit=1` under heavy load while charging.** Avoid enclosed cases, hot cars, or direct sunlight.
3. **Hardware damage**: Under `nolimit=1`, all software tripwires (including DDR 90 °C, sensor, and OOM rollback) are disabled and selected `odExtra` software zones are turned off. Only hardware emergency thermal shutdown remains.
4. **Warranty & stability**: Root access and system/thermal modifications may void warranty and cause random reboots, crashes, data loss, or boot failure.

## 3. Scope & Verification

Strictly limited to Xiaomi Pad 8 Pro (`piano` / `SM8750P`). `v1.0.0-rc.1` has been validated on-device on `OS3.0.308.0.WPYCNXM` / Android 16 / Kernel `6.6.118` / KernelSU Next; other builds, regions, kernels, or active competing tuning modules may behave differently.

## 4. No Warranty & Limitation of Liability

Distributed free of charge under [LICENSE](LICENSE) (PolyForm Noncommercial License 1.0.0), **"AS-IS"** and **"AS-AVAILABLE"**. To the maximum extent permitted by law, the author and contributors accept no liability for any direct, indirect, incidental, special, punitive, or consequential damages.

## 5. Risk Reduction & Recovery

- Use **Balanced** for daily workloads, or **Performance / Extreme** to keep software tripwires active.
- Enable **Cooler Full-Lock** only while unplugged with active external cooling.
- Boot-loop guard (`.boot_probe` 40 s) reverts cleanly on next `post-fs-data` if startup fails.
- Emergency disable via Recovery/ADB: `touch /data/adb/modules/pianomax/disable` and reboot.
- Emergency thermal unlock if manually corrupted: `chattr -i /data/vendor/thermal/config/thermal-*.conf`, restore from `/data/adb/.pianomax/thermal/`, and reboot.
