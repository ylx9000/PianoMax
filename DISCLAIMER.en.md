# Disclaimer and Risk Notice

> [!CAUTION]
> **Read this document in full before installing or using PianoMax.** By downloading, flashing, enabling, or modifying this module, you confirm that you have full legal capacity and that you understand and voluntarily accept all terms and risks below. If you do not agree with any term, stop downloading, installing, or using this module immediately.
>
> Experimental software. Fresh installs use Balanced. Overdrive may cause overheating, charging changes, device failure or data loss.

## 1. What This Module Modifies

PianoMax is a userspace frequency and thermal governor for KernelSU, strictly limited to the Xiaomi Pad 8 Pro (codename `piano`, model `25091RP04C`, SoC `SM8750P`). It performs the following actions:

1. Overdrive requests peak CPU and GPU performance, changes idle and Joyose settings and retains emergency restoration. Policy thresholds do not guarantee safe operation.
2. Performance, Extreme and Overdrive can replace 28 thermal scene files, including charging-related policies. Restoration and reload checks have limitations.
3. The guard periodically checks CPU, GPU, bus and cooling controls. Actual hardware behavior depends on firmware.
4. Temperature spoofing is off by default. Leave it off to avoid misleading readings.

## 2. Foreseeable Physical, Hardware, and Data Risks

Stock thermal and power controls reduce clocks, voltage, and current when the device heats up or power delivery is constrained. Raising or bypassing those limits introduces the following direct risks:

1. **Personal burn and low-temperature burn risk**: Under sustained load, the frame, backplate, and display can rise well above stock design limits and cause skin burns. Do not hold bare metal/glass against skin for extended periods, do not place the device on the body, bedding, or flammable materials, and keep it away from children.
2. **Accelerated battery degradation, swelling, and thermal runaway risk**: Combined high power draw and high temperature accelerate lithium-ion battery ageing and can cause reduced capacity, power instability, battery swelling, or thermal runaway in extreme cases. **Do not run Overdrive or `nolimit` mode under heavy load while charging.** Do not use non-stock chargers or operate under heavy load inside closed cases, bedding, hot cars, or direct sunlight.
3. **Irreversible hardware damage risk**: Prolonged thermal overload can permanently damage the SoC, power management ICs, memory, and solder joints. While normal modes include two software tripwires (silicon `90–120 °C`, skin `50–90 °C`), **both tripwires are disabled while `nolimit=1` (Overdrive default) is active**. Software tripwires also fail to trigger during system hangs, kernel panics, guard termination, or invalid sensor readings, leaving only hardware-level emergency thermal shutdown.
4. **Voided warranty, system instability, and data loss risk**: Unlocking the bootloader, installing KernelSU, and altering system parameters, thermal tables, or refresh rates may void the manufacturer warranty and can cause stutter, random reboots, app crashes, loss of unsaved data, or boot failure. Unexpected power loss may leave module state files out of sync with live device state.

## 3. Scope and Verification Status

- **Device restriction**: Only the Xiaomi Pad 8 Pro (`piano` / `SM8750P` / KernelSU) is supported. Do not bypass checks to flash on other devices.
- Prior firmware reviews do not establish compatibility with your device.
- This beta.11 build was checked with offline simulations only. Back up important data before use.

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

1. **Boot-loop guard**: A built-in `.boot_probe` 40-second watchdog automatically creates `disable` on the next `post-fs-data` run if the previous boot did not complete.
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
