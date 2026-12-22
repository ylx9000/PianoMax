# Disclaimer and Risk Notice

> [!CAUTION]
> **Read this document in full before installing or using PianoMax.** By downloading, flashing, enabling, or modifying this module, you confirm that you have full legal capacity and that you understand and voluntarily accept all terms and risks below. If you do not agree with any term, stop downloading, installing, or using this module immediately.
>
> **Overdrive risk**  Beta 14 starts on **Balanced** on a fresh install. Choosing **Overdrive** sets **`nolimit=1`** with no time limit. In this mode, software backoff and tripwire protection in the guard daemon are turned off, CPU clocks are locked at `3.53 / 4.32 GHz`, GPU at `1100 MHz`, DDR at `4761 MHz`, LLCC at `1211 MHz`, `dynamic_tj=1105105` is applied, and 28 scene thermal tables are deployed with `chattr +i`.

## 1. What This Module Modifies

PianoMax is a userspace frequency and thermal governor for KernelSU, strictly limited to the Xiaomi Pad 8 Pro (codename `piano`, model `25091RP04C`, SoC `SM8750P`). It performs the following actions:

1. **Five presets (Balanced by default)**: Provides Power save / Balanced / Performance / Extreme / Overdrive. Selecting Overdrive applies `nolimit=1`, `cpuidle=1` (deep sleep disabled), `joyose=1` (`com.xiaomi.joyose` disabled), pinned CPU/GPU floors and ceilings, DDR/LLCC/L3 bus tuning, WALT and `uclamp` adjustments, memory watermarks, and 144 Hz refresh rate settings.
2. **Multi-scene thermal table override and immutable lock**: On `piano` builds with `/data/vendor/thermal/config`, Performance / Extreme / Overdrive back up existing tables, deploy 28 scene thermal tables (covering all 23 China stock scene tables across HyperOS 3/4 plus common mapped tables; `thermal-boost.conf` is untouched), apply `chattr +i`, disable selected compute thermal zone governors, and restart `mi_thermald`.
3. **Dual-channel active repin and GPU latch clearing**: While under module control, the guard checks `cpu_limits` and `scaling_max_freq` once per second, maintains CPU/GPU floors and `sconfig=-1`, and clears `cooling_device(type=gpu)` and `thermal_pwrlevel` thermal latches.
4. **DDR monitoring & diagnostic feedback**: Adds 90 °C DDR protection (active in standard modes, bypassed under `nolimit=1`) and TXT export / email draft feedback; always review and scrub personal data before sharing.
5. **Temperature spoofing (default off, four tiers)**: Provides Off / Lock only / Normal / Max. Lock only alters the thermal status reported to apps (`cmd thermalservice override-status 0`). Normal and Max also write `25 °C` to eligible compute zones so processes reading `thermal_zone*/temp` see emulated values.

## 2. Foreseeable Physical, Hardware, and Data Risks

Stock thermal and power controls reduce clocks, voltage, and current when the device heats up or power delivery is constrained. Raising or bypassing those limits introduces the following direct risks:

1. **Personal burn and low-temperature burn risk**: Under sustained load, the frame, backplate, and display can rise well above stock design limits and cause skin burns. Do not hold bare metal/glass against skin for extended periods, do not place the device on the body, bedding, or flammable materials, and keep it away from children.
2. **Accelerated battery degradation, swelling, and thermal runaway risk**: Combined high power draw and high temperature accelerate lithium-ion battery ageing and can cause reduced capacity, power instability, battery swelling, or thermal runaway in extreme cases. **Do not run Overdrive or `nolimit` mode under heavy load while charging.** Do not use non-stock chargers or operate under heavy load inside closed cases, bedding, hot cars, or direct sunlight.
3. **Irreversible hardware damage risk**: Prolonged thermal overload can permanently damage the SoC, power management ICs, memory, and solder joints. While normal modes include two software tripwires (silicon `85–120 °C`, skin `45–90 °C`), **both tripwires are disabled while `nolimit=1` (Overdrive default) is active**. Software tripwires also fail to trigger during system hangs, kernel panics, guard termination, or invalid sensor readings, leaving only hardware-level emergency thermal shutdown.
4. **Voided warranty, system instability, and data loss risk**: Unlocking the bootloader, installing KernelSU, and altering system parameters, thermal tables, or refresh rates may void the manufacturer warranty and can cause stutter, random reboots, app crashes, loss of unsaved data, or boot failure. Unexpected power loss may leave module state files out of sync with live device state.

