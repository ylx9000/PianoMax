# Disclaimer and Risk Notice

> [!CAUTION]
> **Read this document in full before installing or using PianoMax.** By downloading, flashing, enabling, or modifying this module, you confirm that you understand and voluntarily accept all terms and risks below.
>
> **Overdrive & `nolimit` risk**: Fresh installs default to **Balanced** (kernel thermal control). Selecting **Overdrive** enables **Cooler Full-Lock (`cooler_lock=1`, `nolimit=1`)** by default with no time limit, pinning CPU `3.53 / 4.32 GHz` (`performance`), GPU `1100 MHz` (`0/0`), DDR `4761 MHz`, and LLCC `1211 MHz`, disabling deep sleep and IFPC, and stopping `poweropt-service`. Turn **Cooler Full-Lock** off to drop back to dynamic `walt` scaling. While `nolimit=1` is active, **all software step-down and automatic silicon/skin/DDR/sensor/OOM rollback are disabled**. Do not rely on thermal shutdown to prevent damage.

## 1. What This Module Modifies

PianoMax is a userspace frequency and thermal governor for KernelSU / APatch / Magisk, strictly limited to Xiaomi Pad 8 Pro (`piano` / `25091RP04C` / `SM8750P`).

1. **Five presets & companion app**: Includes Go loopback daemon `pm-fast` (`127.0.0.1` ephemeral port + token auth) and companion app `com.pianomax.app` (`INTERNET` permission only, cleartext restricted to `127.0.0.1` / `localhost`, installed via stdin streaming on first boot, respects manual uninstalls, removed automatically when the module is uninstalled). Performance, Extreme, and Overdrive apply 144 Hz refresh rate while active; Overdrive defaults to `cooler_lock=1`, `nolimit=1`, and `joyose=1`.
2. **Unified high-control thermal override**: On `piano` builds with `/data/vendor/thermal/config`, Performance / Extreme / Overdrive share `thermal/overdrive/thermal-normal.conf` deployed across dynamically discovered scene files (`47` observed on `OS3.0.308.0` including `thermal-boost.conf`, `manifest.v2` + `chattr +i`), disabling selected compute zone governors and restarting `mi_thermald`.
3. **Read-only sealing, vendor controls & power state**: Under `nolimit=1`, `cpu_limits`, `thermal_pwrlevel`, `sconfig`, `temp_state`, and `market_download_limit` have their original modes saved and are set to `0444` (unsealed back to original modes when exiting or restoring). Suppresses `metis` / `migt` / `glk` / `mi_game` / `mist` and `powersave_mode` as configured, controls `qcom_lpm/parameters/sleep_disabled` and stops `poweropt-service` under Cooler Full-Lock, and clears `cooling_device(type=gpu)` / `thermal_pwrlevel` latches continuously.
4. **DDR / OOM protection & diagnostics**: Provides 90 °C DDR protection and an OOM spike guard (`>= 5` `oom_kill` events in 10 s; active in standard module-controlled modes and bypassed when `nolimit=1`). Does not alter Launcher or SystemUI `oom_score_adj`. Includes TXT / email draft export; review contents before sharing.
5. **Temperature spoofing (default off, 4 tiers)**: Off / Lock only / Normal (22 core compute zones) / Max (`overdrive` + `nolimit=1`, 32 compute and peripheral compute zones). Battery, charging, BCL, PMIC, skin, `ddr`, and `socd` are excluded.

## 2. Physical, Hardware, and Data Risks

1. **Burn risk**: Sustained load can heat the chassis and screen beyond stock limits. Avoid prolonged direct skin contact, bedding, or flammable surfaces; keep away from children.
2. **Battery degradation & thermal runaway**: High power draw and heat accelerate lithium battery aging and carry swelling or thermal runaway risks. **Never run Overdrive, Cooler Full-Lock, or `nolimit=1` under heavy load while charging.** Avoid enclosed cases, hot cars, or direct sunlight.
3. **Hardware damage**: Under `nolimit=1`, all software tripwires and automatic rollback (including DDR 90 °C, sensor, and OOM protection) are disabled and selected peripheral software zones are turned off. If the device hangs, panics, or lacks active cooling, overheating can damage the device.
4. **Warranty & stability**: Unlocking the bootloader, root access, and system/thermal/refresh modifications may void warranty and cause random reboots, crashes, data loss, or boot failure.

## 3. Scope & Verification

- **Device limit**: Strictly limited to Xiaomi Pad 8 Pro (`piano` / `SM8750P`). Do not bypass checks to flash on other hardware.
- **Validation scope**: Development builds were tested on `OS3.0.308.0.WPYCNXM` / Android 16 / Kernel `6.6.118` / KernelSU Next across upgrade, cold boot, tier and Cooler Lock switching, 60 s 8-core burn, spoofing, thermal unsealing, full restore, and 10-section diagnostics. HyperOS 4 / Android 17, Magisk, APatch, long-duration gaming stability, and battery A/B comparisons have not yet been tested in depth. Back up important data before flashing.

## 4. No Warranty & Limitation of Liability

Distributed free of charge under [LICENSE](LICENSE) (PolyForm Noncommercial License 1.0.0), **"AS-IS"** and **"AS-AVAILABLE"**. To the maximum extent permitted by law, the author and contributors accept no liability for any direct, indirect, incidental, special, punitive, or consequential damages arising from use, misuse, modification, or conflicts with other modules.

## 5. Risk Reduction & Recovery

- Use **Balanced** for daily workloads, or **Performance / Extreme** to keep software protections active.
- Enable **Cooler Full-Lock** only while unplugged with active external cooling.
- Keep temperature spoofing off; avoid running alongside competing frequency tuners, `0444` permission lockers, thermal removers, or `mi_thermald` killers.
- **Boot-loop guard**: If an interrupted boot leaves a startup marker, the next `post-fs-data` records `.restore_pending` and keeps the module off pending safe restore.
- **Emergency disable** via Recovery/ADB: `touch /data/adb/modules/pianomax/disable` and reboot.
- **Emergency thermal unlock** if manually corrupted: `chattr -i /data/vendor/thermal/config/thermal-*.conf`, restore from `/data/adb/.pianomax/thermal/`, and reboot.