## 3. Scope and Verification Status

- **Device restriction**: Only the Xiaomi Pad 8 Pro (`piano` / `SM8750P` / KernelSU) is supported. Do not bypass checks to flash on other devices.
- **Cross-ROM analysis and compatibility**: The Beta 12 documentation reports checks against 7 official China images spanning HyperOS 3 / Android 16 (`OS3.0.3.0`, `OS3.0.11.0`, `OS3.0.303.0`, `OS3.0.308.0`, `OS3.0.309.0`) and HyperOS 4 / Android 17 (`OS4.0.4.0`, `OS4.0.6.0`). Single-incremental version gating has been removed, though different builds, regions, or custom kernels can still differ in nodes, permissions, or thermal tables.
- **On-device validation**  Beta 14 has been tested in simulation and desktop Chromium. KernelSU and hardware behaviour still need verification. Back up your data and check restore behaviour before using Overdrive.

## 4. No Warranty and Limitation of Liability

1. **Provided AS-IS**: This project is distributed free of charge for non-commercial use under [LICENSE](LICENSE) (PolyForm Noncommercial License 1.0.0), on an **"AS-IS"** and **"AS-AVAILABLE"** basis. The author and contributors make no express or implied warranties regarding merchantability, fitness for a particular purpose, safety, stability, compatibility, or absence of defects.
2. **Limitation of liability**: To the maximum extent permitted by applicable law, the author and contributors shall not be liable for any direct, indirect, incidental, special, punitive, or consequential damages arising from downloading, installing, using, modifying, misusing, combining with conflicting modules, or being unable to use this module, including but not limited to hardware damage, battery failure, personal burns, data loss, voided warranty, downtime, or third-party claims.
3. **Sole user responsibility**: All flashing decisions, tuning choices, cooling provisions, and resulting consequences rest solely with the user. Any third-party repackaging, modification, redistribution, or commercial bundling is unrelated to the original author and carries no warranty or support from the author.

## 5. Risk Reduction and Recovery Steps

**Risk reduction**:

- For daily use, switch to **Balanced** (kernel thermal control) or **Extreme** (retains software tripwires);
- Enable **Overdrive** or `nolimit` mode only with active external cooling (such as a Peltier cooler) and while unplugged;
- Leave temperature spoofing off, and do not combine with other frequency lockers, thermal table overrides, `mi_thermald` killers, or scheduler tuning modules.

**Recovery sequence**:

1. **Boot-loop guard**: A built-in `.boot_probe` 40-second watchdog automatically marks the module off with `.restore_pending` on the next `post-fs-data` run if the previous boot did not complete, so it restores cleanly and stays off on boot.
2. **Manager disable / uninstall**: If the system boots into KernelSU Manager, disable or uninstall PianoMax from the Modules tab and reboot.
3. **Recovery / ADB disable**: If the device boot-loops or cannot reach the home screen, run the following in Recovery terminal or `adb shell`:
   ```sh
   touch /data/adb/modules/pianomax/disable
   ```
   KernelSU will skip the module on the next boot.
4. **Clear leftover immutable thermal locks**: Normal shutdown or uninstall unlocks and restores all thermal tables automatically. If a manual forced deletion left immutable flags in `/data/vendor/thermal/config/`, run in a root shell:
   ```sh
   chattr -i /data/vendor/thermal/config/thermal-*.conf
   ```
   Then verify and restore original backups from `/data/adb/.pianomax/thermal/` and reboot.
